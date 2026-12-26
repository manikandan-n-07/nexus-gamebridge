import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/bw_theme.dart';

enum PedalPattern { ribs, chevrons, diagonal }

/// Monochrome multi-touch button tracked per pointer ID.
class BwTactileButton extends StatefulWidget {
  const BwTactileButton({
    super.key,
    required this.label,
    required this.onPressChanged,
    this.icon,
    this.subLabel,
    this.isLatched = false,
    this.circular = false,
  });

  final String label;
  final ValueChanged<bool> onPressChanged;
  final IconData? icon;
  final String? subLabel;
  final bool isLatched;
  final bool circular;

  @override
  State<BwTactileButton> createState() => _BwTactileButtonState();
}

class _BwTactileButtonState extends State<BwTactileButton> {
  int? _pointerId;
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed != next) {
      setState(() => _pressed = next);
      widget.onPressChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lit = _pressed || widget.isLatched;
    final fg = lit ? BwColors.black : BwColors.white;
    final subFg = lit ? BwColors.black.withValues(alpha: 0.72) : BwColors.muted;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_pointerId == null) {
          _pointerId = e.pointer;
          _setPressed(true);
        }
      },
      onPointerUp: (e) {
        if (_pointerId == e.pointer) {
          _pointerId = null;
          _setPressed(false);
        }
      },
      onPointerCancel: (e) {
        if (_pointerId == e.pointer) {
          _pointerId = null;
          _setPressed(false);
        }
      },
      child: Container(
        alignment: Alignment.center,
        padding: widget.circular
            ? const EdgeInsets.all(4)
            : const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        decoration: BoxDecoration(
          color: lit ? BwColors.white : (widget.circular ? BwColors.bg : BwColors.card),
          shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circular ? null : BorderRadius.circular(10),
          border: Border.all(
            color: lit
                ? BwColors.white
                : (widget.circular ? BwColors.white.withValues(alpha: 0.72) : BwColors.border),
            width: lit ? 2.2 : (widget.circular ? 1.5 : 1.2),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: widget.circular ? 15 : 17, color: fg),
                const SizedBox(height: 1),
              ],
              Text(
                widget.label,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fg,
                  fontSize: widget.icon != null ? (widget.circular ? 8.5 : 10) : 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  height: 1.05,
                ),
              ),
              if (widget.subLabel != null) ...[
                const SizedBox(height: 1),
                Text(
                  widget.subLabel!,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: subFg,
                    fontSize: 8.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                    height: 1.0,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Monochrome multi-touch vertical pedal / trigger bar (0%..100%).
class BwAnalogPedal extends StatefulWidget {
  const BwAnalogPedal({
    super.key,
    required this.label,
    required this.onValueChanged,
    this.isTreaded = false,
    this.pattern = PedalPattern.ribs,
  });

  final String label;
  final ValueChanged<double> onValueChanged;
  final bool isTreaded;
  final PedalPattern pattern;

  @override
  State<BwAnalogPedal> createState() => _BwAnalogPedalState();
}

class _BwAnalogPedalState extends State<BwAnalogPedal> {
  int? _pointerId;
  double _level = 0.0;

  void _updateFromLocal(Offset pos, double height) {
    final norm = (1.0 - (pos.dy / math.max(1.0, height))).clamp(0.0, 1.0);
    setState(() => _level = norm);
    widget.onValueChanged(norm);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final active = _level > 0.02;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointerId == null) {
              _pointerId = e.pointer;
              _updateFromLocal(e.localPosition, h);
            }
          },
          onPointerMove: (e) {
            if (_pointerId == e.pointer) {
              _updateFromLocal(e.localPosition, h);
            }
          },
          onPointerUp: (e) {
            if (_pointerId == e.pointer) {
              _pointerId = null;
              setState(() => _level = 0.0);
              widget.onValueChanged(0.0);
            }
          },
          onPointerCancel: (e) {
            if (_pointerId == e.pointer) {
              _pointerId = null;
              setState(() => _level = 0.0);
              widget.onValueChanged(0.0);
            }
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              decoration: BoxDecoration(
                color: BwColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? BwColors.white : BwColors.white.withValues(alpha: 0.72),
                  width: active ? 2.2 : 1.4,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      heightFactor: _level,
                      widthFactor: 1.0,
                      child: Container(color: BwColors.white.withValues(alpha: 0.90)),
                    ),
                  ),
                  if (widget.isTreaded)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _PedalTreadPainter(level: _level, pattern: widget.pattern),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: (h * 0.06).clamp(3.0, 8.0)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${(_level * 100).round()}%',
                              style: TextStyle(
                                color: _level > 0.85 ? BwColors.black : BwColors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.label,
                              style: TextStyle(
                                color: _level > 0.22 ? BwColors.black : BwColors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PedalTreadPainter extends CustomPainter {
  _PedalTreadPainter({required this.level, required this.pattern});
  final double level;
  final PedalPattern pattern;

  @override
  void paint(Canvas canvas, Size size) {
    final topPad = size.height * 0.17;
    final botPad = size.height * 0.17;
    final span = math.max(10.0, size.height - topPad - botPad);
    final fillTop = size.height * (1.0 - level);

    Paint paintFor(double y) {
      final underFill = y >= fillTop;
      return Paint()
        ..color = underFill
            ? BwColors.black.withValues(alpha: 0.26)
            : BwColors.white.withValues(alpha: 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }

    switch (pattern) {
      case PedalPattern.chevrons:
        const count = 4;
        for (var i = 0; i < count; i++) {
          final y = topPad + (span * (i + 0.5) / count);
          final tipY = y - math.min(9.0, span * 0.08);
          final p = paintFor(y);
          final path = Path()
            ..moveTo(size.width * 0.22, y)
            ..lineTo(size.width * 0.50, tipY)
            ..lineTo(size.width * 0.78, y);
          canvas.drawPath(path, p);
        }
      case PedalPattern.diagonal:
        const count = 5;
        for (var i = 0; i < count; i++) {
          final y = topPad + (span * i / (count - 1));
          final drop = math.min(10.0, span * 0.10);
          canvas.drawLine(
            Offset(size.width * 0.18, y + drop * 0.5),
            Offset(size.width * 0.82, y - drop * 0.5),
            paintFor(y),
          );
        }
      case PedalPattern.ribs:
        const ribs = 6;
        for (var i = 0; i < ribs; i++) {
          final y = topPad + (span * i / (ribs - 1));
          canvas.drawLine(
            Offset(size.width * 0.18, y),
            Offset(size.width * 0.82, y),
            paintFor(y),
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant _PedalTreadPainter old) =>
      (old.level - level).abs() > 0.01 || old.pattern != pattern;
}

/// Monochrome multi-touch heavy-duty truck/racing steering wheel with optional center horn button.
class BwSteeringWheel extends StatefulWidget {
  const BwSteeringWheel({
    super.key,
    required this.wheelDegrees,
    required this.rangeDegrees,
    required this.onWheelTouch,
    this.onHornPress,
  });

  final double wheelDegrees;
  final double rangeDegrees;
  final void Function(bool active, double deltaDeg) onWheelTouch;
  final ValueChanged<bool>? onHornPress;

  @override
  State<BwSteeringWheel> createState() => _BwSteeringWheelState();
}

class _BwSteeringWheelState extends State<BwSteeringWheel> {
  int? _wheelPointerId;
  int? _hornPointerId;
  double _prevAngle = 0.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final cx = side / 2.0;
        final cy = side / 2.0;
        final hornRadius = side * 0.16;
        final hornActive = _hornPointerId != null;

        return Center(
          child: SizedBox(
            width: side,
            height: side,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                final dx = e.localPosition.dx - cx;
                final dy = e.localPosition.dy - cy;
                final dist = math.sqrt(dx * dx + dy * dy);
                if (widget.onHornPress != null && dist <= hornRadius && _hornPointerId == null) {
                  _hornPointerId = e.pointer;
                  setState(() {});
                  widget.onHornPress!(true);
                  return;
                }
                if (_wheelPointerId == null) {
                  _wheelPointerId = e.pointer;
                  _prevAngle = math.atan2(dy, dx);
                  setState(() {});
                  widget.onWheelTouch(true, 0.0);
                }
              },
              onPointerMove: (e) {
                if (_wheelPointerId == e.pointer) {
                  final cur = math.atan2(e.localPosition.dy - cy, e.localPosition.dx - cx);
                  var delta = cur - _prevAngle;
                  if (delta > math.pi) delta -= 2.0 * math.pi;
                  if (delta < -math.pi) delta += 2.0 * math.pi;
                  _prevAngle = cur;
                  widget.onWheelTouch(true, delta * 180.0 / math.pi);
                }
              },
              onPointerUp: (e) {
                if (_hornPointerId == e.pointer) {
                  _hornPointerId = null;
                  setState(() {});
                  widget.onHornPress?.call(false);
                } else if (_wheelPointerId == e.pointer) {
                  _wheelPointerId = null;
                  setState(() {});
                  widget.onWheelTouch(false, 0.0);
                }
              },
              onPointerCancel: (e) {
                if (_hornPointerId == e.pointer) {
                  _hornPointerId = null;
                  setState(() {});
                  widget.onHornPress?.call(false);
                } else if (_wheelPointerId == e.pointer) {
                  _wheelPointerId = null;
                  setState(() {});
                  widget.onWheelTouch(false, 0.0);
                }
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size.square(side),
                    painter: _SteeringWheelPainter(
                      wheelDegrees: widget.wheelDegrees,
                      rangeDegrees: widget.rangeDegrees,
                      isActive: _wheelPointerId != null,
                      hornActive: hornActive,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${widget.wheelDegrees.round()}°',
                        style: TextStyle(
                          color: hornActive ? BwColors.black : BwColors.white,
                          fontSize: (side * 0.095).clamp(11.0, 17.0),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        widget.onHornPress != null ? 'HORN' : '/${widget.rangeDegrees.round()}°',
                        style: TextStyle(
                          color: hornActive ? BwColors.black : BwColors.muted,
                          fontSize: (side * 0.052).clamp(8.0, 10.5),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SteeringWheelPainter extends CustomPainter {
  _SteeringWheelPainter({
    required this.wheelDegrees,
    required this.rangeDegrees,
    required this.isActive,
    required this.hornActive,
  });

  final double wheelDegrees;
  final double rangeDegrees;
  final bool isActive;
  final bool hornActive;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = (size.shortestSide / 2) - 10;
    if (r <= 14) return;

    // Outer degree graduation ticks along upper housing arc
    final tickPaint = Paint()
      ..color = BwColors.border
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = -4; i <= 4; i++) {
      final a = (-90.0 + i * 22.5) * math.pi / 180.0;
      final inner = r + 5;
      final outer = r + (i == 0 ? 11 : 8);
      canvas.drawLine(
        Offset(c.dx + math.cos(a) * inner, c.dy + math.sin(a) * inner),
        Offset(c.dx + math.cos(a) * outer, c.dy + math.sin(a) * outer),
        i == 0
            ? (Paint()
              ..color = BwColors.white
              ..strokeWidth = 2.0
              ..strokeCap = StrokeCap.round)
            : tickPaint,
      );
    }

    // Inner recessed dish
    canvas.drawCircle(c, r, Paint()..color = BwColors.surface);

    // Thick heavy truck rim + recessed grip groove
    final rimWidth = (r * 0.22).clamp(12.0, 25.0);
    canvas.drawCircle(
      c,
      r - rimWidth * 0.15,
      Paint()
        ..color = BwColors.cardRaised
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimWidth,
    );
    canvas.drawCircle(
      c,
      r + 3,
      Paint()
        ..color = isActive ? BwColors.white : BwColors.muted
        ..style = PaintingStyle.stroke
        ..strokeWidth = isActive ? 2.5 : 1.5,
    );
    canvas.drawCircle(
      c,
      r - rimWidth * 0.55,
      Paint()
        ..color = BwColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Heavy 4-spoke commercial wheel geometry rotating with wheelDegrees
    final spokeAngles = [
      wheelDegrees + 162.0,
      wheelDegrees + 18.0,
      wheelDegrees + 112.0,
      wheelDegrees + 68.0,
    ];
    final spokePaint = Paint()
      ..color = BwColors.border
      ..strokeWidth = (r * 0.12).clamp(6.0, 13.0)
      ..strokeCap = StrokeCap.round;

    for (final deg in spokeAngles) {
      final a = deg * math.pi / 180.0;
      canvas.drawLine(
        c,
        Offset(c.dx + math.cos(a) * (r - rimWidth * 0.35), c.dy + math.sin(a) * (r - rimWidth * 0.35)),
        spokePaint,
      );
    }

    // 12 o'clock white center alignment band on rim
    final topRad = (wheelDegrees - 90.0) * math.pi / 180.0;
    canvas.drawLine(
      Offset(c.dx + math.cos(topRad) * (r - rimWidth * 0.60), c.dy + math.sin(topRad) * (r - rimWidth * 0.60)),
      Offset(c.dx + math.cos(topRad) * (r + 4.0), c.dy + math.sin(topRad) * (r + 4.0)),
      Paint()
        ..color = BwColors.white
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round,
    );

    // Center horn boss
    final hubR = r * 0.33;
    canvas.drawCircle(c, hubR, Paint()..color = hornActive ? BwColors.white : BwColors.bg);
    canvas.drawCircle(
      c,
      hubR,
      Paint()
        ..color = BwColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _SteeringWheelPainter old) =>
      old.wheelDegrees != wheelDegrees ||
      old.rangeDegrees != rangeDegrees ||
      old.isActive != isActive ||
      old.hornActive != hornActive;
}

/// Monochrome multi-touch 2D analog stick.
class BwAnalogStick extends StatefulWidget {
  const BwAnalogStick({
    super.key,
    required this.label,
    required this.onMove,
  });

  final String label;
  final void Function(double xNorm, double yNorm) onMove;

  @override
  State<BwAnalogStick> createState() => _BwAnalogStickState();
}

class _BwAnalogStickState extends State<BwAnalogStick> {
  int? _pointerId;
  double _kx = 0.0;
  double _ky = 0.0;

  void _update(Offset pos, double side) {
    final cx = side / 2;
    final cy = side / 2;
    final maxR = math.max(12.0, side * 0.36);
    final dx = pos.dx - cx;
    final dy = pos.dy - cy;
    final dist = math.sqrt(dx * dx + dy * dy);
    final clamped = math.min(dist, maxR);
    final nx = dist > 0.001 ? (dx / dist) * (clamped / maxR) : 0.0;
    final ny = dist > 0.001 ? (dy / dist) * (clamped / maxR) : 0.0;
    setState(() {
      _kx = nx;
      _ky = ny;
    });
    widget.onMove(nx, -ny);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        return Center(
          child: SizedBox(
            width: side,
            height: side,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                if (_pointerId == null) {
                  _pointerId = e.pointer;
                  _update(e.localPosition, side);
                }
              },
              onPointerMove: (e) {
                if (_pointerId == e.pointer) {
                  _update(e.localPosition, side);
                }
              },
              onPointerUp: (e) {
                if (_pointerId == e.pointer) {
                  _pointerId = null;
                  setState(() {
                    _kx = 0.0;
                    _ky = 0.0;
                  });
                  widget.onMove(0.0, 0.0);
                }
              },
              onPointerCancel: (e) {
                if (_pointerId == e.pointer) {
                  _pointerId = null;
                  setState(() {
                    _kx = 0.0;
                    _ky = 0.0;
                  });
                  widget.onMove(0.0, 0.0);
                }
              },
              child: CustomPaint(
                painter: _StickPainter(
                  kx: _kx,
                  ky: _ky,
                  active: _pointerId != null,
                  label: widget.label,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StickPainter extends CustomPainter {
  _StickPainter({required this.kx, required this.ky, required this.active, required this.label});
  final double kx;
  final double ky;
  final bool active;
  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = Offset(r, r);
    canvas.drawCircle(c, r - 2, Paint()..color = BwColors.surface);
    canvas.drawCircle(
      c,
      r - 2,
      Paint()
        ..color = active ? BwColors.white : BwColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 2.4 : 1.4,
    );
    canvas.drawCircle(
      c,
      r * 0.25,
      Paint()
        ..color = BwColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    final travel = r * 0.60;
    final puck = Offset(c.dx + kx * travel, c.dy + ky * travel);
    canvas.drawCircle(puck, r * 0.34, Paint()..color = active ? BwColors.white : BwColors.cardRaised);
    canvas.drawCircle(
      puck,
      r * 0.34,
      Paint()
        ..color = BwColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _StickPainter old) =>
      old.kx != kx || old.ky != ky || old.active != active;
}

/// Monochrome multi-touch 4-way D-pad.
class BwDpad extends StatefulWidget {
  const BwDpad({super.key, required this.onMaskChanged});

  final void Function(bool up, bool down, bool left, bool right) onMaskChanged;

  @override
  State<BwDpad> createState() => _BwDpadState();
}

class _BwDpadState extends State<BwDpad> {
  int? _pointerId;
  bool _u = false, _d = false, _l = false, _r = false;

  void _eval(Offset pos, double side) {
    final nx = (pos.dx / math.max(1.0, side)) * 2.0 - 1.0;
    final ny = (pos.dy / math.max(1.0, side)) * 2.0 - 1.0;
    setState(() {
      _u = ny < -0.25;
      _d = ny > 0.25;
      _l = nx < -0.25;
      _r = nx > 0.25;
    });
    widget.onMaskChanged(_u, _d, _l, _r);
  }

  void _clear() {
    setState(() {
      _u = false;
      _d = false;
      _l = false;
      _r = false;
    });
    widget.onMaskChanged(false, false, false, false);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        return Center(
          child: SizedBox(
            width: side,
            height: side,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                if (_pointerId == null) {
                  _pointerId = e.pointer;
                  _eval(e.localPosition, side);
                }
              },
              onPointerMove: (e) {
                if (_pointerId == e.pointer) _eval(e.localPosition, side);
              },
              onPointerUp: (e) {
                if (_pointerId == e.pointer) {
                  _pointerId = null;
                  _clear();
                }
              },
              onPointerCancel: (e) {
                if (_pointerId == e.pointer) {
                  _pointerId = null;
                  _clear();
                }
              },
              child: CustomPaint(painter: _DpadPainter(up: _u, down: _d, left: _l, right: _r)),
            ),
          ),
        );
      },
    );
  }
}

class _DpadPainter extends CustomPainter {
  _DpadPainter({required this.up, required this.down, required this.left, required this.right});
  final bool up, down, left, right;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final arm = w * 0.34;
    canvas.drawCircle(Offset(w / 2, h / 2), w * 0.48, Paint()..color = BwColors.surface);

    void drawArm(Rect rect, bool active) {
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(6));
      canvas.drawRRect(rr, Paint()..color = active ? BwColors.white : BwColors.card);
      canvas.drawRRect(
        rr,
        Paint()
          ..color = active ? BwColors.white : BwColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    drawArm(Rect.fromLTWH((w - arm) / 2, 4, arm, h * 0.35), up);
    drawArm(Rect.fromLTWH((w - arm) / 2, h * 0.61, arm, h * 0.35), down);
    drawArm(Rect.fromLTWH(4, (h - arm) / 2, w * 0.35, arm), left);
    drawArm(Rect.fromLTWH(w * 0.61, (h - arm) / 2, w * 0.35, arm), right);
  }

  @override
  bool shouldRepaint(covariant _DpadPainter old) =>
      old.up != up || old.down != down || old.left != left || old.right != right;
}

class BwHShifterOverlay extends StatelessWidget {
  const BwHShifterOverlay({
    super.key,
    required this.currentGear,
    required this.onSelectGear,
    required this.onClose,
  });

  final int currentGear;
  final ValueChanged<int> onSelectGear;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    Widget cell(int gear, String lbl) {
      final sel = currentGear == gear;
      return SizedBox(
        width: 44,
        height: 40,
        child: BwTactileButton(
          label: lbl,
          isLatched: sel,
          onPressChanged: (down) {
            if (down) onSelectGear(gear);
          },
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: BwColors.bg.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BwColors.white, width: 1.6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('H-SHIFTER', style: TextStyle(color: BwColors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onClose,
                child: const Text('CLOSE', style: TextStyle(color: BwColors.muted, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(mainAxisSize: MainAxisSize.min, children: [cell(1, '1'), const SizedBox(width: 6), cell(3, '3'), const SizedBox(width: 6), cell(5, '5'), const SizedBox(width: 6), cell(-1, 'R')]),
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, children: [cell(2, '2'), const SizedBox(width: 6), cell(4, '4'), const SizedBox(width: 6), cell(6, '6'), const SizedBox(width: 6), cell(0, 'N')]),
        ],
      ),
    );
  }
}

/// Monochrome 3x3 Camera View Keypad for keys 1..9 (ATS / ETS2 camera switchers).
class BwCameraViewPad extends StatelessWidget {
  const BwCameraViewPad({
    super.key,
    required this.activeView,
    required this.onViewKeyChanged,
    required this.onClose,
  });

  final int activeView;
  final void Function(int viewNum, bool pressed) onViewKeyChanged;
  final VoidCallback onClose;

  static const _viewLabels = <(int, String)>[
    (1, 'CABIN'),
    (2, 'CHASE'),
    (3, 'TOP'),
    (4, 'ROOF'),
    (5, 'WINDOW'),
    (6, 'BUMP'),
    (7, 'WHEEL'),
    (8, 'FLYBY'),
    (9, 'NEXT'),
  ];

  @override
  Widget build(BuildContext context) {
    Widget cell(int num, String sub) {
      return SizedBox(
        width: 58,
        height: 44,
        child: BwTactileButton(
          label: '$num',
          subLabel: sub,
          isLatched: activeView == num,
          onPressChanged: (down) => onViewKeyChanged(num, down),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: BwColors.bg.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BwColors.white, width: 1.6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('VIEW KEYS 1 - 9', style: TextStyle(color: BwColors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onClose,
                child: const Text('CLOSE', style: TextStyle(color: BwColors.muted, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var row = 0; row < 3; row++) ...[
            if (row > 0) const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var col = 0; col < 3; col++) ...[
                  if (col > 0) const SizedBox(width: 6),
                  cell(_viewLabels[row * 3 + col].$1, _viewLabels[row * 3 + col].$2),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Monochrome multi-touch Left/Right steering buttons for Truck/Racing cockpit.
class BwSteerArrows extends StatefulWidget {
  const BwSteerArrows({
    super.key,
    required this.wheelDegrees,
    required this.rangeDegrees,
    required this.onDirectionChanged,
    this.onHornPress,
  });

  final double wheelDegrees;
  final double rangeDegrees;
  final ValueChanged<int> onDirectionChanged;
  final ValueChanged<bool>? onHornPress;

  @override
  State<BwSteerArrows> createState() => _BwSteerArrowsState();
}

class _BwSteerArrowsState extends State<BwSteerArrows> {
  bool _leftDown = false;
  bool _rightDown = false;

  void _emit() {
    if (_leftDown && !_rightDown) {
      widget.onDirectionChanged(-1);
    } else if (_rightDown && !_leftDown) {
      widget.onDirectionChanged(1);
    } else {
      widget.onDirectionChanged(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final half = (widget.rangeDegrees * 0.5).clamp(45.0, 450.0);
    final norm = (widget.wheelDegrees / half).clamp(-1.0, 1.0);

    return Column(
      children: [
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: BwColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: BwColors.border),
          ),
          child: Row(
            children: [
              Text(
                '${widget.wheelDegrees.round()}°',
                style: const TextStyle(color: BwColors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final w = math.max(12.0, c.maxWidth);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(height: 3, color: BwColors.border),
                        Container(width: 2, height: 10, color: BwColors.muted),
                        Positioned(
                          left: ((norm + 1.0) * 0.5) * math.max(0.0, w - 8),
                          child: Container(
                            width: 8,
                            height: 12,
                            decoration: BoxDecoration(
                              color: BwColors.white,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (widget.onHornPress != null) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 44,
                  height: 21,
                  child: BwTactileButton(
                    label: 'HORN',
                    onPressChanged: widget.onHornPress!,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: BwTactileButton(
                  label: 'LEFT',
                  icon: Icons.chevron_left_rounded,
                  onPressChanged: (d) {
                    _leftDown = d;
                    _emit();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BwTactileButton(
                  label: 'RIGHT',
                  icon: Icons.chevron_right_rounded,
                  onPressChanged: (d) {
                    _rightDown = d;
                    _emit();
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Monochrome multi-touch horizontal steering slider (instant direct deflection).
class BwSteerSlider extends StatefulWidget {
  const BwSteerSlider({
    super.key,
    required this.wheelDegrees,
    required this.rangeDegrees,
    required this.onSliderTouch,
    this.onHornPress,
  });

  final double wheelDegrees;
  final double rangeDegrees;
  final void Function(bool active, double norm) onSliderTouch;
  final ValueChanged<bool>? onHornPress;

  @override
  State<BwSteerSlider> createState() => _BwSteerSliderState();
}

class _BwSteerSliderState extends State<BwSteerSlider> {
  int? _pointerId;

  void _updateFromLocal(Offset pos, double width) {
    final norm = ((pos.dx / math.max(1.0, width)) * 2.0 - 1.0).clamp(-1.0, 1.0);
    widget.onSliderTouch(true, norm);
  }

  @override
  Widget build(BuildContext context) {
    final half = (widget.rangeDegrees * 0.5).clamp(45.0, 450.0);
    final norm = (widget.wheelDegrees / half).clamp(-1.0, 1.0);
    final active = _pointerId != null;

    return Column(
      children: [
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: BwColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: BwColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'SLIDE  ${widget.wheelDegrees.round()}°',
                      maxLines: 1,
                      style: const TextStyle(color: BwColors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              if (widget.onHornPress != null) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 44,
                  height: 21,
                  child: BwTactileButton(
                    label: 'HORN',
                    onPressChanged: widget.onHornPress!,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              final puckW = (w * 0.16).clamp(32.0, 56.0);
              final travel = math.max(1.0, w - puckW);
              final leftPos = ((norm + 1.0) * 0.5) * travel;

              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  if (_pointerId == null) {
                    _pointerId = e.pointer;
                    setState(() {});
                    _updateFromLocal(e.localPosition, w);
                  }
                },
                onPointerMove: (e) {
                  if (_pointerId == e.pointer) {
                    _updateFromLocal(e.localPosition, w);
                  }
                },
                onPointerUp: (e) {
                  if (_pointerId == e.pointer) {
                    _pointerId = null;
                    setState(() {});
                    widget.onSliderTouch(false, 0.0);
                  }
                },
                onPointerCancel: (e) {
                  if (_pointerId == e.pointer) {
                    _pointerId = null;
                    setState(() {});
                    widget.onSliderTouch(false, 0.0);
                  }
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: BwColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active ? BwColors.white : BwColors.border,
                      width: active ? 2.0 : 1.3,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: Container(
                          height: 4,
                          margin: const EdgeInsets.symmetric(horizontal: 14),
                          color: BwColors.border,
                        ),
                      ),
                      Center(
                        child: Container(
                          width: 2,
                          height: h * 0.45,
                          color: BwColors.muted,
                        ),
                      ),
                      Positioned(
                        left: leftPos,
                        top: 6,
                        bottom: 6,
                        child: Container(
                          width: puckW,
                          decoration: BoxDecoration(
                            color: active ? BwColors.white : BwColors.cardRaised,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: BwColors.white, width: 1.8),
                          ),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            color: active ? BwColors.black : BwColors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Monochrome twin-dial instrument cluster modeled after mobile truck sim gauges.
class BwTruckCluster extends StatelessWidget {
  const BwTruckCluster({
    super.key,
    required this.throttle,
    required this.brake,
    required this.wheelDegrees,
    required this.gear,
    required this.engineOn,
    required this.parkingBrakeOn,
    required this.headlightsOn,
    required this.highBeamOn,
    required this.cruiseOn,
    required this.leftBlinkerOn,
    required this.rightBlinkerOn,
  });

  final double throttle;
  final double brake;
  final double wheelDegrees;
  final int gear;
  final bool engineOn;
  final bool parkingBrakeOn;
  final bool headlightsOn;
  final bool highBeamOn;
  final bool cruiseOn;
  final bool leftBlinkerOn;
  final bool rightBlinkerOn;

  @override
  Widget build(BuildContext context) {
    final rpmLevel = engineOn ? (0.14 + throttle.clamp(0.0, 1.0) * 0.86) : (throttle.clamp(0.0, 1.0) * 0.85);
    final gearLabel = gear < 0 ? 'REV' : (gear == 0 ? 'N' : 'G$gear');

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final showDials = h >= 68 && w >= 170;

        Widget tag(String txt, bool active) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: active ? BwColors.white : BwColors.bg,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: active ? BwColors.white : BwColors.border, width: 0.8),
              ),
              child: Text(
                txt,
                style: TextStyle(
                  color: active ? BwColors.black : BwColors.dim,
                  fontSize: 8.0,
                  fontWeight: FontWeight.w800,
                ),
              ),
            );

        if (!showDials) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: BwColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: BwColors.border, width: 1.2),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.turn_left_rounded, size: 15, color: leftBlinkerOn ? BwColors.white : BwColors.dim),
                  const SizedBox(width: 6),
                  Text('RPM:${(rpmLevel * 100).round()}%', style: const TextStyle(color: BwColors.muted, fontSize: 10, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: BwColors.bg,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: BwColors.white, width: 1.2),
                    ),
                    child: Text(gearLabel, style: const TextStyle(color: BwColors.white, fontSize: 12, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 6),
                  Text('BRK:${(brake * 100).round()}%', style: const TextStyle(color: BwColors.muted, fontSize: 10, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 6),
                  tag('ENG', engineOn),
                  const SizedBox(width: 3),
                  tag('PRK', parkingBrakeOn),
                  const SizedBox(width: 6),
                  Icon(Icons.turn_right_rounded, size: 15, color: rightBlinkerOn ? BwColors.white : BwColors.dim),
                ],
              ),
            ),
          );
        }

        final dialSide = math.min(h - 10, w * 0.30).clamp(44.0, 96.0);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: BwColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: BwColors.border, width: 1.2),
          ),
          child: Row(
            children: [
              SizedBox(
                width: dialSide,
                height: dialSide,
                child: CustomPaint(
                  painter: _BwGaugeDialPainter(level: rpmLevel, label: 'RPM'),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.turn_left_rounded, size: 14, color: leftBlinkerOn ? BwColors.white : BwColors.dim),
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                              decoration: BoxDecoration(
                                color: BwColors.bg,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: BwColors.white, width: 1.3),
                              ),
                              child: Text(
                                gearLabel,
                                style: const TextStyle(
                                  color: BwColors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.turn_right_rounded, size: 14, color: rightBlinkerOn ? BwColors.white : BwColors.dim),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${wheelDegrees.round()}°',
                          style: const TextStyle(color: BwColors.muted, fontSize: 9.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            tag('ENG', engineOn),
                            const SizedBox(width: 2),
                            tag('PRK', parkingBrakeOn),
                            const SizedBox(width: 2),
                            tag('LGT', headlightsOn),
                            const SizedBox(width: 2),
                            tag('HI', highBeamOn),
                            const SizedBox(width: 2),
                            tag('CRS', cruiseOn),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: dialSide,
                height: dialSide,
                child: CustomPaint(
                  painter: _BwGaugeDialPainter(level: brake.clamp(0.0, 1.0), label: 'BRK'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BwGaugeDialPainter extends CustomPainter {
  _BwGaugeDialPainter({required this.level, required this.label});
  final double level;
  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = (size.shortestSide / 2) - 3;
    if (r <= 10) return;

    canvas.drawCircle(c, r, Paint()..color = BwColors.bg);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = BwColors.white.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    const startDeg = 135.0;
    const sweepDeg = 270.0;
    const ticks = 9;
    for (var i = 0; i < ticks; i++) {
      final t = i / (ticks - 1);
      final rad = (startDeg + sweepDeg * t) * math.pi / 180.0;
      final isMajor = i % 2 == 0;
      final inner = r * (isMajor ? 0.66 : 0.76);
      final outer = r * 0.90;
      canvas.drawLine(
        Offset(c.dx + math.cos(rad) * inner, c.dy + math.sin(rad) * inner),
        Offset(c.dx + math.cos(rad) * outer, c.dy + math.sin(rad) * outer),
        Paint()
          ..color = t <= level + 0.04 ? BwColors.white : BwColors.border
          ..strokeWidth = isMajor ? 2.0 : 1.2
          ..strokeCap = StrokeCap.round,
      );
    }

    final needleRad = (startDeg + sweepDeg * level.clamp(0.0, 1.0)) * math.pi / 180.0;
    canvas.drawLine(
      c,
      Offset(c.dx + math.cos(needleRad) * (r * 0.72), c.dy + math.sin(needleRad) * (r * 0.72)),
      Paint()
        ..color = BwColors.white
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, r * 0.14, Paint()..color = BwColors.white);

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: BwColors.muted,
          fontSize: (r * 0.28).clamp(7.0, 10.0),
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy + r * 0.34));
  }

  @override
  bool shouldRepaint(covariant _BwGaugeDialPainter old) =>
      (old.level - level).abs() > 0.01 || old.label != label;
}
