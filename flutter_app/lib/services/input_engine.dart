import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/controller_models.dart';
import '../protocol/nxgb_protocol.dart';
import 'device_bridge.dart';

class ControllerInputEngine {
  ControllerInputEngine() : visualState = ValueNotifier(const LiveControllerVisualState());

  final ValueNotifier<LiveControllerVisualState> visualState;
  void Function({bool force})? onUrgentInput;

  ControllerProfile _profile = ControllerProfile.defaultPresets().first;
  ControllerProfile get profile => _profile;

  int _buttonsMask = 0;
  int _lx = 0;
  int _ly = 0;
  int _rx = 0;
  int _ry = 0;
  int _lt = 0;
  int _rt = 0;
  int _clutch = 0;
  int _gear = 0;
  int _auxFlags = ProtocolConstants.auxParkingBrake;
  int _activeViewNum = 0;
  int _lastSelectedView = 1;

  bool _wheelTouchActive = false;
  int _arrowSteerDir = 0; // -1 left, 0 none, +1 right
  double _wheelAngleDeg = 0.0;
  double _wheelFiltered = 0.0;
  double _gyroAngleDeg = 0.0;
  double _lastUrgentLt = 0.0;
  double _lastUrgentRt = 0.0;
  double _lastPublishedWheelDeg = 0.0;
  DateTime _lastStepAt = DateTime.now();
  StreamSubscription<double>? _gyroSub;
  bool _disposed = false;

  bool get needsUiSync => (_wheelAngleDeg - _lastPublishedWheelDeg).abs() >= 0.25;

  void updateProfile(ControllerProfile next) {
    _profile = next;
    final wantGyro = next.gyroSteeringEnabled &&
        (next.mode == ProfileMode.truckSimulator || next.mode == ProfileMode.racing);
    _syncGyro(wantGyro);
  }

  void _syncGyro(bool enable) {
    if (enable && _gyroSub == null) {
      _gyroSub = DeviceBridge.gyroRollStream().listen(
        (rollDeg) {
          _gyroAngleDeg = _gyroAngleDeg * 0.68 + rollDeg * 0.32;
        },
        onError: (_) {},
      );
    } else if (!enable && _gyroSub != null) {
      _gyroSub?.cancel();
      _gyroSub = null;
      _gyroAngleDeg = 0.0;
    }
  }

  void setButtonBit(int mask, bool pressed) {
    final before = _buttonsMask;
    if (pressed) {
      _buttonsMask |= mask;
    } else {
      _buttonsMask &= ~mask;
    }
    if (_buttonsMask != before) {
      publishSnapshot();
      onUrgentInput?.call(force: true);
    }
  }

  void setLeftStick(double xNorm, double yNorm) {
    _lx = (xNorm.clamp(-1.0, 1.0) * 32767.0).round().clamp(-32768, 32767);
    _ly = (yNorm.clamp(-1.0, 1.0) * 32767.0).round().clamp(-32768, 32767);
    onUrgentInput?.call(force: false);
  }

  void setRightStick(double xNorm, double yNorm) {
    _rx = (xNorm.clamp(-1.0, 1.0) * 32767.0).round().clamp(-32768, 32767);
    _ry = (yNorm.clamp(-1.0, 1.0) * 32767.0).round().clamp(-32768, 32767);
    onUrgentInput?.call(force: false);
  }

  void setLeftTrigger(double norm) {
    final clamped = norm.clamp(0.0, 1.0);
    _lt = (clamped * 65535.0).round().clamp(0, 65535);
    publishSnapshot();
    final jump = (clamped - _lastUrgentLt).abs() >= 0.06;
    final edge = clamped <= 0.01 || clamped >= 0.99 || jump;
    if (edge) _lastUrgentLt = clamped;
    onUrgentInput?.call(force: edge);
  }

  void setRightTrigger(double norm) {
    final clamped = norm.clamp(0.0, 1.0);
    _rt = (clamped * 65535.0).round().clamp(0, 65535);
    publishSnapshot();
    final jump = (clamped - _lastUrgentRt).abs() >= 0.06;
    final edge = clamped <= 0.01 || clamped >= 0.99 || jump;
    if (edge) _lastUrgentRt = clamped;
    onUrgentInput?.call(force: edge);
  }

  void setClutch(double norm) {
    _clutch = (norm.clamp(0.0, 1.0) * 65535.0).round().clamp(0, 65535);
    publishSnapshot();
    onUrgentInput?.call(force: false);
  }

  void setSteeringWheelTouch(bool active, double deltaDeg) {
    _wheelTouchActive = active;
    if (active) {
      final halfRange = (_profile.steeringRangeDeg * 0.5).clamp(60.0, 450.0);
      _wheelAngleDeg = (_wheelAngleDeg + deltaDeg).clamp(-halfRange, halfRange);
      publishSnapshot();
      onUrgentInput?.call(force: false);
    } else {
      onUrgentInput?.call(force: true);
    }
  }

  void setSteeringSliderNorm(bool active, double norm) {
    _wheelTouchActive = active;
    final halfRange = (_profile.steeringRangeDeg * 0.5).clamp(60.0, 450.0);
    if (active) {
      _wheelAngleDeg = norm.clamp(-1.0, 1.0) * halfRange;
      publishSnapshot();
      onUrgentInput?.call(force: false);
    } else {
      onUrgentInput?.call(force: true);
    }
  }

  void setArrowSteer(int direction) {
    _arrowSteerDir = direction.clamp(-1, 1);
    onUrgentInput?.call(force: true);
  }

  void shiftGear(int delta) {
    _gear = (_gear + delta).clamp(-1, 18);
    publishSnapshot();
    onUrgentInput?.call(force: true);
  }

