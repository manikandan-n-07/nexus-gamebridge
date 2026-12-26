import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/controller_models.dart';
import 'services/device_bridge.dart';
import 'services/input_engine.dart';
import 'services/transport_service.dart';
import 'theme/bw_theme.dart';
import 'ui/screens/connect_screen.dart';
import 'ui/screens/controller_screen.dart';
import 'ui/screens/settings_screens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final inputEngine = ControllerInputEngine();
  final transport = TransportService(inputEngine: inputEngine);

  FlutterError.onError = (details) {
    transport.reportClientError(details.exceptionAsString());
  };

  runZonedGuarded(
    () => runApp(NexusGameBridgeApp(inputEngine: inputEngine, transport: transport)),
    (error, _) => transport.reportClientError(error.toString()),
  );
}

class NexusGameBridgeApp extends StatefulWidget {
  const NexusGameBridgeApp({
    super.key,
    required this.inputEngine,
    required this.transport,
  });

  final ControllerInputEngine inputEngine;
  final TransportService transport;

  @override
  State<NexusGameBridgeApp> createState() => _NexusGameBridgeAppState();
}

class _NexusGameBridgeAppState extends State<NexusGameBridgeApp> {
  AppPreferencesState _prefs = AppPreferencesState.defaults();
  AppTab _currentTab = AppTab.controller;

  ControllerProfile get _activeProfile =>
      _prefs.profiles.firstWhere((p) => p.id == _prefs.activeProfileId, orElse: () => _prefs.profiles.first);

  @override
  void initState() {
    super.initState();
    widget.inputEngine.updateProfile(_activeProfile);
    _initPrefs();
  }

  Future<void> _initPrefs() async {
    final raw = await DeviceBridge.loadPrefs();
    final loaded = AppPreferencesState.fromJsonString(raw);
    if (!mounted) return;
    setState(() {
      _prefs = loaded;
    });
    widget.inputEngine.updateProfile(_activeProfile);
    _syncSystemChrome();
  }

  Future<void> _savePrefs(AppPreferencesState next) async {
    setState(() => _prefs = next);
    widget.inputEngine.updateProfile(_activeProfile);
    _syncSystemChrome();
    await DeviceBridge.savePrefs(next.toJsonString());
  }

  void _updateActiveProfile(ControllerProfile updated) {
    final list = _prefs.profiles.map((p) => p.id == updated.id ? updated : p).toList();
    _savePrefs(
      AppPreferencesState(
        profiles: list,
        activeProfileId: _prefs.activeProfileId,
        lastIp: _prefs.lastIp,
        lastPin: _prefs.lastPin,
        keepScreenOn: _prefs.keepScreenOn,
        immersive: _prefs.immersive,
      ),
    );
  }

  void _syncSystemChrome() {
    final wantLandscape = _currentTab == AppTab.controller && _activeProfile.forceLandscape;
    SystemChrome.setPreferredOrientations(
      wantLandscape
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : DeviceOrientation.values,
    );
    DeviceBridge.setKeepScreenOn(_prefs.keepScreenOn);
    DeviceBridge.setImmersive(_prefs.immersive && _currentTab == AppTab.controller);
  }

  void _switchTab(AppTab tab) {
    setState(() => _currentTab = tab);
    _syncSystemChrome();
    if (tab == AppTab.connect) {
      widget.transport.scanHosts();
    }
  }

