import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/controller_models.dart';
import '../../protocol/nxgb_protocol.dart';
import '../../services/input_engine.dart';
import '../../theme/bw_theme.dart';
import '../widgets/touch_controls.dart';

class ControllerScreen extends StatefulWidget {
  const ControllerScreen({
    super.key,
    required this.profile,
    required this.inputEngine,
    required this.telemetry,
    required this.onOpenMenu,
    required this.onUpdateProfile,
  });

  final ControllerProfile profile;
  final ControllerInputEngine inputEngine;
  final ValueNotifier<TelemetrySnapshot> telemetry;
  final VoidCallback onOpenMenu;
  final ValueChanged<ControllerProfile> onUpdateProfile;

  @override
  State<ControllerScreen> createState() => _ControllerScreenState();
}

class _ControllerScreenState extends State<ControllerScreen> {
  bool _showHShifter = false;
  bool _showViewPad = false;

  void _cycleSteeringStyle() {
    const order = SteeringStyle.values;
    final nextIdx = (order.indexOf(widget.profile.steeringStyle) + 1) % order.length;
    widget.onUpdateProfile(widget.profile.copyWith(steeringStyle: order[nextIdx]));
  }

  @override
  Widget build(BuildContext context) {
    final hasSteeringControl = widget.profile.mode == ProfileMode.truckSimulator ||
        widget.profile.mode == ProfileMode.racing;

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final barH = (h * 0.11).clamp(32.0, 42.0);
          final isLandscape = w >= h;

          return Column(
            children: [
              // Monochrome slim cockpit header bar (never overflows)
              SizedBox(
                height: barH,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: (w * 0.015).clamp(8.0, 14.0)),
                  decoration: const BoxDecoration(
                    color: BwColors.surface,
                    border: Border(bottom: BorderSide(color: BwColors.border, width: 1.0)),
                  ),
                  child: ValueListenableBuilder<TelemetrySnapshot>(
                    valueListenable: widget.telemetry,
                    builder: (context, tel, _) {
                      final connected = tel.connectionMode != ConnectionMode.disconnected;
                      return Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: connected ? BwColors.white : BwColors.bg,
                              border: Border.all(color: BwColors.white, width: 1.4),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${widget.profile.name} | ${tel.connectionMode.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: BwColors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: w * 0.68),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (hasSteeringControl) ...[
                                    GestureDetector(
                                      onTap: _cycleSteeringStyle,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: BwColors.card,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: BwColors.border, width: 1.1),
                                        ),
                                        child: Text(
                                          'STEER:${widget.profile.steeringStyle.label}',
                                          style: const TextStyle(
                                            color: BwColors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Text(
                                    connected
                                        ? '${tel.txHz.round()}Hz ${tel.rttMs.toStringAsFixed(0)}ms'
                                        : 'OFFLINE',
                                    style: const TextStyle(
                                      color: BwColors.muted,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    onTap: widget.onOpenMenu,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: BwColors.bg,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: BwColors.white, width: 1.2),
                                      ),
                                      child: const Text(
                                        'MENU',
                                        style: TextStyle(
                                          color: BwColors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all((math.min(w, h) * 0.020).clamp(5.0, 12.0)),
                  child: _buildSurfaceBody(isLandscape),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSurfaceBody(bool isLandscape) {
    switch (widget.profile.mode) {
      case ProfileMode.truckSimulator:
        return _TruckSimulatorBody(
          profile: widget.profile,
          inputEngine: widget.inputEngine,
          isLandscape: isLandscape,
          showHShifter: _showHShifter,
          onToggleHShifter: () => setState(() {
            _showHShifter = !_showHShifter;
            if (_showHShifter) _showViewPad = false;
          }),
          showViewPad: _showViewPad,
          onToggleViewPad: () => setState(() {
            _showViewPad = !_showViewPad;
            if (_showViewPad) _showHShifter = false;
          }),
        );
      case ProfileMode.racing:
        return _RacingBody(
          profile: widget.profile,
          inputEngine: widget.inputEngine,
          isLandscape: isLandscape,
        );
      case ProfileMode.ps5Gamepad:
      case ProfileMode.custom:
        return _GamepadBody(
          inputEngine: widget.inputEngine,
          isLandscape: isLandscape,
        );
    }
  }
}

Widget _buildSteeringControl({
  required ControllerProfile profile,
  required LiveControllerVisualState visual,
  required ControllerInputEngine inputEngine,
  bool includeHornHub = false,
}) {
  final hornCb = includeHornHub
      ? (bool d) => inputEngine.setButtonBit(ProtocolConstants.btnSimHorn, d)
      : null;

  switch (profile.steeringStyle) {
    case SteeringStyle.wheel:
      return BwSteeringWheel(
        wheelDegrees: visual.wheelDegrees,
        rangeDegrees: profile.steeringRangeDeg,
        onWheelTouch: inputEngine.setSteeringWheelTouch,
        onHornPress: hornCb,
      );
    case SteeringStyle.arrows:
      return BwSteerArrows(
        wheelDegrees: visual.wheelDegrees,
        rangeDegrees: profile.steeringRangeDeg,
        onDirectionChanged: inputEngine.setArrowSteer,
        onHornPress: hornCb,
      );
    case SteeringStyle.slider:
      return BwSteerSlider(
        wheelDegrees: visual.wheelDegrees,
        rangeDegrees: profile.steeringRangeDeg,
        onSliderTouch: inputEngine.setSteeringSliderNorm,
        onHornPress: hornCb,
      );
  }
}

class _TruckSimulatorBody extends StatelessWidget {
  const _TruckSimulatorBody({
    required this.profile,
    required this.inputEngine,
    required this.isLandscape,
    required this.showHShifter,
    required this.onToggleHShifter,
    required this.showViewPad,
    required this.onToggleViewPad,
  });

  final ControllerProfile profile;
  final ControllerInputEngine inputEngine;
  final bool isLandscape;
  final bool showHShifter;
  final VoidCallback onToggleHShifter;
  final bool showViewPad;
  final VoidCallback onToggleViewPad;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiveControllerVisualState>(
      valueListenable: inputEngine.visualState,
      builder: (context, visual, _) {
        const gap = 5.0;

        Widget viewStrip() {
          return SizedBox(
            height: isLandscape ? 28 : 26,
            child: Row(
              children: [
                for (var v = 1; v <= 9; v++) ...[
                  if (v > 1) const SizedBox(width: 3),
                  Expanded(
                    child: BwTactileButton(
                      label: '$v',
                      circular: true,
                      isLatched: visual.activeView == v,
                      onPressChanged: (d) => inputEngine.setViewKeyPressed(v, d),
                    ),
                  ),
                ],
              ],
            ),
          );
        }

        Widget clusterWidget() => BwTruckCluster(
              throttle: visual.rt,
              brake: visual.lt,
              wheelDegrees: visual.wheelDegrees,
              gear: visual.gear,
              engineOn: visual.engineOn,
              parkingBrakeOn: visual.parkingBrakeOn,
              headlightsOn: visual.headlightsOn,
              highBeamOn: visual.highBeamOn,
              cruiseOn: visual.cruiseOn,
              leftBlinkerOn: visual.leftBlinkerOn || visual.hazardsOn,
              rightBlinkerOn: visual.rightBlinkerOn || visual.hazardsOn,
            );

        Widget btnEng() => BwTactileButton(
              label: 'ENG',
              icon: Icons.power_settings_new_rounded,
              circular: true,
              isLatched: visual.engineOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimEngineStart, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxEngineRunning);
              },
            );

        Widget btnPark() => BwTactileButton(
              label: 'PRK',
              icon: Icons.local_parking_rounded,
              circular: true,
              isLatched: visual.parkingBrakeOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimParkingBrake, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxParkingBrake);
              },
            );

        Widget btnTrlr() => BwTactileButton(
              label: 'TRLR',
              icon: Icons.rv_hookup_rounded,
              circular: true,
              onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimClutchDig, d),
            );

        Widget btnCruise() => BwTactileButton(
              label: 'CRS',
              icon: Icons.speed_rounded,
              circular: true,
              isLatched: visual.cruiseOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimCruise, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxCruiseActive);
              },
            );

        Widget btnWipers() => BwTactileButton(
              label: 'WPR',
              icon: Icons.cleaning_services_rounded,
              circular: true,
              onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimWipers, d),
            );

        Widget btnHGate() => BwTactileButton(
              label: 'H-GATE',
              icon: Icons.tune_rounded,
              circular: true,
              isLatched: showHShifter,
              onPressChanged: (d) {
                if (d) onToggleHShifter();
              },
            );

        Widget btnHorn() => BwTactileButton(
              label: 'HORN',
              icon: Icons.campaign_rounded,
              circular: true,
              onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimHorn, d),
            );

        Widget btnHazards() => BwTactileButton(
              label: 'HAZ',
              icon: Icons.warning_amber_rounded,
              circular: true,
              isLatched: visual.hazardsOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimHazards, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxHazards);
              },
            );

