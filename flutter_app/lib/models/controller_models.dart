import 'dart:convert';

enum ProfileMode {
  ps5Gamepad(0, 'Universal Gamepad'),
  truckSimulator(1, 'Truck Simulator (ATS / ETS2)'),
  racing(2, 'Racing Wheel'),
  custom(3, 'Custom Gamepad');

  const ProfileMode(this.code, this.displayName);
  final int code;
  final String displayName;

  static ProfileMode fromCode(int code) =>
      ProfileMode.values.firstWhere((e) => e.code == code, orElse: () => ProfileMode.truckSimulator);
}

enum SteeringStyle {
  wheel(0, 'WHEEL'),
  arrows(1, 'ARROWS'),
  slider(2, 'SLIDER');

  const SteeringStyle(this.code, this.label);
  final int code;
  final String label;

  static SteeringStyle fromCode(int code) =>
      SteeringStyle.values.firstWhere((e) => e.code == code, orElse: () => SteeringStyle.wheel);
}

enum ConnectionMode {
  disconnected('OFFLINE'),
  wifiUdp('WI-FI / HOTSPOT'),
  usbAdb('USB WIRED (ADB)'),
  usbTether('USB TETHERING');

  const ConnectionMode(this.label);
  final String label;
}

enum AppTab {
  controller('Controller'),
  connect('Connect'),
  profiles('Profiles'),
  calibrate('Calibrate'),
  monitor('Monitor');

  const AppTab(this.label);
  final String label;
}

class ControllerProfile {
  const ControllerProfile({
    required this.id,
    required this.name,
    required this.mode,
    this.pollingHz = 120,
    this.leftStickDeadzone = 0.06,
    this.steeringRangeDeg = 180.0,
    this.steeringSensitivity = 1.25,
    this.steeringCurveGamma = 1.0,
    this.steeringReturnSpeed = 5.0,
    this.steeringStyle = SteeringStyle.wheel,
    this.showClutchPedal = false,
    this.gyroSteeringEnabled = false,
    this.rumbleEnabled = true,
    this.forceLandscape = true,
  });

  final String id;
  final String name;
  final ProfileMode mode;
  final int pollingHz;
  final double leftStickDeadzone;
  final double steeringRangeDeg;
  final double steeringSensitivity;
  final double steeringCurveGamma;
  final double steeringReturnSpeed;
  final SteeringStyle steeringStyle;
  final bool showClutchPedal;
  final bool gyroSteeringEnabled;
  final bool rumbleEnabled;
  final bool forceLandscape;

  ControllerProfile copyWith({
    String? id,
    String? name,
    ProfileMode? mode,
    int? pollingHz,
    double? leftStickDeadzone,
    double? steeringRangeDeg,
    double? steeringSensitivity,
    double? steeringCurveGamma,
    double? steeringReturnSpeed,
    SteeringStyle? steeringStyle,
    bool? showClutchPedal,
    bool? gyroSteeringEnabled,
    bool? rumbleEnabled,
    bool? forceLandscape,
  }) {
    return ControllerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      mode: mode ?? this.mode,
      pollingHz: pollingHz ?? this.pollingHz,
      leftStickDeadzone: leftStickDeadzone ?? this.leftStickDeadzone,
      steeringRangeDeg: steeringRangeDeg ?? this.steeringRangeDeg,
      steeringSensitivity: steeringSensitivity ?? this.steeringSensitivity,
      steeringCurveGamma: steeringCurveGamma ?? this.steeringCurveGamma,
      steeringReturnSpeed: steeringReturnSpeed ?? this.steeringReturnSpeed,
      steeringStyle: steeringStyle ?? this.steeringStyle,
      showClutchPedal: showClutchPedal ?? this.showClutchPedal,
      gyroSteeringEnabled: gyroSteeringEnabled ?? this.gyroSteeringEnabled,
      rumbleEnabled: rumbleEnabled ?? this.rumbleEnabled,
      forceLandscape: forceLandscape ?? this.forceLandscape,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mode': mode.code,
        'pollingHz': pollingHz,
        'leftStickDeadzone': leftStickDeadzone,
        'steeringRangeDeg': steeringRangeDeg,
        'steeringSensitivity': steeringSensitivity,
        'steeringCurveGamma': steeringCurveGamma,
        'steeringReturnSpeed': steeringReturnSpeed,
        'steeringStyle': steeringStyle.code,
        'showClutchPedal': showClutchPedal,
        'gyroSteeringEnabled': gyroSteeringEnabled,
        'rumbleEnabled': rumbleEnabled,
        'forceLandscape': forceLandscape,
      };

