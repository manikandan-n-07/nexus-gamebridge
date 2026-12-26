import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../models/controller_models.dart';
import '../protocol/nxgb_protocol.dart';
import 'device_bridge.dart';
import 'input_engine.dart';

class TransportService {
  TransportService({required this.inputEngine})
      : telemetry = ValueNotifier(const TelemetrySnapshot()),
        discoveredHosts = ValueNotifier(const []),
        isScanning = ValueNotifier(false) {
    inputEngine.onUrgentInput = _onUrgentInput;
  }

  final ControllerInputEngine inputEngine;
  final ValueNotifier<TelemetrySnapshot> telemetry;
  final ValueNotifier<List<DiscoveredHost>> discoveredHosts;
  final ValueNotifier<bool> isScanning;

  final NxgbCodec _codec = NxgbCodec();
  final Stopwatch _clock = Stopwatch()..start();

  RawDatagramSocket? _udpSocket;
  StreamSubscription<RawSocketEvent>? _udpSub;
  Socket? _tcpSocket;
  StreamSubscription<Uint8List>? _tcpSub;
  Timer? _txTimer;
  Timer? _scanTimer;
  Timer? _pongWarnTimer;
  Completer<void>? _scanCompleter;
  Completer<DecodedServerPacket?>? _pairingWaiter;

  InternetAddress? _targetAddr;
  int _targetPort = ProtocolConstants.defaultUdpPort;
  ConnectionMode _activeMode = ConnectionMode.disconnected;
  bool _active = false;
  bool _connecting = false;
  bool _disposed = false;

  int _packetsSent = 0;
  int _packetsAcked = 0;
  int _lastRttUs = 0;
  double _rttEmaMs = 0.0;
  double _prevRttMs = 0.0;
  double _jitterMs = 0.0;
  int _pingCounter = 0;
  int _lastUrgentUs = 0;
  bool _gotServerReply = false;
  final List<double> _rttHistory = [];
  final List<String> _logs = [];
  final List<int> _tcpRxBuffer = [];

  int _nowUs() => _clock.elapsedMicroseconds & 0xFFFFFFFF;

  void _log(String msg) {
    if (_disposed) return;
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    _logs.add('[$ts] $msg');
    if (_logs.length > 40) _logs.removeAt(0);
    telemetry.value = telemetry.value.copyWith(logs: List.unmodifiable(_logs));
  }

  void reportClientError(String msg) {
    if (_disposed) return;
    _log('ERR: $msg');
    telemetry.value = telemetry.value.copyWith(statusText: msg);
  }

  Future<void> scanHosts() async {
    if (isScanning.value) return;
    isScanning.value = true;
    final found = <DiscoveredHost>[];
    RawDatagramSocket? sock;
    StreamSubscription<RawSocketEvent>? sub;

    try {
      await DeviceBridge.acquireMulticastLock();
      final hints = await DeviceBridge.getNetworkHints();
      final targets = <String>{'255.255.255.255'};
      targets.addAll(hints['broadcasts'] ?? const []);

      try {
        final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final nif in ifaces) {
          for (final addr in nif.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4 && !addr.isLoopback) {
              targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
            }
          }
        }
      } catch (_) {}

      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;

