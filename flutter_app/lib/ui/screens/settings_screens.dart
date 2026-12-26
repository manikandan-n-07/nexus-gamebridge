import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/controller_models.dart';
import '../../theme/bw_theme.dart';

class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({
    super.key,
    required this.profiles,
    required this.activeId,
    required this.onSelectProfile,
    required this.onCreateCustom,
    required this.onDeleteProfile,
  });

  final List<ControllerProfile> profiles;
  final String activeId;
  final ValueChanged<String> onSelectProfile;
  final ValueChanged<String> onCreateCustom;
  final ValueChanged<String> onDeleteProfile;

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CONTROLLER PROFILES',
            style: TextStyle(color: BwColors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.6),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nameCtrl,
                  style: const TextStyle(color: BwColors.white),
                  decoration: const InputDecoration(labelText: 'New Custom Profile Name'),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  final t = _nameCtrl.text.trim();
                  if (t.isNotEmpty) {
                    widget.onCreateCustom(t);
                    _nameCtrl.clear();
                  }
                },
                child: const Text('CREATE'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final p in widget.profiles) ...[
            InkWell(
              onTap: () => widget.onSelectProfile(p.id),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.id == widget.activeId ? BwColors.white : BwColors.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.id == widget.activeId ? BwColors.white : BwColors.border,
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: TextStyle(
                              color: p.id == widget.activeId ? BwColors.black : BwColors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${p.mode.displayName}  •  ${p.pollingHz} Hz',
                            style: TextStyle(
                              color: p.id == widget.activeId ? BwColors.black : BwColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (p.id == widget.activeId)
                      const Text(
                        'ACTIVE',
                        style: TextStyle(color: BwColors.black, fontWeight: FontWeight.w900, fontSize: 11),
                      ),
                    if (p.mode == ProfileMode.custom && widget.profiles.length > 4) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => widget.onDeleteProfile(p.id),
                        child: const Text('DELETE'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class CalibrateScreen extends StatelessWidget {
  const CalibrateScreen({
    super.key,
    required this.profile,
    required this.keepScreenOn,
    required this.immersive,
    required this.onUpdateProfile,
    required this.onToggleKeepScreenOn,
    required this.onToggleImmersive,
  });

  final ControllerProfile profile;
  final bool keepScreenOn;
  final bool immersive;
  final ValueChanged<ControllerProfile> onUpdateProfile;
  final ValueChanged<bool> onToggleKeepScreenOn;
  final ValueChanged<bool> onToggleImmersive;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'CALIBRATION (${profile.name})',
            style: const TextStyle(color: BwColors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.6),
          ),
          const SizedBox(height: 12),
          Text('Polling Rate: ${profile.pollingHz} Hz', style: const TextStyle(color: BwColors.white, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [60, 120, 240].map((hz) {
              final sel = profile.pollingHz == hz;
              return sel
                  ? ElevatedButton(onPressed: () {}, child: Text('$hz Hz'))
                  : OutlinedButton(
                      onPressed: () => onUpdateProfile(profile.copyWith(pollingHz: hz)),
                      child: Text('$hz Hz'),
                    );
            }).toList(),
          ),
          const SizedBox(height: 14),
          const Text('Steering Control Style', style: TextStyle(color: BwColors.white, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: SteeringStyle.values.map((style) {
              final sel = profile.steeringStyle == style;
              return sel
                  ? ElevatedButton(onPressed: () {}, child: Text(style.label))
                  : OutlinedButton(
                      onPressed: () => onUpdateProfile(profile.copyWith(steeringStyle: style)),
                      child: Text(style.label),
                    );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Text('Steering Wheel Range: ${profile.steeringRangeDeg.round()}°',
              style: const TextStyle(color: BwColors.white, fontSize: 13)),
          Slider(
            value: profile.steeringRangeDeg.clamp(120.0, 900.0),
            min: 120.0,
            max: 900.0,
            onChanged: (v) => onUpdateProfile(profile.copyWith(steeringRangeDeg: v)),
          ),
          Text('Steering Sensitivity: ${profile.steeringSensitivity.toStringAsFixed(2)}x',
              style: const TextStyle(color: BwColors.white, fontSize: 13)),
          Slider(
            value: profile.steeringSensitivity.clamp(0.4, 2.2),
            min: 0.4,
            max: 2.2,
            onChanged: (v) => onUpdateProfile(profile.copyWith(steeringSensitivity: v)),
          ),
          Text('Steering Return-to-Center Speed: ${profile.steeringReturnSpeed.toStringAsFixed(1)}',
              style: const TextStyle(color: BwColors.white, fontSize: 13)),
          Slider(
            value: profile.steeringReturnSpeed.clamp(0.5, 8.0),
            min: 0.5,
            max: 8.0,
            onChanged: (v) => onUpdateProfile(profile.copyWith(steeringReturnSpeed: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show Clutch Pedal (H-Shifter)', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: profile.showClutchPedal,
            onChanged: (v) => onUpdateProfile(profile.copyWith(showClutchPedal: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Gyroscope Tilt Steering', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: profile.gyroSteeringEnabled,
            onChanged: (v) => onUpdateProfile(profile.copyWith(gyroSteeringEnabled: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Vibration / Rumble Feedback', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: profile.rumbleEnabled,
            onChanged: (v) => onUpdateProfile(profile.copyWith(rumbleEnabled: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock Landscape in Controller Mode', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: profile.forceLandscape,
            onChanged: (v) => onUpdateProfile(profile.copyWith(forceLandscape: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Keep Screen Awake', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: keepScreenOn,
            onChanged: onToggleKeepScreenOn,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Immersive Fullscreen', style: TextStyle(color: BwColors.white, fontSize: 13)),
            value: immersive,
            onChanged: onToggleImmersive,
          ),
        ],
      ),
    );
  }
}

class MonitorScreen extends StatelessWidget {
  const MonitorScreen({super.key, required this.telemetry});
  final ValueNotifier<TelemetrySnapshot> telemetry;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TelemetrySnapshot>(
      valueListenable: telemetry,
      builder: (context, tel, _) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'REAL-TIME TELEMETRY & LOGS',
                style: TextStyle(color: BwColors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.6),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: BwColors.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: BwColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'RTT: ${tel.rttMs.toStringAsFixed(2)} ms   |   Jitter: ${tel.jitterMs.toStringAsFixed(2)} ms   |   TX: ${tel.txHz.round()} Hz',
                      style: const TextStyle(color: BwColors.white, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Packets Sent: ${tel.packetsSent}   |   Pong Acked: ${tel.packetsAcked}   |   Rumble: L=${tel.lastRumbleLow} H=${tel.lastRumbleHigh}',
                      style: const TextStyle(color: BwColors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                height: 140,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: BwColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: BwColors.border),
                ),
                child: CustomPaint(painter: _LatencyWaveformPainter(tel.rttHistory)),
              ),
              const SizedBox(height: 12),
              const Text('DIAGNOSTIC LOG', style: TextStyle(color: BwColors.muted, fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: BwColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: BwColors.border),
                ),
                child: Text(
                  tel.logs.isEmpty ? 'No events yet.' : tel.logs.reversed.join('\n'),
                  style: const TextStyle(color: BwColors.white, fontSize: 11, fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LatencyWaveformPainter extends CustomPainter {
  _LatencyWaveformPainter(this.samples);
  final List<double> samples;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        Paint()..color = BwColors.border..strokeWidth = 1.5,
      );
      return;
    }
    final maxMs = math.max(10.0, samples.reduce(math.max));
    final stepX = size.width / (samples.length - 1);
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = i * stepX;
      final y = size.height - ((samples[i] / maxMs).clamp(0.0, 1.0) * (size.height - 8));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = BwColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _LatencyWaveformPainter old) => true;
}