  @override
  void dispose() {
    widget.inputEngine.dispose();
    widget.transport.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NEXUS GAMEBRIDGE',
      debugShowCheckedModeBanner: false,
      theme: buildBwTheme(),
      home: Scaffold(
        backgroundColor: BwColors.bg,
        body: _currentTab == AppTab.controller
            ? ControllerScreen(
                profile: _activeProfile,
                inputEngine: widget.inputEngine,
                telemetry: widget.transport.telemetry,
                onOpenMenu: () => _switchTab(AppTab.connect),
                onUpdateProfile: _updateActiveProfile,
              )
            : SafeArea(
                      child: Column(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: const BoxDecoration(
                              color: BwColors.surface,
                              border: Border(bottom: BorderSide(color: BwColors.border)),
                            ),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: AppTab.values.map((tab) {
                                  final sel = tab == _currentTab;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: GestureDetector(
                                      onTap: () => _switchTab(tab),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                        decoration: BoxDecoration(
                                          color: sel ? BwColors.white : BwColors.card,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: sel ? BwColors.white : BwColors.border,
                                          ),
                                        ),
                                        child: Text(
                                          tab.label,
                                          style: TextStyle(
                                            color: sel ? BwColors.black : BwColors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                          Expanded(child: _buildMenuBody()),
                        ],
                      ),
                    ),
      ),
    );
  }

  Widget _buildMenuBody() {
    switch (_currentTab) {
      case AppTab.controller:
        return const SizedBox.shrink();
      case AppTab.connect:
        return ConnectScreen(
          telemetry: widget.transport.telemetry,
          discoveredHosts: widget.transport.discoveredHosts,
          isScanning: widget.transport.isScanning,
          initialIp: _prefs.lastIp,
          initialPin: _prefs.lastPin,
          onScanHosts: widget.transport.scanHosts,
          onConnectWifi: (ip, pin) {
            final cleanIp = ip.trim();
            final cleanPin = pin.trim();
            if (cleanIp.isNotEmpty) {
              _savePrefs(
                AppPreferencesState(
                  profiles: _prefs.profiles,
                  activeProfileId: _prefs.activeProfileId,
                  lastIp: cleanIp,
                  lastPin: cleanPin,
                  keepScreenOn: _prefs.keepScreenOn,
                  immersive: _prefs.immersive,
                ),
              );
            }
            widget.transport.connectWifiUdp(cleanIp, pin: cleanPin);
          },
          onConnectUsb: (pin) => widget.transport.connectUsbWired(pin: pin),
          onDisconnect: widget.transport.disconnect,
        );
      case AppTab.profiles:
        return ProfilesScreen(
          profiles: _prefs.profiles,
          activeId: _prefs.activeProfileId,
          onSelectProfile: (id) async {
            await _savePrefs(
              AppPreferencesState(
                profiles: _prefs.profiles,
                activeProfileId: id,
                lastIp: _prefs.lastIp,
                lastPin: _prefs.lastPin,
                keepScreenOn: _prefs.keepScreenOn,
                immersive: _prefs.immersive,
              ),
            );
            _switchTab(AppTab.controller);
          },
          onCreateCustom: (name) {
            final created = ControllerProfile(
              id: 'custom-${DateTime.now().millisecondsSinceEpoch}',
              name: name,
              mode: ProfileMode.custom,
            );
            _savePrefs(
              AppPreferencesState(
                profiles: [..._prefs.profiles, created],
                activeProfileId: created.id,
                lastIp: _prefs.lastIp,
                lastPin: _prefs.lastPin,
                keepScreenOn: _prefs.keepScreenOn,
                immersive: _prefs.immersive,
              ),
            );
          },
          onDeleteProfile: (id) {
            final remaining = _prefs.profiles.where((p) => p.id != id).toList();
            if (remaining.isEmpty) return;
            final nextId = _prefs.activeProfileId == id ? remaining.first.id : _prefs.activeProfileId;
            _savePrefs(
              AppPreferencesState(
                profiles: remaining,
                activeProfileId: nextId,
                lastIp: _prefs.lastIp,
                lastPin: _prefs.lastPin,
                keepScreenOn: _prefs.keepScreenOn,
                immersive: _prefs.immersive,
              ),
            );
          },
        );
      case AppTab.calibrate:
        return CalibrateScreen(
          profile: _activeProfile,
          keepScreenOn: _prefs.keepScreenOn,
          immersive: _prefs.immersive,
          onUpdateProfile: _updateActiveProfile,
          onToggleKeepScreenOn: (v) {
            _savePrefs(
              AppPreferencesState(
                profiles: _prefs.profiles,
                activeProfileId: _prefs.activeProfileId,
                lastIp: _prefs.lastIp,
                lastPin: _prefs.lastPin,
                keepScreenOn: v,
                immersive: _prefs.immersive,
              ),
            );
          },
          onToggleImmersive: (v) {
            _savePrefs(
              AppPreferencesState(
                profiles: _prefs.profiles,
                activeProfileId: _prefs.activeProfileId,
                lastIp: _prefs.lastIp,
                lastPin: _prefs.lastPin,
                keepScreenOn: _prefs.keepScreenOn,
                immersive: v,
              ),
            );
          },
        );
      case AppTab.monitor:
        return MonitorScreen(telemetry: widget.transport.telemetry);
    }
  }
}