  static ControllerProfile fromJson(Map<String, dynamic> m) => ControllerProfile(
        id: (m['id'] as String?) ?? 'truck-ats',
        name: (m['name'] as String?) ?? 'ATS / ETS2 Truck Cockpit',
        mode: ProfileMode.fromCode((m['mode'] as num?)?.toInt() ?? 1),
        pollingHz: (m['pollingHz'] as num?)?.toInt() ?? 120,
        leftStickDeadzone: (m['leftStickDeadzone'] as num?)?.toDouble() ?? 0.06,
        steeringRangeDeg: (m['steeringRangeDeg'] as num?)?.toDouble() ?? 180.0,
        steeringSensitivity: (m['steeringSensitivity'] as num?)?.toDouble() ?? 1.25,
        steeringCurveGamma: (m['steeringCurveGamma'] as num?)?.toDouble() ?? 1.0,
        steeringReturnSpeed: (m['steeringReturnSpeed'] as num?)?.toDouble() ?? 5.0,
        steeringStyle: SteeringStyle.fromCode((m['steeringStyle'] as num?)?.toInt() ?? 0),
        showClutchPedal: (m['showClutchPedal'] as bool?) ?? false,
        gyroSteeringEnabled: (m['gyroSteeringEnabled'] as bool?) ?? false,
        rumbleEnabled: (m['rumbleEnabled'] as bool?) ?? true,
        forceLandscape: (m['forceLandscape'] as bool?) ?? true,
      );

  static List<ControllerProfile> defaultPresets() => const [
        ControllerProfile(
          id: 'truck-ats',
          name: 'ATS / ETS2 Truck Cockpit',
          mode: ProfileMode.truckSimulator,
          steeringRangeDeg: 180.0,
          steeringSensitivity: 1.25,
          steeringCurveGamma: 1.0,
          steeringReturnSpeed: 5.0,
          steeringStyle: SteeringStyle.wheel,
          showClutchPedal: false,
        ),
        ControllerProfile(
          id: 'ps5-universal',
          name: 'Universal Gamepad',
          mode: ProfileMode.ps5Gamepad,
        ),
        ControllerProfile(
          id: 'racing-pro',
          name: 'Racing Wheel',
          mode: ProfileMode.racing,
          steeringRangeDeg: 180.0,
          steeringSensitivity: 1.2,
          steeringCurveGamma: 1.0,
          steeringReturnSpeed: 5.5,
        ),
        ControllerProfile(
          id: 'custom-1',
          name: 'Custom Gamepad #1',
          mode: ProfileMode.custom,
        ),
      ];
}

class DiscoveredHost {
  const DiscoveredHost({
    required this.name,
    required this.ip,
    required this.port,
    required this.requiresPin,
    required this.source,
  });

  final String name;
  final String ip;
  final int port;
  final bool requiresPin;
  final String source;
}

class TelemetrySnapshot {
  const TelemetrySnapshot({
    this.connectionMode = ConnectionMode.disconnected,
    this.statusText = 'Ready — Tap Connect via Wi-Fi / Hotspot or USB',
    this.peerAddress = '',
    this.isEncrypted = false,
    this.rttMs = 0.0,
    this.jitterMs = 0.0,
    this.txHz = 0.0,
    this.qualityScore = 0,
    this.packetsSent = 0,
    this.packetsAcked = 0,
    this.lastRumbleLow = 0,
    this.lastRumbleHigh = 0,
    this.rttHistory = const [],
    this.logs = const [],
  });

  final ConnectionMode connectionMode;
  final String statusText;
  final String peerAddress;
  final bool isEncrypted;
  final double rttMs;
  final double jitterMs;
  final double txHz;
  final int qualityScore;
  final int packetsSent;
  final int packetsAcked;
  final int lastRumbleLow;
  final int lastRumbleHigh;
  final List<double> rttHistory;
  final List<String> logs;