      sub = sock.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          while (true) {
            final dg = sock?.receive();
            if (dg == null) break;
            final decoded = _codec.decodeServerPacket(dg.data);
            if (decoded != null && decoded.packetType == ProtocolConstants.pktDiscoveryReply) {
              final ip = dg.address.address;
              if (!found.any((h) => h.ip == ip)) {
                found.add(
                  DiscoveredHost(
                    name: decoded.hostName,
                    ip: ip,
                    port: decoded.hostPort == 0 ? ProtocolConstants.defaultUdpPort : decoded.hostPort,
                    requiresPin: decoded.discoveryFlags != 0,
                    source: 'Wi-Fi / Hotspot',
                  ),
                );
              }
            }
          }
        },
        onError: (_) {},
      );

      final query = _codec.encodeDiscoveryQuery(_nowUs());
      for (final target in targets) {
        final addr = InternetAddress.tryParse(target);
        if (addr == null) continue;
        try {
          sock.send(query, addr, ProtocolConstants.defaultDiscoveryPort);
        } catch (_) {}
      }

      final scanWait = Completer<void>();
      _scanCompleter = scanWait;
      _scanTimer?.cancel();
      _scanTimer = Timer(const Duration(milliseconds: 900), () {
        if (!scanWait.isCompleted) scanWait.complete();
      });
      await scanWait.future;
      _scanTimer = null;
      _scanCompleter = null;
      if (_disposed) return;

      for (final gw in hints['usbGateways'] ?? const <String>[]) {
        if (!found.any((h) => h.ip == gw)) {
          found.add(
            DiscoveredHost(
              name: 'USB Tethering PC',
              ip: gw,
              port: ProtocolConstants.defaultUdpPort,
              requiresPin: false,
              source: 'USB RNDIS',
            ),
          );
        }
      }

      if (_disposed) return;
      discoveredHosts.value = List.unmodifiable(found);
      _log('Scan complete: found ${found.length} PC host(s)');
    } catch (e) {
      _log('Discovery error: $e');
    } finally {
      try {
        await sub?.cancel();
      } catch (_) {}
      try {
        sock?.close();
      } catch (_) {}
      await DeviceBridge.releaseMulticastLock();
      if (!_disposed) isScanning.value = false;
    }
  }

  Future<void> connectWifiUdp(String hostIp, {int port = ProtocolConstants.defaultUdpPort, String pin = ''}) async {
    if (_connecting) return;
    _connecting = true;
    final cleanIp = hostIp.trim();
    final cleanPin = pin.trim();

    try {
      await disconnect(silent: true);

      if (cleanIp.isEmpty) {
        _setDisconnected('Enter PC IPv4 (e.g. 10.106.28.235) or tap Auto-Discover PC.');
        return;
      }

      _updateStatus(ConnectionMode.wifiUdp, 'Connecting to $cleanIp:$port...', cleanIp, false);

      InternetAddress? resolved = InternetAddress.tryParse(cleanIp);
      if (resolved == null) {
        try {
          final list = await InternetAddress.lookup(cleanIp, type: InternetAddressType.IPv4)
              .timeout(const Duration(seconds: 2));
          if (list.isNotEmpty) resolved = list.first;
        } catch (_) {}
      }

      if (resolved == null) {
        _setDisconnected('Invalid or unreachable host "$cleanIp". Check hotspot / PC IPv4.');
        return;
      }

      final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = false;
      _udpSocket = sock;
      _targetAddr = resolved;
      _targetPort = port;
      _activeMode = ConnectionMode.wifiUdp;
      _gotServerReply = false;
      _codec.resetSession();

      _udpSub = sock.listen(
        (event) {
          if (event == RawSocketEvent.read) {
            while (true) {
              Datagram? dg;
              try {
                dg = sock.receive();
              } catch (_) {
                break;
              }
              if (dg == null) break;
              _handleServerPacket(dg.data);
            }
          }
        },
        onError: (Object err) {
          _log('UDP socket error: $err');
        },
        onDone: () {
          if (_active && _activeMode == ConnectionMode.wifiUdp) {
            _setDisconnected('Wi-Fi connection closed.');
          }
        },
      );

      var encrypted = false;
      if (cleanPin.isNotEmpty) {
        encrypted = await _performUdpPairing(sock, resolved, port, cleanPin);
        if (!encrypted) {
          await disconnect(silent: true);
          _setDisconnected('Pairing failed or timed out. Check PIN / PC Firewall UDP 48720.');
          return;
        }
      }

      _active = true;
      // Send initial ping to confirm reachability
      try {
        sock.send(_codec.encodePing(_nowUs(), 0), resolved, port);
      } catch (_) {}

      _updateStatus(
        ConnectionMode.wifiUdp,
        encrypted ? 'Connected (Wi-Fi Encrypted)' : 'Streaming to $cleanIp:$port (awaiting Pong...)',
        cleanIp,
        encrypted,
      );
      _log('UDP stream started -> $cleanIp:$port (encrypted=$encrypted)');
      _startTxLoop();

      _pongWarnTimer?.cancel();
      _pongWarnTimer = Timer(const Duration(seconds: 2), () {
        if (!_disposed && _active && _activeMode == ConnectionMode.wifiUdp && !_gotServerReply) {
          telemetry.value = telemetry.value.copyWith(
            statusText:
                'Sending to $cleanIp:$port — no PC reply yet. Ensure pc-background is running & UDP 48720 is allowed in Windows Firewall.',
          );
        }
      });
    } catch (e) {
      await disconnect(silent: true);
      _setDisconnected('Wi-Fi connect failed: $e');
    } finally {
      _connecting = false;
    }
  }

  Future<void> connectUsbWired({String pin = '', int port = ProtocolConstants.defaultUsbTcpPort}) async {
    if (_connecting) return;
    _connecting = true;
    final cleanPin = pin.trim();

    try {
      await disconnect(silent: true);
      _updateStatus(
        ConnectionMode.usbAdb,
        'Connecting USB Wired (127.0.0.1:$port)...',
        '127.0.0.1',
        false,
      );

      final sock = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(seconds: 2),
      );
      try {
        sock.setOption(SocketOption.tcpNoDelay, true);
      } catch (_) {}

      _tcpSocket = sock;
      _activeMode = ConnectionMode.usbAdb;
      _gotServerReply = false;
      _tcpRxBuffer.clear();
      _codec.resetSession();

      _tcpSub = sock.listen(
        _onTcpBytes,
        onError: (Object err) {
          _log('USB TCP error: $err');
          unawaited(disconnect(silent: true));
          _setDisconnected('USB connection lost: $err');
        },
        onDone: () {
          if (_active && _activeMode == ConnectionMode.usbAdb) {
            unawaited(disconnect(silent: true));
            _setDisconnected('USB host closed connection.');
          }
        },
      );

      var encrypted = false;
      if (cleanPin.isNotEmpty) {
        encrypted = await _performTcpPairing(sock, cleanPin);
        if (!encrypted) {
          await disconnect(silent: true);
          _setDisconnected('USB pairing failed or wrong PIN.');
          return;
        }
      }

      _active = true;
      _sendTcpFrame(_codec.encodePing(_nowUs(), 0));
      _updateStatus(
        ConnectionMode.usbAdb,
        encrypted ? 'Connected USB Wired (Encrypted)' : 'Connected USB Wired (ADB)',
        '127.0.0.1',
        encrypted,
      );
      _log('USB ADB TCP connected (encrypted=$encrypted)');
      _startTxLoop();
    } catch (e) {
      await disconnect(silent: true);
      _setDisconnected(
        'USB ADB unavailable. Turn on USB Debugging, plug USB cable, and start pc-background on PC.',
      );
    } finally {
      _connecting = false;
    }
  }

  Future<bool> _performUdpPairing(
    RawDatagramSocket sock,
    InternetAddress addr,
    int port,
    String pin,
  ) async {
    final cNonce = _randomBytes16();
    final waiter1 = Completer<DecodedServerPacket?>();
    _pairingWaiter = waiter1;
    try {
      sock.send(_codec.encodePairRequest(cNonce, 0x4E584742, _nowUs()), addr, port);
      final chal = await waiter1.future.timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      if (chal == null || chal.packetType != ProtocolConstants.pktPairChallenge || chal.serverNonce == null) {
        return false;
      }

      final waiter2 = Completer<DecodedServerPacket?>();
      _pairingWaiter = waiter2;
      final confirmBytes = _codec.encodePairConfirmAndSetKey(
        pin,
        cNonce,
        chal.serverNonce!,
        chal.sessionEpoch,
        _nowUs(),
      );
      sock.send(confirmBytes, addr, port);
      final ack = await waiter2.future.timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      return ack != null && ack.packetType == ProtocolConstants.pktPong;
    } catch (_) {
      return false;
    } finally {
      _pairingWaiter = null;
    }
  }

  Future<bool> _performTcpPairing(Socket sock, String pin) async {
    final cNonce = _randomBytes16();
    final waiter1 = Completer<DecodedServerPacket?>();
    _pairingWaiter = waiter1;
    try {
      _sendTcpFrame(_codec.encodePairRequest(cNonce, 0x4E584742, _nowUs()));
      final chal = await waiter1.future.timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      if (chal == null || chal.packetType != ProtocolConstants.pktPairChallenge || chal.serverNonce == null) {
        return false;
      }

      final waiter2 = Completer<DecodedServerPacket?>();
      _pairingWaiter = waiter2;
      final confirmBytes = _codec.encodePairConfirmAndSetKey(
        pin,
        cNonce,
        chal.serverNonce!,
        chal.sessionEpoch,
        _nowUs(),
      );
      _sendTcpFrame(confirmBytes);
      final ack = await waiter2.future.timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      return ack != null && ack.packetType == ProtocolConstants.pktPong;
    } catch (_) {
      return false;
    } finally {
      _pairingWaiter = null;
    }
  }

  void _onTcpBytes(Uint8List chunk) {
    _tcpRxBuffer.addAll(chunk);
    while (_tcpRxBuffer.length >= 2) {
      final frameLen = _tcpRxBuffer[0] | (_tcpRxBuffer[1] << 8);
      if (frameLen <= 0 || frameLen > 128) {
        _tcpRxBuffer.clear();
        break;
      }
      if (_tcpRxBuffer.length < 2 + frameLen) break;
      final frame = Uint8List.fromList(_tcpRxBuffer.sublist(2, 2 + frameLen));
      _tcpRxBuffer.removeRange(0, 2 + frameLen);
      _handleServerPacket(frame);
    }
  }

  void _handleServerPacket(Uint8List data) {
    if (_disposed) return;
    final pkt = _codec.decodeServerPacket(data);
    if (pkt == null) return;

    final waiter = _pairingWaiter;
    if (waiter != null && !waiter.isCompleted) {
      if (pkt.packetType == ProtocolConstants.pktPairChallenge ||
          pkt.packetType == ProtocolConstants.pktPong) {
        waiter.complete(pkt);
        return;
      }
    }

    switch (pkt.packetType) {
      case ProtocolConstants.pktPong:
        _gotServerReply = true;
        final nowUs = _nowUs();
        final rttUs = ((nowUs - pkt.originTimestampUs) & 0xFFFFFFFF).clamp(100, 500000);
        _lastRttUs = rttUs;
        _packetsAcked++;
        final ms = rttUs / 1000.0;
        _rttEmaMs = _rttEmaMs == 0.0 ? ms : (_rttEmaMs * 0.8 + ms * 0.2);
        _jitterMs += ((ms - _prevRttMs).abs() - _jitterMs) / 8.0;
        _prevRttMs = ms;
        if (_rttHistory.length >= 40) _rttHistory.removeAt(0);
        _rttHistory.add(ms);

        final modeLabel = _activeMode == ConnectionMode.usbAdb
            ? 'Connected USB Wired (ADB)'
            : (_codec.cipher != null ? 'Connected (Wi-Fi Encrypted)' : 'Connected (Wi-Fi / Hotspot)');
        telemetry.value = telemetry.value.copyWith(statusText: modeLabel);
        break;

      case ProtocolConstants.pktRumbleFeedback:
        inputEngine.triggerRumble(pkt.lowFreq, pkt.highFreq, pkt.durationMs);
        telemetry.value = telemetry.value.copyWith(
          lastRumbleLow: pkt.lowFreq,
          lastRumbleHigh: pkt.highFreq,
        );
        break;

      case ProtocolConstants.pktDisconnect:
        unawaited(disconnect(silent: true));
        _setDisconnected('Disconnected by PC host.');
        break;
    }
  }

  void _onUrgentInput({bool force = false}) {
    if (!_active || _disposed) return;
    final tsUs = _nowUs();
    if (!force && ((tsUs - _lastUrgentUs) & 0xFFFFFFFF) < 2000) {
      return;
    }
    _lastUrgentUs = tsUs;
    try {
      final frame = inputEngine.sampleAndEncode(_codec, tsUs);
      _sendFrame(frame);
      _packetsSent++;
    } catch (_) {}
  }

  void _startTxLoop() {
    _txTimer?.cancel();
    final hz = inputEngine.profile.pollingHz.clamp(30, 240);
    final periodUs = math.max(4000, 1000000 ~/ hz);

    _txTimer = Timer.periodic(Duration(microseconds: periodUs), (_) {
      if (!_active) return;
      try {
        final tsUs = _nowUs();
        final frame = inputEngine.sampleAndEncode(_codec, tsUs);
        _sendFrame(frame);
        _packetsSent++;

        _pingCounter++;
        final pingEvery = math.max(10, hz ~/ 4);
        if (_pingCounter % pingEvery == 0) {
          _sendFrame(_codec.encodePing(tsUs, _lastRttUs));
        }

        if (_pingCounter % 2 == 0 || inputEngine.needsUiSync) {
          inputEngine.publishSnapshot();
        }
        if (_pingCounter % 4 == 0) {
          final quality = (100.0 - _rttEmaMs * 1.1 - _jitterMs * 1.5).clamp(0.0, 100.0).round();
          telemetry.value = telemetry.value.copyWith(
            rttMs: _rttEmaMs,
            jitterMs: _jitterMs,
            txHz: hz.toDouble(),
            qualityScore: quality,
            packetsSent: _packetsSent,
            packetsAcked: _packetsAcked,
            rttHistory: List.unmodifiable(_rttHistory),
          );
        }
      } catch (e) {
        _log('TX error: $e');
      }
    });
  }

  void _sendFrame(Uint8List frame) {
    if (_activeMode == ConnectionMode.wifiUdp || _activeMode == ConnectionMode.usbTether) {
      final sock = _udpSocket;
      final addr = _targetAddr;
      if (sock != null && addr != null) {
        try {
          sock.send(frame, addr, _targetPort);
        } catch (_) {}
      }
    } else if (_activeMode == ConnectionMode.usbAdb) {
      _sendTcpFrame(frame);
    }
  }

  void _sendTcpFrame(Uint8List frame) {
    final sock = _tcpSocket;
    if (sock == null) return;
    final packet = Uint8List(2 + frame.length);
    packet[0] = frame.length & 0xFF;
    packet[1] = (frame.length >> 8) & 0xFF;
    packet.setRange(2, 2 + frame.length, frame);
    try {
      sock.add(packet);
    } catch (_) {}
  }

  Future<void> disconnect({bool silent = false}) async {
    final wasActive = _active;
    _active = false;
    _txTimer?.cancel();
    _txTimer = null;
    _pongWarnTimer?.cancel();
    _pongWarnTimer = null;

    if (wasActive) {
      try {
        _sendFrame(_codec.encodeDisconnect(0, _nowUs()));
      } catch (_) {}
    }

    inputEngine.neutralizeAll();
    _codec.resetSession();

    try {
      await _udpSub?.cancel();
    } catch (_) {}
    try {
      _udpSocket?.close();
    } catch (_) {}
    try {
      await _tcpSub?.cancel();
    } catch (_) {}
    try {
      await _tcpSocket?.close();
    } catch (_) {}

    _udpSub = null;
    _udpSocket = null;
    _tcpSub = null;
    _tcpSocket = null;
    _targetAddr = null;
    _activeMode = ConnectionMode.disconnected;

    if (!silent) {
      _setDisconnected('Disconnected cleanly (inputs released)');
      _log('Disconnected');
    }
  }

  void _updateStatus(ConnectionMode mode, String status, String peer, bool encrypted) {
    if (_disposed) return;
    telemetry.value = telemetry.value.copyWith(
      connectionMode: mode,
      statusText: status,
      peerAddress: peer,
      isEncrypted: encrypted,
    );
  }

  void _setDisconnected(String status) {
    if (_disposed) return;
    telemetry.value = telemetry.value.copyWith(
      connectionMode: ConnectionMode.disconnected,
      statusText: status,
      peerAddress: '',
      isEncrypted: false,
      txHz: 0.0,
    );
  }

  Uint8List _randomBytes16() {
    final rng = math.Random.secure();
    return Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _scanTimer?.cancel();
    _scanTimer = null;
    if (_scanCompleter != null && !_scanCompleter!.isCompleted) {
      _scanCompleter!.complete();
    }
    unawaited(disconnect(silent: true));
    telemetry.dispose();
    discoveredHosts.dispose();
    isScanning.dispose();
  }
}
