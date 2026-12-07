package com.nexus.gamebridge

import android.Manifest
import android.content.pm.ActivityInfo
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.nexus.gamebridge.data.OfflineRepository
import com.nexus.gamebridge.input.ControllerInputEngine
import com.nexus.gamebridge.model.AppScreen
import com.nexus.gamebridge.model.ControllerProfile
import com.nexus.gamebridge.model.ProfileMode
import com.nexus.gamebridge.network.TransportManager
import com.nexus.gamebridge.ui.screens.CalibrationScreen
import com.nexus.gamebridge.ui.screens.ConnectionDashboardScreen
import com.nexus.gamebridge.ui.screens.ControllerSurfaceScreen
import com.nexus.gamebridge.ui.screens.PerformanceMonitorScreen
import com.nexus.gamebridge.ui.screens.ProfileManagerScreen
import com.nexus.gamebridge.ui.theme.NexusTheme
import com.nexus.gamebridge.ui.theme.paletteForSkin

class MainActivity : ComponentActivity() {
    private lateinit var repo: OfflineRepository
    private lateinit var inputEngine: ControllerInputEngine
    private lateinit var transportManager: TransportManager

    private val btPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) {
        transportManager.refreshBluetoothDevices()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        repo = OfflineRepository(this)
        inputEngine = ControllerInputEngine(this)
        transportManager = TransportManager(this, repo, inputEngine)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            btPermissionLauncher.launch(
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
            )
        } else {
            transportManager.refreshBluetoothDevices()
        }

        setContent {
            var profiles by remember { mutableStateOf(repo.loadProfiles()) }
            var activeId by remember { mutableStateOf(repo.getActiveProfileId()) }
            val activeProfile = profiles.firstOrNull { it.id == activeId } ?: profiles.first()

            var currentScreen by remember { mutableStateOf(AppScreen.CONTROLLER) }
            var editLayoutMode by remember { mutableStateOf(false) }
            var keepScreenOn by remember { mutableStateOf(repo.isKeepScreenOn()) }
            var immersive by remember { mutableStateOf(repo.isImmersiveFullscreen()) }

            val telemetry by transportManager.telemetry.collectAsState()
            val visual by inputEngine.visualState.collectAsState()
            val hosts by transportManager.discoveredHosts.collectAsState()
            val btDevices by transportManager.bondedBtDevices.collectAsState()
            val palette = paletteForSkin(activeProfile.skin)

            LaunchedEffect(activeProfile) {
                inputEngine.updateProfile(activeProfile)
            }

            LaunchedEffect(currentScreen, activeProfile.forceLandscape, immersive, keepScreenOn) {
                requestedOrientation = if (currentScreen == AppScreen.CONTROLLER && activeProfile.forceLandscape) {
                    ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                } else {
                    ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                }

                if (keepScreenOn) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

                WindowCompat.setDecorFitsSystemWindows(window, false)
                val insetsCtrl = WindowInsetsControllerCompat(window, window.decorView)
                if (immersive && currentScreen == AppScreen.CONTROLLER) {
                    insetsCtrl.hide(WindowInsetsCompat.Type.systemBars())
                    insetsCtrl.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                } else {
                    insetsCtrl.show(WindowInsetsCompat.Type.systemBars())
                }
            }

            NexusTheme(activeProfile.skin) {
                Column(modifier = Modifier.fillMaxSize().background(palette.background)) {
                    if (currentScreen != AppScreen.CONTROLLER) {
                        Row(
                            horizontalArrangement = Arrangement.SpaceEvenly,
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(palette.surface)
                                .padding(horizontal = 8.dp, vertical = 10.dp)
                        ) {
                            AppScreen.entries.forEach { scr ->
                                val sel = scr == currentScreen
                                Text(
                                    text = scr.label,
                                    color = if (sel) palette.background else palette.textPrimary,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(if (sel) palette.primaryAccent else palette.card)
                                        .clickable {
                                            currentScreen = scr
                                            if (scr == AppScreen.CONNECTION) {
                                                transportManager.refreshBluetoothDevices()
                                                transportManager.scanLanAndUsbHosts()
                                            }
                                        }
                                        .padding(horizontal = 10.dp, vertical = 6.dp)
                                )
                            }
                        }
                    }

                    when (currentScreen) {
                        AppScreen.CONTROLLER -> ControllerSurfaceScreen(
                            profile = activeProfile,
                            visual = visual,
                            telemetry = telemetry,
                            palette = palette,
                            editLayoutMode = editLayoutMode,
                            inputEngine = inputEngine,
                            onToggleEditMode = { editLayoutMode = !editLayoutMode },
                            onUpdateProfile = { updated ->
                                profiles = profiles.map { if (it.id == updated.id) updated else it }
                                repo.saveProfiles(profiles)
                            },
                            onOpenMenu = { currentScreen = AppScreen.CONNECTION }
                        )
                        AppScreen.CONNECTION -> ConnectionDashboardScreen(
                            telemetry = telemetry,
                            discoveredHosts = hosts,
                            bondedBt = btDevices,
                            initialIp = repo.getLastManualIp(),
                            initialPin = repo.getLastPin(),
                            palette = palette,
                            onScanLan = { transportManager.scanLanAndUsbHosts() },
                            onConnectWifi = { ip, pin -> transportManager.connectWifiUdp(ip, pin = pin) },
                            onConnectUsb = { pin -> transportManager.connectUsbWired(pin) },
                            onRefreshBt = { transportManager.refreshBluetoothDevices() },
                            onConnectBtRfcomm = { addr, pin -> transportManager.connectBluetoothRfcomm(addr, pin) },
                            onConnectBtHid = { addr -> transportManager.connectBluetoothHidDirect(addr) },
                            onDisconnect = { transportManager.disconnect() },
                            onParseQr = { transportManager.parseQrPairingPayload(it) }
                        )
                        AppScreen.PROFILES -> ProfileManagerScreen(
                            profiles = profiles,
                            activeId = activeId,
                            palette = palette,
                            onSelectProfile = { id ->
                                activeId = id
                                repo.setActiveProfileId(id)
                                currentScreen = AppScreen.CONTROLLER
                            },
                            onCreateCustomProfile = { name ->
                                val id = "custom-${System.currentTimeMillis()}"
                                val created = ControllerProfile(
                                    id = id,
                                    name = name,
                                    mode = ProfileMode.CUSTOM,
                                    skin = activeProfile.skin
                                )
                                profiles = profiles + created
                                repo.saveProfiles(profiles)
                                activeId = id
                                repo.setActiveProfileId(id)
                            },
                            onDeleteProfile = { delId ->
                                profiles = profiles.filterNot { it.id == delId }
                                repo.saveProfiles(profiles)
                                if (activeId == delId) {
                                    activeId = profiles.first().id
                                    repo.setActiveProfileId(activeId)
                                }
                            },
                            onUpdateSkin = { skin ->
                                val updated = activeProfile.copy(skin = skin)
                                profiles = profiles.map { if (it.id == updated.id) updated else it }
                                repo.saveProfiles(profiles)
                            }
                        )
                        AppScreen.CALIBRATION -> CalibrationScreen(
                            profile = activeProfile,
                            keepScreenOn = keepScreenOn,
                            immersiveMode = immersive,
                            palette = palette,
                            onUpdateProfile = { updated ->
                                profiles = profiles.map { if (it.id == updated.id) updated else it }
                                repo.saveProfiles(profiles)
                            },
                            onToggleKeepScreenOn = { v ->
                                keepScreenOn = v
                                repo.setKeepScreenOn(v)
                            },
                            onToggleImmersive = { v ->
                                immersive = v
                                repo.setImmersiveFullscreen(v)
                            }
                        )
                        AppScreen.PERFORMANCE -> PerformanceMonitorScreen(
                            telemetry = telemetry,
                            palette = palette
                        )
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        inputEngine.shutdown()
        transportManager.shutdown()
        super.onDestroy()
    }
}
