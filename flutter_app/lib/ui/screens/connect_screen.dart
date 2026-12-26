import 'package:flutter/material.dart';
import '../../models/controller_models.dart';
import '../../theme/bw_theme.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.telemetry,
    required this.discoveredHosts,
    required this.isScanning,
    required this.initialIp,
    required this.initialPin,
    required this.onScanHosts,
    required this.onConnectWifi,
    required this.onConnectUsb,
    required this.onDisconnect,
  });

  final ValueNotifier<TelemetrySnapshot> telemetry;
  final ValueNotifier<List<DiscoveredHost>> discoveredHosts;
  final ValueNotifier<bool> isScanning;
  final String initialIp;
  final String initialPin;
  final VoidCallback onScanHosts;
  final void Function(String ip, String pin) onConnectWifi;
  final void Function(String pin) onConnectUsb;
  final VoidCallback onDisconnect;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final TextEditingController _ipCtrl;
  late final TextEditingController _pinCtrl;

  @override
  void initState() {
    super.initState();
    _ipCtrl = TextEditingController(text: widget.initialIp);
    _pinCtrl = TextEditingController(text: widget.initialPin);
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Widget _bwCard({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BwColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BwColors.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: BwColors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 540;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              // Status card
              ValueListenableBuilder<TelemetrySnapshot>(
                valueListenable: widget.telemetry,
                builder: (context, tel, _) {
                  final connected = tel.connectionMode != ConnectionMode.disconnected;
                  return _bwCard(
                    title: 'CONNECTION STATUS',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: connected ? BwColors.white : BwColors.bg,
                                border: Border.all(color: BwColors.white, width: 1.5),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tel.statusText,
                                style: const TextStyle(
                                  color: BwColors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Mode: ${tel.connectionMode.label}   |   RTT: ${tel.rttMs.toStringAsFixed(1)} ms   |   Quality: ${tel.qualityScore}%',
                          style: const TextStyle(color: BwColors.muted, fontSize: 12),
                        ),
                        if (connected) ...[
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: widget.onDisconnect,
                            child: const Text('DISCONNECT SAFELY'),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),

              // Wi-Fi / Mobile Hotspot card
              _bwCard(
                title: '1. WI-FI / MOBILE HOTSPOT (UDP :48720)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (wide)
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _ipCtrl,
                              keyboardType: TextInputType.url,
                              style: const TextStyle(color: BwColors.white),
                              decoration: const InputDecoration(
                                labelText: 'PC IPv4 Address',
                                hintText: 'e.g. 10.106.28.235',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _pinCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: BwColors.white),
                              decoration: const InputDecoration(
                                labelText: 'Pair PIN (Optional)',
                                hintText: 'Leave blank',
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Column(
                        children: [
                          TextField(
                            controller: _ipCtrl,
                            keyboardType: TextInputType.url,
                            style: const TextStyle(color: BwColors.white),
                            decoration: const InputDecoration(
                              labelText: 'PC IPv4 Address',
                              hintText: 'e.g. 10.106.28.235',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _pinCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: BwColors.white),
                            decoration: const InputDecoration(
                              labelText: 'Pair PIN (Optional)',
                              hintText: 'Leave blank',
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        ElevatedButton(
                          onPressed: () => widget.onConnectWifi(_ipCtrl.text, _pinCtrl.text),
                          child: const Text('CONNECT WI-FI'),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: widget.isScanning,
                          builder: (context, scanning, _) {
                            return OutlinedButton(
                              onPressed: scanning ? null : widget.onScanHosts,
                              child: Text(scanning ? 'SCANNING...' : 'AUTO-DISCOVER PC'),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<List<DiscoveredHost>>(
                      valueListenable: widget.discoveredHosts,
                      builder: (context, hosts, _) {
                        if (hosts.isEmpty) {
                          return const Text(
                            'Tip: When using Mobile Hotspot, make sure pc-background is running on your laptop and UDP 48720-48721 is allowed in Windows Firewall.',
                            style: TextStyle(color: BwColors.muted, fontSize: 11),
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('DISCOVERED PC HOSTS (TAP TO CONNECT):',
                                style: TextStyle(color: BwColors.muted, fontSize: 11, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            for (final host in hosts) ...[
                              InkWell(
                                onTap: () {
                                  _ipCtrl.text = host.ip;
                                  widget.onConnectWifi(host.ip, _pinCtrl.text);
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: BwColors.bg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: BwColors.white, width: 1.2),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${host.name} (${host.source})',
                                              style: const TextStyle(color: BwColors.white, fontWeight: FontWeight.w700, fontSize: 13),
                                            ),
                                            Text(
                                              '${host.ip}:${host.port}',
                                              style: const TextStyle(color: BwColors.muted, fontSize: 11),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Text(
                                        'CONNECT >',
                                        style: TextStyle(color: BwColors.white, fontWeight: FontWeight.w800, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // USB Wired card
              _bwCard(
                title: '2. USB WIRED CONNECTION (ADB OR USB TETHERING)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Option A: Turn on USB Debugging and plug USB cable (PC host auto-sets adb reverse 48722), then tap Connect USB Wired.\n'
                      'Option B: Turn on USB Tethering and tap Auto-Discover PC above.',
                      style: TextStyle(color: BwColors.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton(
                      onPressed: () => widget.onConnectUsb(_pinCtrl.text),
                      child: const Text('CONNECT USB WIRED (ADB)'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