  void setGearExact(int gear) {
    _gear = gear.clamp(-1, 18);
    publishSnapshot();
    onUrgentInput?.call(force: true);
  }

  void toggleAuxLatch(int flag) {
    _auxFlags ^= flag;
    if (flag == ProtocolConstants.auxBlinkerL && (_auxFlags & ProtocolConstants.auxBlinkerL) != 0) {
      _auxFlags &= ~ProtocolConstants.auxBlinkerR;
    } else if (flag == ProtocolConstants.auxBlinkerR && (_auxFlags & ProtocolConstants.auxBlinkerR) != 0) {
      _auxFlags &= ~ProtocolConstants.auxBlinkerL;
    }
    publishSnapshot();
  }

  void setViewKeyPressed(int viewNumber, bool pressed) {
    final clamped = viewNumber.clamp(1, 9);
    if (pressed) {
      _activeViewNum = clamped;
      _lastSelectedView = clamped;
      _auxFlags = (_auxFlags & 0x00FF) | ((clamped & 0x0F) << 8);
    } else if (_activeViewNum == clamped) {
      _activeViewNum = 0;
      _auxFlags &= 0x00FF;
    }
    publishSnapshot();
    onUrgentInput?.call(force: true);
  }

  void triggerRumble(int lowFreq, int highFreq, int durationMs) {
    if (!_profile.rumbleEnabled) return;
    DeviceBridge.vibrate(lowFreq, highFreq, durationMs);
  }

  void neutralizeAll() {
    _buttonsMask = 0;
    _lx = 0;
    _ly = 0;
    _rx = 0;
    _ry = 0;
    _lt = 0;
    _rt = 0;
    _clutch = 0;
    _activeViewNum = 0;
    _auxFlags &= 0x00FF;
    _wheelTouchActive = false;
    _arrowSteerDir = 0;
    _wheelAngleDeg = 0.0;
    _wheelFiltered = 0.0;
    publishSnapshot();
  }

  Uint8List sampleAndEncode(NxgbCodec codec, int timestampUs) {
    final now = DateTime.now();
    final dtSec = (now.difference(_lastStepAt).inMicroseconds / 1000000.0).clamp(0.001, 0.1);
    _lastStepAt = now;

    final halfRange = (_profile.steeringRangeDeg * 0.5).clamp(60.0, 450.0);
    if (_arrowSteerDir != 0) {
      final arrowSpeed = halfRange * 5.2 * dtSec;
      _wheelAngleDeg = (_wheelAngleDeg + _arrowSteerDir * arrowSpeed).clamp(-halfRange, halfRange);
    } else if (_profile.gyroSteeringEnabled && !_wheelTouchActive) {
      final targetDeg = (_gyroAngleDeg / 45.0).clamp(-1.0, 1.0) * halfRange;
      _wheelAngleDeg += (targetDeg - _wheelAngleDeg) * 0.45;
    } else if (!_wheelTouchActive && _wheelAngleDeg.abs() > 0.2) {
      final rtcStep = _profile.steeringReturnSpeed * halfRange * dtSec;
      if (_wheelAngleDeg.abs() <= rtcStep) {
        _wheelAngleDeg = 0.0;
      } else if (_wheelAngleDeg > 0.0) {
        _wheelAngleDeg -= rtcStep;
      } else {
        _wheelAngleDeg += rtcStep;
      }
    }

    final rawNorm = (_wheelAngleDeg / halfRange).clamp(-1.0, 1.0);
    final wheelI16 = applySteeringMath(
      rawAngleNorm: rawNorm,
      deadzone: 0.0,
      sensitivity: _profile.steeringSensitivity,
      gamma: _profile.steeringCurveGamma,
      prevFiltered: _wheelFiltered,
      smoothingAlpha: 1.0,
    );
    _wheelFiltered = wheelI16 / 32767.0;

    return codec.encodeInputState(
      buttons: _buttonsMask,
      lx: _lx,
      ly: _ly,
      rx: _rx,
      ry: _ry,
      lt: _lt,
      rt: _rt,
      wheelAngle: wheelI16,
      clutch: _clutch,
      gear: _gear,
      profileMode: _profile.mode.code,
      auxFlags: _auxFlags,
      timestampUs: timestampUs,
    );
  }

  void publishSnapshot() {
    if (_disposed) return;
    _lastPublishedWheelDeg = _wheelAngleDeg;
    visualState.value = LiveControllerVisualState(
      lx: _lx / 32767.0,
      ly: _ly / 32767.0,
      rx: _rx / 32767.0,
      ry: _ry / 32767.0,
      lt: _lt / 65535.0,
      rt: _rt / 65535.0,
      clutch: _clutch / 65535.0,
      wheelDegrees: _wheelAngleDeg,
      gear: _gear,
      engineOn: (_auxFlags & ProtocolConstants.auxEngineRunning) != 0,
      parkingBrakeOn: (_auxFlags & ProtocolConstants.auxParkingBrake) != 0,
      headlightsOn: (_auxFlags & ProtocolConstants.auxHeadlights) != 0,
      highBeamOn: (_auxFlags & ProtocolConstants.auxHighBeam) != 0,
      hazardsOn: (_auxFlags & ProtocolConstants.auxHazards) != 0,
      leftBlinkerOn: (_auxFlags & ProtocolConstants.auxBlinkerL) != 0,
      rightBlinkerOn: (_auxFlags & ProtocolConstants.auxBlinkerR) != 0,
      cruiseOn: (_auxFlags & ProtocolConstants.auxCruiseActive) != 0,
      activeView: _activeViewNum > 0 ? _activeViewNum : _lastSelectedView,
      buttonsMask: _buttonsMask,
    );
  }

  void dispose() {
    if (_disposed) return;
    _syncGyro(false);
    _disposed = true;
    visualState.dispose();
  }
}