        Widget btnLeftBlink() => BwTactileButton(
              label: '<',
              icon: Icons.turn_left_rounded,
              circular: true,
              isLatched: visual.leftBlinkerOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimBlinkerLeft, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxBlinkerL);
              },
            );

        Widget btnRightBlink() => BwTactileButton(
              label: '>',
              icon: Icons.turn_right_rounded,
              circular: true,
              isLatched: visual.rightBlinkerOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimBlinkerRight, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxBlinkerR);
              },
            );

        Widget btnLights() => BwTactileButton(
              label: 'LGT',
              icon: Icons.light_mode_rounded,
              circular: true,
              isLatched: visual.headlightsOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimHeadlights, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxHeadlights);
              },
            );

        Widget btnHighBeam() => BwTactileButton(
              label: 'HI',
              icon: Icons.highlight_rounded,
              circular: true,
              isLatched: visual.highBeamOn,
              onPressChanged: (d) {
                inputEngine.setButtonBit(ProtocolConstants.btnSimHighBeam, d);
                if (d) inputEngine.toggleAuxLatch(ProtocolConstants.auxHighBeam);
              },
            );

        Widget btnViews() => BwTactileButton(
              label: 'VIEWS',
              icon: Icons.videocam_rounded,
              circular: true,
              isLatched: showViewPad,
              onPressChanged: (d) {
                if (d) onToggleViewPad();
              },
            );

        Widget btnMap() => BwTactileButton(
              label: 'MAP',
              icon: Icons.map_rounded,
              circular: true,
              onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimMap, d),
            );

        Widget btnOk() => BwTactileButton(
              label: 'OK / A',
              icon: Icons.check_circle_outline_rounded,
              circular: true,
              onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnCrossA, d),
            );

        Widget steeringZone() => _buildSteeringControl(
              profile: profile,
              visual: visual,
              inputEngine: inputEngine,
              includeHornHub: true,
            );

        Widget rightPedalCluster() {
          return Column(
            children: [
              // Quick thumb shifters positioned directly above Brake & Gas
              Expanded(
                flex: 24,
                child: Row(
                  children: [
                    Expanded(
                      flex: 48,
                      child: BwTactileButton(
                        label: 'GEAR -',
                        icon: Icons.arrow_downward_rounded,
                        subLabel: 'CTRL',
                        onPressChanged: (d) {
                          inputEngine.setButtonBit(ProtocolConstants.btnSimGearDown, d);
                          if (d) inputEngine.shiftGear(-1);
                        },
                      ),
                    ),
                    const SizedBox(width: gap),
                    Expanded(
                      flex: 52,
                      child: BwTactileButton(
                        label: 'GEAR +',
                        icon: Icons.arrow_upward_rounded,
                        subLabel: 'SHIFT',
                        onPressChanged: (d) {
                          inputEngine.setButtonBit(ProtocolConstants.btnSimGearUp, d);
                          if (d) inputEngine.shiftGear(1);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: gap),
              Expanded(
                flex: 76,
                child: Row(
                  children: [
                    if (profile.showClutchPedal) ...[
                      Expanded(
                        flex: 28,
                        child: Column(
                          children: [
                            const Spacer(flex: 22),
                            Expanded(
                              flex: 78,
                              child: BwAnalogPedal(
                                label: 'CLUTCH',
                                isTreaded: true,
                                pattern: PedalPattern.ribs,
                                onValueChanged: inputEngine.setClutch,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: gap),
                    ],
                    Expanded(
                      flex: 34,
                      child: Column(
                        children: [
                          const Spacer(flex: 16),
                          Expanded(
                            flex: 84,
                            child: BwAnalogPedal(
                              label: 'BRAKE',
                              isTreaded: true,
                              pattern: PedalPattern.diagonal,
                              onValueChanged: inputEngine.setLeftTrigger,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: gap),
                    Expanded(
                      flex: 38,
                      child: BwAnalogPedal(
                        label: 'GAS',
                        isTreaded: true,
                        pattern: PedalPattern.chevrons,
                        onValueChanged: inputEngine.setRightTrigger,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        Widget landscapeHud() {
          return Row(
            children: [
              // Left Perimeter Rail (2x4 Circular) + Bottom-Left Steering Wheel
              Expanded(
                flex: 31,
                child: Column(
                  children: [
                    Expanded(
                      flex: 34,
                      child: Column(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(child: btnEng()),
                                const SizedBox(width: 4),
                                Expanded(child: btnPark()),
                                const SizedBox(width: 4),
                                Expanded(child: btnTrlr()),
                                const SizedBox(width: 4),
                                Expanded(child: btnCruise()),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(child: btnWipers()),
                                const SizedBox(width: 4),
                                Expanded(child: btnHGate()),
                                const SizedBox(width: 4),
                                Expanded(child: btnHorn()),
                                const SizedBox(width: 4),
                                Expanded(child: btnHazards()),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: gap),
                    Expanded(flex: 66, child: steeringZone()),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              // Center Top View Bar + Action Icons + Twin Dial Gauge Cluster + Signals
              Expanded(
                flex: 39,
                child: Column(
                  children: [
                    viewStrip(),
                    const SizedBox(height: gap),
                    Expanded(
                      flex: 24,
                      child: Row(
                        children: [
                          Expanded(child: btnViews()),
                          const SizedBox(width: gap),
                          Expanded(child: btnMap()),
                          const SizedBox(width: gap),
                          Expanded(child: btnOk()),
                        ],
                      ),
                    ),
                    const SizedBox(height: gap),
                    Expanded(flex: 49, child: clusterWidget()),
                    const SizedBox(height: gap),
                    Expanded(
                      flex: 27,
                      child: Row(
                        children: [
                          Expanded(child: btnLeftBlink()),
                          const SizedBox(width: 4),
                          Expanded(child: btnRightBlink()),
                          const SizedBox(width: 4),
                          Expanded(child: btnLights()),
                          const SizedBox(width: 4),
                          Expanded(child: btnHighBeam()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              // Right Gear +/- right above Staggered Truck Pedals
              Expanded(
                flex: 30,
                child: rightPedalCluster(),
              ),
            ],
          );
        }

        Widget portraitHud() {
          return Column(
            children: [
              viewStrip(),
              const SizedBox(height: gap),
              SizedBox(height: 70, child: clusterWidget()),
              const SizedBox(height: gap),
              Expanded(
                flex: 42,
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(child: btnEng()),
                          const SizedBox(width: 4),
                          Expanded(child: btnPark()),
                          const SizedBox(width: 4),
                          Expanded(child: btnHazards()),
                          const SizedBox(width: 4),
                          Expanded(child: btnLights()),
                          const SizedBox(width: 4),
                          Expanded(child: btnHighBeam()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(child: btnLeftBlink()),
                          const SizedBox(width: 4),
                          Expanded(child: btnRightBlink()),
                          const SizedBox(width: 4),
                          Expanded(child: btnCruise()),
                          const SizedBox(width: 4),
                          Expanded(child: btnWipers()),
                          const SizedBox(width: 4),
                          Expanded(child: btnTrlr()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(child: btnHorn()),
                          const SizedBox(width: 4),
                          Expanded(child: btnViews()),
                          const SizedBox(width: 4),
                          Expanded(child: btnMap()),
                          const SizedBox(width: 4),
                          Expanded(child: btnHGate()),
                          const SizedBox(width: 4),
                          Expanded(child: btnOk()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                flex: 58,
                child: Row(
                  children: [
                    Expanded(flex: 46, child: steeringZone()),
                    const SizedBox(width: gap),
                    Expanded(flex: 54, child: rightPedalCluster()),
                  ],
                ),
              ),
            ],
          );
        }

        return Stack(
          children: [
            if (isLandscape) landscapeHud() else portraitHud(),
            if (showHShifter)
              Center(
                child: BwHShifterOverlay(
                  currentGear: visual.gear,
                  onSelectGear: (g) {
                    inputEngine.setGearExact(g);
                    onToggleHShifter();
                  },
                  onClose: onToggleHShifter,
                ),
              ),
            if (showViewPad)
              Center(
                child: BwCameraViewPad(
                  activeView: visual.activeView,
                  onViewKeyChanged: inputEngine.setViewKeyPressed,
                  onClose: onToggleViewPad,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _RacingBody extends StatelessWidget {
  const _RacingBody({
    required this.profile,
    required this.inputEngine,
    required this.isLandscape,
  });

  final ControllerProfile profile;
  final ControllerInputEngine inputEngine;
  final bool isLandscape;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiveControllerVisualState>(
      valueListenable: inputEngine.visualState,
      builder: (context, visual, _) {
        final gearStr = visual.gear < 0 ? 'R' : (visual.gear == 0 ? 'N' : 'GEAR ${visual.gear}');
        final wheel = _buildSteeringControl(
          profile: profile,
          visual: visual,
          inputEngine: inputEngine,
        );
        final center = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(gearStr, style: const TextStyle(color: BwColors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: BwTactileButton(
                      label: 'GEAR -',
                      icon: Icons.arrow_downward_rounded,
                      subLabel: 'CTRL',
                      onPressChanged: (d) {
                        inputEngine.setButtonBit(ProtocolConstants.btnSimGearDown, d);
                        if (d) inputEngine.shiftGear(-1);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: BwTactileButton(
                      label: 'GEAR +',
                      icon: Icons.arrow_upward_rounded,
                      subLabel: 'SHIFT',
                      onPressChanged: (d) {
                        inputEngine.setButtonBit(ProtocolConstants.btnSimGearUp, d);
                        if (d) inputEngine.shiftGear(1);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: BwTactileButton(
                      label: 'HANDBRAKE',
                      icon: Icons.pan_tool_rounded,
                      onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimHandbrake, d),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: BwTactileButton(
                      label: 'CAM',
                      icon: Icons.videocam_rounded,
                      onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSimCamera, d),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final pedals = Row(
          children: [
            Expanded(child: BwAnalogPedal(label: 'BRAKE', isTreaded: true, onValueChanged: inputEngine.setLeftTrigger)),
            const SizedBox(width: 8),
            Expanded(child: BwAnalogPedal(label: 'GAS', isTreaded: true, onValueChanged: inputEngine.setRightTrigger)),
          ],
        );

        if (isLandscape) {
          return Row(
            children: [
              Expanded(flex: 35, child: wheel),
              const SizedBox(width: 10),
              Expanded(flex: 35, child: center),
              const SizedBox(width: 10),
              Expanded(flex: 30, child: pedals),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 35, child: center),
            const SizedBox(height: 10),
            Expanded(
              flex: 65,
              child: Row(
                children: [
                  Expanded(child: wheel),
                  const SizedBox(width: 10),
                  Expanded(child: pedals),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GamepadBody extends StatelessWidget {
  const _GamepadBody({required this.inputEngine, required this.isLandscape});

  final ControllerInputEngine inputEngine;
  final bool isLandscape;

  Widget _faceButtons() {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: BwTactileButton(
                label: 'Y',
                circular: true,
                onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnTriangleY, d),
              ),
            ),
          ),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: BwTactileButton(
                    label: 'X',
                    circular: true,
                    onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnSquareX, d),
                  ),
                ),
              ),
              const Spacer(),
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: BwTactileButton(
                    label: 'B',
                    circular: true,
                    onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnCircleB, d),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: BwTactileButton(
                label: 'A',
                circular: true,
                onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnCrossA, d),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dpad() {
    return BwDpad(
      onMaskChanged: (u, d, l, r) {
        inputEngine.setButtonBit(ProtocolConstants.btnDpadUp, u);
        inputEngine.setButtonBit(ProtocolConstants.btnDpadDown, d);
        inputEngine.setButtonBit(ProtocolConstants.btnDpadLeft, l);
        inputEngine.setButtonBit(ProtocolConstants.btnDpadRight, r);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLandscape) {
      return Row(
        children: [
          // Left Column: L1/L2 + D-Pad + L-Stick
          Expanded(
            flex: 36,
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Expanded(child: BwTactileButton(label: 'L1 / LB', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnL1Lb, d))),
                      const SizedBox(width: 6),
                      Expanded(child: BwAnalogPedal(label: 'L2', onValueChanged: inputEngine.setLeftTrigger)),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: _dpad()),
                      const SizedBox(width: 6),
                      Expanded(child: BwAnalogStick(label: 'L', onMove: inputEngine.setLeftStick)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Center Column: Back / Guide / Start + L3/R3
          Expanded(
            flex: 24,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                SizedBox(
                  height: 36,
                  child: Row(
                    children: [
                      Expanded(child: BwTactileButton(label: 'BACK', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnCreateBack, d))),
                      const SizedBox(width: 4),
                      Expanded(child: BwTactileButton(label: 'START', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnOptionsStart, d))),
                    ],
                  ),
                ),
                SizedBox(
                  height: 36,
                  width: 84,
                  child: BwTactileButton(label: 'HOME', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnPsGuide, d)),
                ),
                SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      Expanded(child: BwTactileButton(label: 'L3', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnL3Ls, d))),
                      const SizedBox(width: 4),
                      Expanded(child: BwTactileButton(label: 'R3', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnR3Rs, d))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Right Column: R2/R1 + R-Stick + Face Diamond
          Expanded(
            flex: 36,
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Expanded(child: BwAnalogPedal(label: 'R2', onValueChanged: inputEngine.setRightTrigger)),
                      const SizedBox(width: 6),
                      Expanded(child: BwTactileButton(label: 'R1 / RB', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnR1Rb, d))),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: BwAnalogStick(label: 'R', onMove: inputEngine.setRightStick)),
                      const SizedBox(width: 6),
                      Expanded(child: _faceButtons()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // Portrait layout
    return Column(
      children: [
        SizedBox(
          height: 54,
          child: Row(
            children: [
              Expanded(child: BwTactileButton(label: 'L1', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnL1Lb, d))),
              const SizedBox(width: 6),
              Expanded(child: BwAnalogPedal(label: 'L2', onValueChanged: inputEngine.setLeftTrigger)),
              const SizedBox(width: 6),
              Expanded(child: BwAnalogPedal(label: 'R2', onValueChanged: inputEngine.setRightTrigger)),
              const SizedBox(width: 6),
              Expanded(child: BwTactileButton(label: 'R1', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnR1Rb, d))),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            children: [
              Expanded(child: _dpad()),
              const SizedBox(width: 12),
              Expanded(child: _faceButtons()),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            children: [
              Expanded(child: BwAnalogStick(label: 'L', onMove: inputEngine.setLeftStick)),
              const SizedBox(width: 12),
              Expanded(child: BwAnalogStick(label: 'R', onMove: inputEngine.setRightStick)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(child: BwTactileButton(label: 'BACK', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnCreateBack, d))),
              const SizedBox(width: 8),
              Expanded(child: BwTactileButton(label: 'HOME', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnPsGuide, d))),
              const SizedBox(width: 8),
              Expanded(child: BwTactileButton(label: 'START', onPressChanged: (d) => inputEngine.setButtonBit(ProtocolConstants.btnOptionsStart, d))),
            ],
          ),
        ),
      ],
    );
  }
}
