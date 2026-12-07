package com.nexus.gamebridge.network

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppQosSettings
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import androidx.core.content.ContextCompat
import com.nexus.gamebridge.data.OfflineRepository
import com.nexus.gamebridge.input.ControllerInputEngine
import com.nexus.gamebridge.model.BluetoothDeviceSummary
import com.nexus.gamebridge.model.ConnectionMode
import com.nexus.gamebridge.model.DiscoveredHost
import com.nexus.gamebridge.model.TelemetrySnapshot
import com.nexus.gamebridge.nativebridge.NativeBridge
import com.nexus.gamebridge.nativebridge.ProtocolConstants
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.DataInputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Manages all three offline transports (Wi-Fi UDP, USB ADB / Tethering, Bluetooth Classic RFCOMM + Bluetooth HID Device),
 * automatic discovery, PIN pairing + ChaCha20-Poly1305 session setup, RTT measurement, and auto-reconnection.
 */
class TransportManager(
    private val context: Context,
    private val repo: OfflineRepository,
    private val inputEngine: ControllerInputEngine
) {
    private val nativeCtxPtr: Long = if (NativeBridge.isLoaded) NativeBridge.nativeCreateContext() else 0L
    private val active = AtomicBoolean(false)
    private val reconnectEnabled = AtomicBoolean(false)

    private val txScheduler = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NexusTxLoop").apply { priority = Thread.MAX_PRIORITY; isDaemon = true }
    }
    private val ioExecutor = Executors.newCachedThreadPool { r ->
        Thread(r, "NexusIoWorker").apply { isDaemon = true }
    }

    private var txTask: ScheduledFuture<*>? = null
    private var udpSocket: DatagramSocket? = null
    private var tcpSocket: Socket? = null
    private var btSocket: BluetoothSocket? = null
    private var streamOut: OutputStream? = null

    @Volatile private var targetUdpAddr: InetAddress? = null
    @Volatile private var targetUdpPort: Int = ProtocolConstants.DEFAULT_UDP_PORT
    @Volatile private var lastHostIp: String = ""
    @Volatile private var lastPin: String = ""
    @Volatile private var lastBtAddress: String = ""
    @Volatile private var activeMode: ConnectionMode = ConnectionMode.DISCONNECTED

    // Pre-allocated TX/RX scratch buffers (zero allocation in hot path)
    private val txFrameBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
    private val pingBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
    private val rxFrameBuf = ByteArray(256)
    private val decodeFields = IntArray(8)
    private val hidReportBuf = ByteArray(11)

    @Volatile private var packetsSent = 0L
    @Volatile private var packetsAcked = 0L
    @Volatile private var lastRttUs = 0
    @Volatile private var rttEmaMs = 0f
    @Volatile private var jitterMs = 0f
    @Volatile private var prevRttMs = 0f
    @Volatile private var encodeUs = 0f
    @Volatile private var pingCounter = 0
    private val rttRing = ArrayDeque<Float>(40)

    private val _telemetry = MutableStateFlow(TelemetrySnapshot())
    val telemetry: StateFlow<TelemetrySnapshot> = _telemetry.asStateFlow()

    private val _discoveredHosts = MutableStateFlow<List<DiscoveredHost>>(emptyList())
    val discoveredHosts: StateFlow<List<DiscoveredHost>> = _discoveredHosts.asStateFlow()

    private val _bondedBtDevices = MutableStateFlow<List<BluetoothDeviceSummary>>(emptyList())
    val bondedBtDevices: StateFlow<List<BluetoothDeviceSummary>> = _bondedBtDevices.asStateFlow()

    // Bluetooth HID Device API (Android 9+ direct gamepad hardware profile)
    private val btManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val btAdapter: BluetoothAdapter? = btManager?.adapter
    @Volatile private var btHidDevice: BluetoothHidDevice? = null
    @Volatile private var btHidHostDevice: BluetoothDevice? = null

    private fun hasBtPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    @SuppressLint("MissingPermission")
    fun refreshBluetoothDevices() {
        if (!hasBtPermission() || btAdapter == null) {
            _bondedBtDevices.value = emptyList()
            return
        }
        val list = btAdapter.bondedDevices?.map { dev ->
            BluetoothDeviceSummary(
                name = dev.name ?: dev.address,
                address = dev.address,
                isBonded = dev.bondState == BluetoothDevice.BOND_BONDED
            )
        }?.sortedBy { it.name } ?: emptyList()
        _bondedBtDevices.value = list
    }

    fun scanLanAndUsbHosts() {
        ioExecutor.execute {
            val found = mutableListOf<DiscoveredHost>()

            // Check USB RNDIS tethering gateway candidates
            try {
                val ifaces = NetworkInterface.getNetworkInterfaces()
                while (ifaces.hasMoreElements()) {
                    val nif = ifaces.nextElement()
                    val n = nif.name.lowercase()
                    if (n.contains("rndis") || n.contains("usb")) {
                        val addrs = nif.inetAddresses
                        while (addrs.hasMoreElements()) {
                            val addr = addrs.nextElement()
                            if (addr is Inet4Address && !addr.isLoopbackAddress) {
                                val parts = addr.hostAddress?.split(".")
                                if (parts != null && parts.size == 4) {
                                    val gw = "${parts[0]}.${parts[1]}.${parts[2]}.1"
                                    found.add(DiscoveredHost("USB Tethering Host", gw, ProtocolConstants.DEFAULT_UDP_PORT, true, "USB RNDIS"))
                                }
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }

            // Broadcast UDP NXGB DiscoveryQuery across LAN
            val wifiMgr = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val lock = wifiMgr?.createMulticastLock("nexus_discovery")?.apply { setReferenceCounted(false); acquire() }
            try {
                DatagramSocket().use { sock ->
                    sock.broadcast = true
                    sock.soTimeout = 350
                    val qBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
                    val qLen = if (nativeCtxPtr != 0L) {
                        NativeBridge.nativeEncodeDiscoveryQuery(nativeCtxPtr, (System.nanoTime() / 1000L).toInt(), qBuf)
                    } else 0
                    if (qLen > 0) {
                        val targets = mutableSetOf("255.255.255.255")
                        try {
                            val ifaces = NetworkInterface.getNetworkInterfaces()
                            while (ifaces.hasMoreElements()) {
                                for (ia in ifaces.nextElement().interfaceAddresses) {
                                    ia.broadcast?.hostAddress?.let { targets.add(it) }
                                }
                            }
                        } catch (_: Exception) {
                        }
                        for (t in targets) {
                            try {
                                sock.send(DatagramPacket(qBuf, qLen, InetAddress.getByName(t), ProtocolConstants.DEFAULT_DISCOVERY_PORT))
                            } catch (_: Exception) {
                            }
                        }
                        val rx = ByteArray(192)
                        val pkt = DatagramPacket(rx, rx.size)
                        val endAt = System.currentTimeMillis() + 900L
                        while (System.currentTimeMillis() < endAt) {
                            try {
                                sock.receive(pkt)
                                val kind = if (nativeCtxPtr != 0L) {
                                    NativeBridge.nativeDecodeServerPacket(nativeCtxPtr, rx, pkt.length, decodeFields)
                                } else -1
                                if (kind == ProtocolConstants.PKT_DISCOVERY_REPLY) {
                                    val port = decodeFields[3]
                                    val reqPin = decodeFields[4] != 0
                                    val hostName = if (pkt.length > 40) {
                                        String(rx, 40, pkt.length - 40, Charsets.UTF_8).trim()
                                    } else {
                                        "NEXUS-PC"
                                    }
                                    val ip = pkt.address.hostAddress ?: continue
                                    if (found.none { it.ip == ip }) {
                                        found.add(DiscoveredHost(hostName, ip, port, reqPin, "Wi-Fi LAN"))
                                    }
                                }
                            } catch (_: Exception) {
                                break
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                lock?.release()
            }

            _discoveredHosts.value = found
        }
    }

    fun connectWifiUdp(hostIp: String, port: Int = ProtocolConstants.DEFAULT_UDP_PORT, pin: String) {
        disconnect()
        lastHostIp = hostIp.trim()
        lastPin = pin.trim()
        repo.setLastManualIp(lastHostIp)
        repo.setLastPin(lastPin)
        reconnectEnabled.set(true)

        ioExecutor.execute {
            try {
                updateTelemetry(ConnectionMode.WIFI_UDP, "Connecting Wi-Fi to $lastHostIp:$port...", lastHostIp, false)
                val addr = InetAddress.getByName(lastHostIp)
                val sock = DatagramSocket()
                sock.soTimeout = 1500
                udpSocket = sock
                targetUdpAddr = addr
                targetUdpPort = port
                activeMode = ConnectionMode.WIFI_UDP

                var encrypted = false
                if (lastPin.isNotEmpty() && nativeCtxPtr != 0L) {
                    encrypted = performUdpPairing(sock, addr, port, lastPin)
                } else if (nativeCtxPtr != 0L) {
                    NativeBridge.nativeClearSessionKey(nativeCtxPtr)
                }

                sock.soTimeout = 250
                active.set(true)
                updateTelemetry(
                    ConnectionMode.WIFI_UDP,
                    if (encrypted) "Connected (Wi-Fi ChaCha20 Encrypted)" else "Connected (Wi-Fi UDP)",
                    lastHostIp,
                    encrypted
                )
                startUdpReceiver(sock)
                startHighFreqTxLoop()
            } catch (e: Exception) {
                updateTelemetry(ConnectionMode.DISCONNECTED, "Wi-Fi failed: ${e.message}", "", false)
            }
        }
    }

    fun connectUsbWired(pin: String) {
        disconnect()
        lastPin = pin.trim()
        reconnectEnabled.set(true)

        ioExecutor.execute {
            try {
                updateTelemetry(ConnectionMode.USB_ADB, "Connecting USB Wired (ADB 127.0.0.1:${ProtocolConstants.DEFAULT_USB_TCP_PORT})...", "127.0.0.1", false)
                val sock = Socket()
                sock.tcpNoDelay = true
                sock.connect(InetSocketAddress("127.0.0.1", ProtocolConstants.DEFAULT_USB_TCP_PORT), 2000)
                sock.soTimeout = 400
                tcpSocket = sock
                streamOut = sock.getOutputStream()
                activeMode = ConnectionMode.USB_ADB

                val encrypted = if (lastPin.isNotEmpty() && nativeCtxPtr != 0L) {
                    performStreamPairing(sock.getInputStream(), sock.getOutputStream(), lastPin)
                } else {
                    if (nativeCtxPtr != 0L) NativeBridge.nativeClearSessionKey(nativeCtxPtr)
                    false
                }

                active.set(true)
                updateTelemetry(
                    ConnectionMode.USB_ADB,
                    if (encrypted) "Connected USB Wired (Encrypted)" else "Connected USB Wired (ADB)",
                    "127.0.0.1",
                    encrypted
                )
                startStreamReceiver(DataInputStream(sock.getInputStream()), ConnectionMode.USB_ADB)
                startHighFreqTxLoop()
            } catch (e: Exception) {
                updateTelemetry(ConnectionMode.DISCONNECTED, "USB ADB unavailable (${e.message}). Ensure cable & host engine are active.", "", false)
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun connectBluetoothRfcomm(deviceAddress: String, pin: String) {
        if (!hasBtPermission() || btAdapter == null) {
            updateTelemetry(ConnectionMode.DISCONNECTED, "Bluetooth permission required on Android 12+", "", false)
            return
        }
        disconnect()
        lastBtAddress = deviceAddress
        lastPin = pin.trim()
        reconnectEnabled.set(true)

        ioExecutor.execute {
            try {
                updateTelemetry(ConnectionMode.BLUETOOTH_RFCOMM, "Connecting Bluetooth RFCOMM to $deviceAddress...", deviceAddress, false)
                val dev = btAdapter.getRemoteDevice(deviceAddress)
                val uuid = UUID.fromString(ProtocolConstants.BLUETOOTH_SPP_UUID)
                val sock = dev.createRfcommSocketToServiceRecord(uuid)
                btAdapter.cancelDiscovery()
                sock.connect()
                btSocket = sock
                streamOut = sock.outputStream
                activeMode = ConnectionMode.BLUETOOTH_RFCOMM

                val encrypted = if (lastPin.isNotEmpty() && nativeCtxPtr != 0L) {
                    performStreamPairing(sock.inputStream, sock.outputStream, lastPin)
                } else {
                    if (nativeCtxPtr != 0L) NativeBridge.nativeClearSessionKey(nativeCtxPtr)
                    false
                }

                active.set(true)
                updateTelemetry(
                    ConnectionMode.BLUETOOTH_RFCOMM,
                    "Connected Bluetooth RFCOMM (${dev.name ?: deviceAddress})",
                    deviceAddress,
                    encrypted
                )
                startStreamReceiver(DataInputStream(sock.inputStream), ConnectionMode.BLUETOOTH_RFCOMM)
                startHighFreqTxLoop()
            } catch (e: Exception) {
                updateTelemetry(ConnectionMode.DISCONNECTED, "Bluetooth RFCOMM failed: ${e.message}", "", false)
            }
        }
    }

    /**
     * Investigates and activates Android BluetoothHidDevice (direct OS HID Gamepad profile) when supported by ROM.
     */
    @SuppressLint("MissingPermission")
    fun connectBluetoothHidDirect(deviceAddress: String) {
        if (!hasBtPermission() || btAdapter == null) {
            updateTelemetry(ConnectionMode.DISCONNECTED, "Bluetooth permission missing", "", false)
            return
        }
        disconnect()
        ioExecutor.execute {
            val ok = btAdapter.getProfileProxy(context, object : BluetoothProfile.ServiceListener {
                override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                    if (profile != BluetoothProfile.HID_DEVICE) return
                    val hid = proxy as BluetoothHidDevice
                    btHidDevice = hid

                    val sdp = BluetoothHidDeviceAppSdpSettings(
                        "NEXUS GAMEBRIDGE Pad",
                        "Low-Latency Virtual Gamepad",
                        "NEXUS",
                        BluetoothHidDevice.SUBCLASS1_COMBO,
                        GAMEPAD_HID_DESCRIPTOR
                    )
                    val qos = BluetoothHidDeviceAppQosSettings(
                        BluetoothHidDeviceAppQosSettings.SERVICE_BEST_EFFORT,
                        800, 9, 0, 11250, BluetoothHidDeviceAppQosSettings.MAX
                    )
                    hid.registerApp(sdp, null, qos, ioExecutor, object : BluetoothHidDevice.Callback() {
                        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
                            if (registered) {
                                val target = pluggedDevice ?: btAdapter.getRemoteDevice(deviceAddress)
                                btHidHostDevice = target
                                hid.connect(target)
                                _telemetry.value = _telemetry.value.copy(
                                    btHidSupported = true,
                                    btHidStatus = "HID App Registered — connecting ${target.name ?: deviceAddress}"
                                )
                            } else {
                                _telemetry.value = _telemetry.value.copy(
                                    btHidSupported = false,
                                    btHidStatus = "HID App rejected by Android BT stack; use RFCOMM mode"
                                )
                            }
                        }

                        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
                            if (state == BluetoothProfile.STATE_CONNECTED) {
                                btHidHostDevice = device
                                activeMode = ConnectionMode.BLUETOOTH_HID
                                active.set(true)
                                updateTelemetry(ConnectionMode.BLUETOOTH_HID, "Bluetooth HID Direct Connected (${device.name})", device.address, false)
                                startHighFreqTxLoop()
                            } else if (state == BluetoothProfile.STATE_DISCONNECTED) {
                                if (activeMode == ConnectionMode.BLUETOOTH_HID) {
                                    disconnect()
                                }
                            }
                        }
                    })
                }

                override fun onServiceDisconnected(profile: Int) {
                    btHidDevice = null
                }
            }, BluetoothProfile.HID_DEVICE)

            if (!ok) {
                _telemetry.value = _telemetry.value.copy(
                    btHidSupported = false,
                    btHidStatus = "BluetoothHidDevice unsupported on device; use RFCOMM mode"
                )
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun disconnect() {
        reconnectEnabled.set(false)
        val wasActive = active.getAndSet(false)
        txTask?.cancel(false)
        txTask = null

        if (wasActive && nativeCtxPtr != 0L) {
            try {
                val n = NativeBridge.nativeEncodeDisconnect(nativeCtxPtr, 0, (System.nanoTime() / 1000L).toInt(), txFrameBuf)
                if (n > 0) {
                    sendFrameRaw(txFrameBuf, n)
                }
            } catch (_: Exception) {
            }
        }

        inputEngine.neutralizeAll()
        try { udpSocket?.close() } catch (_: Exception) {}
        try { tcpSocket?.close() } catch (_: Exception) {}
        try { btSocket?.close() } catch (_: Exception) {}
        if (hasBtPermission()) {
            try { btHidHostDevice?.let { btHidDevice?.disconnect(it) } } catch (_: Exception) {}
            try { btHidDevice?.unregisterApp() } catch (_: Exception) {}
        }

        udpSocket = null
        tcpSocket = null
        btSocket = null
        streamOut = null
        targetUdpAddr = null
        activeMode = ConnectionMode.DISCONNECTED
        updateTelemetry(ConnectionMode.DISCONNECTED, "Disconnected cleanly (inputs released)", "", false)
    }

    fun shutdown() {
        disconnect()
        txScheduler.shutdownNow()
        ioExecutor.shutdownNow()
        if (nativeCtxPtr != 0L) {
            NativeBridge.nativeDestroyContext(nativeCtxPtr)
        }
    }

    fun parseQrPairingPayload(qr: String): Triple<String, Int, String>? {
        if (!qr.startsWith("nxgb://pair")) return null
        val query = qr.substringAfter('?', "")
        val params = query.split('&').mapNotNull {
            val eq = it.indexOf('=')
            if (eq > 0) it.substring(0, eq) to it.substring(eq + 1) else null
        }.toMap()
        val host = params["host"] ?: return null
        val port = params["udp"]?.toIntOrNull() ?: ProtocolConstants.DEFAULT_UDP_PORT
        val pin = params["pin"] ?: ""
        return Triple(host, port, pin)
    }

    private fun performUdpPairing(sock: DatagramSocket, addr: InetAddress, port: Int, pin: String): Boolean {
        val cNonce = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val reqBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
        val reqLen = NativeBridge.nativeEncodePairRequest(
            nativeCtxPtr, cNonce, Build.MODEL.hashCode().toLong(), (System.nanoTime() / 1000L).toInt(), reqBuf
        )
        if (reqLen <= 0) return false
        sock.send(DatagramPacket(reqBuf, reqLen, addr, port))

        val chBuf = ByteArray(128)
        val chPkt = DatagramPacket(chBuf, chBuf.size)
        sock.receive(chPkt)
        val sNonce = ByteArray(16)
        val epoch = NativeBridge.nativeDecodePairChallengeNonce(chBuf, chPkt.length, sNonce)
        if (epoch <= 0) return false

        val confirmBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
        val keyOut = ByteArray(32)
        val cfLen = NativeBridge.nativeDerivePairConfirm(
            nativeCtxPtr, pin, cNonce, sNonce, epoch, (System.nanoTime() / 1000L).toInt(), confirmBuf, keyOut
        )
        if (cfLen <= 0) return false
        sock.send(DatagramPacket(confirmBuf, cfLen, addr, port))

        val ackPkt = DatagramPacket(chBuf, chBuf.size)
        sock.receive(ackPkt)
        val kind = NativeBridge.nativeDecodeServerPacket(nativeCtxPtr, chBuf, ackPkt.length, decodeFields)
        if (kind == ProtocolConstants.PKT_PONG) {
            repo.savePairedKey(addr.hostAddress ?: "host", keyOut, epoch)
            return true
        }
        return false
    }

    private fun performStreamPairing(ins: java.io.InputStream, outs: OutputStream, pin: String): Boolean {
        val dis = DataInputStream(ins)
        val cNonce = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val reqBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
        val reqLen = NativeBridge.nativeEncodePairRequest(
            nativeCtxPtr, cNonce, Build.MODEL.hashCode().toLong(), (System.nanoTime() / 1000L).toInt(), reqBuf
        )
        if (reqLen <= 0) return false
        writeLengthPrefixed(outs, reqBuf, reqLen)

        val chBytes = readLengthPrefixed(dis) ?: return false
        val sNonce = ByteArray(16)
        val epoch = NativeBridge.nativeDecodePairChallengeNonce(chBytes, chBytes.size, sNonce)
        if (epoch <= 0) return false

        val confirmBuf = ByteArray(ProtocolConstants.MAX_FRAME_SIZE)
        val keyOut = ByteArray(32)
        val cfLen = NativeBridge.nativeDerivePairConfirm(
            nativeCtxPtr, pin, cNonce, sNonce, epoch, (System.nanoTime() / 1000L).toInt(), confirmBuf, keyOut
        )
        if (cfLen <= 0) return false
        writeLengthPrefixed(outs, confirmBuf, cfLen)

        val ackBytes = readLengthPrefixed(dis) ?: return false
        val kind = NativeBridge.nativeDecodeServerPacket(nativeCtxPtr, ackBytes, ackBytes.size, decodeFields)
        return kind == ProtocolConstants.PKT_PONG
    }

    @SuppressLint("MissingPermission")
    private fun startHighFreqTxLoop() {
        txTask?.cancel(false)
        val hz = inputEngine.currentProfile.get().pollingHz.coerceIn(30, 240)
        val periodUs = (1_000_000L / hz).coerceAtLeast(4_000L)

        txTask = txScheduler.scheduleAtFixedRate({
            if (!active.get()) return@scheduleAtFixedRate
            try {
                if (activeMode == ConnectionMode.BLUETOOTH_HID) {
                    val hid = btHidDevice
                    val host = btHidHostDevice
                    if (hid != null && host != null && hasBtPermission()) {
                        inputEngine.buildHidReport(hidReportBuf)
                        hid.sendReport(host, 1, hidReportBuf)
                        packetsSent++
                    }
                    inputEngine.publishVisualSnapshot()
                    return@scheduleAtFixedRate
                }

                if (nativeCtxPtr == 0L) return@scheduleAtFixedRate
                val t0 = System.nanoTime()
                val tsUs = (t0 / 1000L).toInt()
                val n = inputEngine.sampleAndEncodeFrame(nativeCtxPtr, tsUs, txFrameBuf)
                val t1 = System.nanoTime()
                encodeUs = encodeUs * 0.85f + ((t1 - t0) / 1000f) * 0.15f

                if (n > 0) {
                    sendFrameRaw(txFrameBuf, n)
                    packetsSent++
                }

                pingCounter++
                if (pingCounter % (hz / 4).coerceAtLeast(10) == 0) {
                    val pn = NativeBridge.nativeEncodePing(nativeCtxPtr, tsUs, lastRttUs, pingBuf)
                    if (pn > 0) sendFrameRaw(pingBuf, pn)
                }

                if (pingCounter % 4 == 0) {
                    inputEngine.publishVisualSnapshot()
                    refreshTelemetryMetrics(hz.toFloat())
                }
            } catch (_: Exception) {
                handleUnexpectedDrop()
            }
        }, 0L, periodUs, TimeUnit.MICROSECONDS)
    }

    private fun sendFrameRaw(buf: ByteArray, len: Int) {
        when (activeMode) {
            ConnectionMode.WIFI_UDP, ConnectionMode.USB_TETHER -> {
                val sock = udpSocket ?: return
                val addr = targetUdpAddr ?: return
                sock.send(DatagramPacket(buf, len, addr, targetUdpPort))
            }
            ConnectionMode.USB_ADB, ConnectionMode.BLUETOOTH_RFCOMM -> {
                val os = streamOut ?: return
                synchronized(os) {
                    writeLengthPrefixed(os, buf, len)
                }
            }
            else -> Unit
        }
    }

    private fun startUdpReceiver(sock: DatagramSocket) {
        ioExecutor.execute {
            val pkt = DatagramPacket(rxFrameBuf, rxFrameBuf.size)
            while (active.get() && !sock.isClosed) {
                try {
                    sock.receive(pkt)
                    handleDecodedServerPacket(rxFrameBuf, pkt.length)
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun startStreamReceiver(dis: DataInputStream, mode: ConnectionMode) {
        ioExecutor.execute {
            while (active.get()) {
                val bytes = readLengthPrefixed(dis) ?: break
                handleDecodedServerPacket(bytes, bytes.size)
            }
            if (active.get() && activeMode == mode) {
                handleUnexpectedDrop()
            }
        }
    }

    private fun handleDecodedServerPacket(buf: ByteArray, len: Int) {
        if (nativeCtxPtr == 0L) return
        val kind = NativeBridge.nativeDecodeServerPacket(nativeCtxPtr, buf, len, decodeFields)
        when (kind) {
            ProtocolConstants.PKT_PONG -> {
                val nowUs = (System.nanoTime() / 1000L).toInt()
                val rttUs = (nowUs - decodeFields[3]).coerceIn(100, 500_000)
                lastRttUs = rttUs
                packetsAcked++
                val ms = rttUs / 1000f
                rttEmaMs = if (rttEmaMs == 0f) ms else (rttEmaMs * 0.8f + ms * 0.2f)
                jitterMs += (kotlin.math.abs(ms - prevRttMs) - jitterMs) / 8f
                prevRttMs = ms
                synchronized(rttRing) {
                    if (rttRing.size >= 40) rttRing.removeFirst()
                    rttRing.addLast(ms)
                }
            }
            ProtocolConstants.PKT_RUMBLE_FEEDBACK -> {
                val low = decodeFields[3]
                val high = decodeFields[4]
                val dur = decodeFields[5]
                inputEngine.triggerRumble(low, high, dur)
                _telemetry.value = _telemetry.value.copy(lastRumbleLow = low, lastRumbleHigh = high)
            }
            ProtocolConstants.PKT_DISCONNECT -> {
                disconnect()
            }
        }
    }

    private fun handleUnexpectedDrop() {
        val prevMode = activeMode
        if (!active.getAndSet(false)) return
        txTask?.cancel(false)
        inputEngine.neutralizeAll()
        if (!reconnectEnabled.get()) return

        ioExecutor.execute {
            updateTelemetry(ConnectionMode.DISCONNECTED, "Connection interrupted — attempting auto-reconnect...", "", false)
            Thread.sleep(900)
            if (!reconnectEnabled.get()) return@execute
            when (prevMode) {
                ConnectionMode.WIFI_UDP -> if (lastHostIp.isNotEmpty()) connectWifiUdp(lastHostIp, targetUdpPort, lastPin)
                ConnectionMode.USB_ADB -> connectUsbWired(lastPin)
                ConnectionMode.BLUETOOTH_RFCOMM -> if (lastBtAddress.isNotEmpty()) connectBluetoothRfcomm(lastBtAddress, lastPin)
                else -> Unit
            }
        }
    }

    private fun refreshTelemetryMetrics(txHz: Float) {
        val loss = 0f
        val quality = (100f - rttEmaMs * 1.1f - jitterMs * 1.5f).coerceIn(0f, 100f).toInt()
        val hist = synchronized(rttRing) { rttRing.toList() }
        _telemetry.value = _telemetry.value.copy(
            rttMs = rttEmaMs,
            jitterMs = jitterMs,
            packetLossPct = loss,
            txHz = txHz,
            encodeTimeUs = encodeUs,
            qualityScore = quality,
            packetsSent = packetsSent,
            packetsAcked = packetsAcked,
            rttHistoryMs = hist
        )
    }

    private fun updateTelemetry(mode: ConnectionMode, status: String, peer: String, encrypted: Boolean) {
        _telemetry.value = _telemetry.value.copy(
            connectionMode = mode,
            statusText = status,
            peerAddress = peer,
            isPairedEncrypted = encrypted
        )
    }

    private fun writeLengthPrefixed(os: OutputStream, data: ByteArray, len: Int) {
        val hdr = byteArrayOf((len and 0xFF).toByte(), ((len shr 8) and 0xFF).toByte())
        os.write(hdr)
        os.write(data, 0, len)
        os.flush()
    }

    private fun readLengthPrefixed(dis: DataInputStream): ByteArray? {
        return try {
            val lo = dis.readUnsignedByte()
            val hi = dis.readUnsignedByte()
            val len = lo or (hi shl 8)
            if (len <= 0 || len > 128) return null
            val buf = ByteArray(len)
            dis.readFully(buf)
            buf
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        // Standard 11-byte HID Gamepad Report Descriptor (Report ID 1) for BluetoothHidDevice mode
        val GAMEPAD_HID_DESCRIPTOR = byteArrayOf(
            0x05, 0x01,       // Usage Page (Generic Desktop)
            0x09, 0x05,       // Usage (Game Pad)
            0xA1.toByte(), 0x01, // Collection (Application)
            0x85.toByte(), 0x01, // Report ID (1)
            0x05, 0x09,       //   Usage Page (Button)
            0x19, 0x01,       //   Usage Minimum (1)
            0x29, 0x18,       //   Usage Maximum (24)
            0x15, 0x00,       //   Logical Minimum (0)
            0x25, 0x01,       //   Logical Maximum (1)
            0x75, 0x01,       //   Report Size (1)
            0x95.toByte(), 0x18, // Report Count (24 bits = 3 bytes)
            0x81.toByte(), 0x02, // Input (Data,Var,Abs)
            0x05, 0x01,       //   Usage Page (Generic Desktop)
            0x09, 0x30,       //   Usage (X)
            0x09, 0x31,       //   Usage (Y)
            0x09, 0x32,       //   Usage (Z)
            0x09, 0x35,       //   Usage (Rz)
            0x15, 0x81.toByte(), // Logical Minimum (-127)
            0x25, 0x7F,       //   Logical Maximum (127)
            0x75, 0x08,       //   Report Size (8)
            0x95.toByte(), 0x04, // Report Count (4)
            0x81.toByte(), 0x02, // Input (Data,Var,Abs)
            0x05, 0x02,       //   Usage Page (Simulation Controls)
            0x09, 0xC5.toByte(), // Usage (Brake)
            0x09, 0xC4.toByte(), // Usage (Accelerator)
            0x15, 0x00,       //   Logical Minimum (0)
            0x26, 0xFF.toByte(), 0x00, // Logical Maximum (255)
            0x75, 0x08,       //   Report Size (8)
            0x95.toByte(), 0x02, // Report Count (2)
            0x81.toByte(), 0x02, // Input (Data,Var,Abs)
            0x05, 0x01,       //   Usage Page (Generic Desktop)
            0x09, 0x33,       //   Usage (Rx - Wheel)
            0x09, 0x34,       //   Usage (Ry - Gear)
            0x15, 0x81.toByte(), // Logical Minimum (-127)
            0x25, 0x7F,       //   Logical Maximum (127)
            0x75, 0x08,       //   Report Size (8)
            0x95.toByte(), 0x02, // Report Count (2)
            0x81.toByte(), 0x02, // Input (Data,Var,Abs)
            0xC0.toByte()     // End Collection
        )
    }
}