  TelemetrySnapshot copyWith({
    ConnectionMode? connectionMode,
    String? statusText,
    String? peerAddress,
    bool? isEncrypted,
    double? rttMs,
    double? jitterMs,
    double? txHz,
    int? qualityScore,
    int? packetsSent,
    int? packetsAcked,
    int? lastRumbleLow,
    int? lastRumbleHigh,
    List<double>? rttHistory,
    List<String>? logs,
  }) {
    return TelemetrySnapshot(
      connectionMode: connectionMode ?? this.connectionMode,
      statusText: statusText ?? this.statusText,
      peerAddress: peerAddress ?? this.peerAddress,
      isEncrypted: isEncrypted ?? this.isEncrypted,
      rttMs: rttMs ?? this.rttMs,
      jitterMs: jitterMs ?? this.jitterMs,
      txHz: txHz ?? this.txHz,
      qualityScore: qualityScore ?? this.qualityScore,
      packetsSent: packetsSent ?? this.packetsSent,
      packetsAcked: packetsAcked ?? this.packetsAcked,
      lastRumbleLow: lastRumbleLow ?? this.lastRumbleLow,
      lastRumbleHigh: lastRumbleHigh ?? this.lastRumbleHigh,
      rttHistory: rttHistory ?? this.rttHistory,
      logs: logs ?? this.logs,
    );
  }
}

class LiveControllerVisualState {
  const LiveControllerVisualState({
    this.lx = 0.0,
    this.ly = 0.0,
    this.rx = 0.0,
    this.ry = 0.0,
    this.lt = 0.0,
    this.rt = 0.0,
    this.clutch = 0.0,
    this.wheelDegrees = 0.0,
    this.gear = 0,
    this.engineOn = false,
    this.parkingBrakeOn = true,
    this.headlightsOn = false,
    this.highBeamOn = false,
    this.hazardsOn = false,
    this.leftBlinkerOn = false,
    this.rightBlinkerOn = false,
    this.cruiseOn = false,
    this.activeView = 1,
    this.buttonsMask = 0,
  });

  final double lx;
  final double ly;
  final double rx;
  final double ry;
  final double lt;
  final double rt;
  final double clutch;
  final double wheelDegrees;
  final int gear;
  final bool engineOn;
  final bool parkingBrakeOn;
  final bool headlightsOn;
  final bool highBeamOn;
  final bool hazardsOn;
  final bool leftBlinkerOn;
  final bool rightBlinkerOn;
  final bool cruiseOn;
  final int activeView;
  final int buttonsMask;
}

class AppPreferencesState {
  const AppPreferencesState({
    required this.profiles,
    required this.activeProfileId,
    required this.lastIp,
    required this.lastPin,
    this.keepScreenOn = true,
    this.immersive = true,
  });

  final List<ControllerProfile> profiles;
  final String activeProfileId;
  final String lastIp;
  final String lastPin;
  final bool keepScreenOn;
  final bool immersive;

  String toJsonString() => jsonEncode({
        'version': 2,
        'profiles': profiles.map((p) => p.toJson()).toList(),
        'activeProfileId': activeProfileId,
        'lastIp': lastIp,
        'lastPin': lastPin,
        'keepScreenOn': keepScreenOn,
        'immersive': immersive,
      });

  static AppPreferencesState defaults() => AppPreferencesState(
        profiles: ControllerProfile.defaultPresets(),
        activeProfileId: 'truck-ats',
        lastIp: '',
        lastPin: '',
      );

  static AppPreferencesState fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults();
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final ver = (decoded['version'] as num?)?.toInt() ?? 1;
      final rawProfiles = (decoded['profiles'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(ControllerProfile.fromJson)
          .toList();
      var list = rawProfiles.isEmpty ? ControllerProfile.defaultPresets() : rawProfiles;
      if (ver < 2) {
        // Upgrade older truck preset tuning to instant 1:1 steering defaults
        list = list.map((p) {
          if (p.id == 'truck-ats') {
            return ControllerProfile.defaultPresets().first;
          }
          return p;
        }).toList();
      }
      final active = (decoded['activeProfileId'] as String?) ?? list.first.id;
      return AppPreferencesState(
        profiles: list,
        activeProfileId: list.any((p) => p.id == active) ? active : list.first.id,
        lastIp: (decoded['lastIp'] as String?) ?? '',
        lastPin: (decoded['lastPin'] as String?) ?? '',
        keepScreenOn: (decoded['keepScreenOn'] as bool?) ?? true,
        immersive: (decoded['immersive'] as bool?) ?? true,
      );
    } catch (_) {
      return defaults();
    }
  }
}
