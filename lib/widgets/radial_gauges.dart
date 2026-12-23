import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/civic_theme.dart';

/// Civic 8th Gen Inspired RPM Radial Gauge (0–8000 RPM).
/// Electric Blue arc transitioning to Type-R Crimson Red at 6800 redline.
/// Smoothly interpolates incoming RPM samples (`80ms` easeOut) at 60fps inside [RepaintBoundary].
class RpmGaugeWidget extends StatefulWidget {
  final double rpm;
  final double size;
  final bool hudMode;

  const RpmGaugeWidget({
    super.key,
    required this.rpm,
    this.size = 210,
    this.hudMode = false,
  });

  @override
  State<RpmGaugeWidget> createState() => _RpmGaugeWidgetState();
}

class _RpmGaugeWidgetState extends State<RpmGaugeWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _rpmAnim;
  double _currentRpm = 0;

  @override
  void initState() {
    super.initState();
    _currentRpm = widget.rpm.clamp(0.0, 8000.0);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
    );
    _rpmAnim = AlwaysStoppedAnimation<double>(_currentRpm);
  }

  @override
  void didUpdateWidget(covariant RpmGaugeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.rpm.clamp(0.0, 8000.0);
    if ((next - oldWidget.rpm).abs() > 0.5) {
      final from = _rpmAnim.value;
      _rpmAnim = Tween<double>(begin: from, end: next).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOut),
      );
      _currentRpm = next;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final hudMode = widget.hudMode;

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: AnimatedBuilder(
          animation: _rpmAnim,
          builder: (context, _) {
            final value = _rpmAnim.value.clamp(0.0, 8000.0);
            final isRedline = value >= 6800;

            return CustomPaint(
              painter: _RadialGaugePainter(
                value: value,
                minValue: 0,
                maxValue: 8000,
                redlineValue: 6800,
                majorSteps: 8,
                hudMode: hudMode,
                isTemperature: false,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'RPM',
                      style: CivicTheme.labelEn(
                        size: size * 0.068,
                        color: CivicTheme.textSecondary,
                        letterSpacing: 2.0,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value.toInt().toString(),
                      style: CivicTheme.gaugeOrbitron(
                        size: size * 0.165,
                        color: isRedline
                            ? CivicTheme.typeRRed
                            : (hudMode
                                ? CivicTheme.civicBlue
                                : CivicTheme.textPrimary),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isRedline ? 'REDLINE' : 'x1000 r/min',
                      style: CivicTheme.labelEn(
                        size: size * 0.056,
                        color: isRedline
                            ? CivicTheme.typeRRed
                            : CivicTheme.civicBlue.withValues(alpha: 0.85),
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Civic R16A Coolant Temperature Radial Gauge (40°C–120°C).
class CoolantGaugeWidget extends StatelessWidget {
  final double? tempC;
  final double size;
  final bool hudMode;

  const CoolantGaugeWidget({
    super.key,
    required this.tempC,
    this.size = 210,
    this.hudMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final val = (tempC ?? 40.0).clamp(40.0, 120.0);
    final Color statusColor;
    final String statusText;
    if (tempC == null) {
      statusColor = CivicTheme.textMuted;
      statusText = 'NO SIGNAL';
    } else if (tempC! > 98) {
      statusColor = CivicTheme.typeRRed;
      statusText = 'OVERHEAT';
    } else if (tempC! > 95) {
      statusColor = CivicTheme.amberWarn;
      statusText = 'WARM HIGH';
    } else if (tempC! >= 85) {
      statusColor = CivicTheme.emeraldHealthy;
      statusText = 'OPTIMAL';
    } else {
      statusColor = CivicTheme.civicBlue;
      statusText = 'WARMING';
    }

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RadialGaugePainter(
            value: val,
            minValue: 40,
            maxValue: 120,
            redlineValue: 98,
            majorSteps: 8,
            hudMode: hudMode,
            isTemperature: true,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'COOLANT',
                  style: CivicTheme.labelEn(
                    size: size * 0.064,
                    color: CivicTheme.textSecondary,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tempC == null ? '--' : '${tempC!.toStringAsFixed(0)}°',
                  style: CivicTheme.gaugeOrbitron(
                    size: size * 0.17,
                    color: statusColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  statusText,
                  style: CivicTheme.labelEn(
                    size: size * 0.056,
                    color: statusColor,
                    letterSpacing: 1.0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RadialGaugePainter extends CustomPainter {
  final double value;
  final double minValue;
  final double maxValue;
  final double redlineValue;
  final int majorSteps;
  final bool hudMode;
  final bool isTemperature;

  const _RadialGaugePainter({
    required this.value,
    required this.minValue,
    required this.maxValue,
    required this.redlineValue,
    required this.majorSteps,
    required this.hudMode,
    required this.isTemperature,
  });

  static const double _startAngle = 135 * math.pi / 180;
  static const double _sweepAngle = 270 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 14;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final strokeW = size.width * 0.065;

    // Subtle matte backing ring
    final innerRing = Paint()
      ..color = hudMode ? Colors.black : CivicTheme.cardSlate
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius - strokeW * 0.5, innerRing);

    final borderPaint = Paint()
      ..color = CivicTheme.cardBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, radius + strokeW * 0.58, borderPaint);

    // Track arc
    final trackPaint = Paint()
      ..color = const Color(0xFF1A202C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, _startAngle, _sweepAngle, false, trackPaint);

    // Redline background zone
    final redStartRatio = (redlineValue - minValue) / (maxValue - minValue);
    final redZonePaint = Paint()
      ..color = CivicTheme.typeRRed.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;
    canvas.drawArc(
      rect,
      _startAngle + _sweepAngle * redStartRatio,
      _sweepAngle * (1.0 - redStartRatio),
      false,
      redZonePaint,
    );

    // Active arc
    final ratio = ((value - minValue) / (maxValue - minValue)).clamp(0.0, 1.0);
    if (ratio > 0.005) {
      final Color activeColor;
      if (value >= redlineValue) {
        activeColor = CivicTheme.typeRRed;
      } else if (isTemperature && value >= 85 && value <= 95) {
        activeColor = CivicTheme.emeraldHealthy;
      } else if (isTemperature && value > 95) {
        activeColor = CivicTheme.amberWarn;
      } else {
        activeColor = CivicTheme.civicBlue;
      }

      final activePaint = Paint()
        ..shader = SweepGradient(
          startAngle: _startAngle,
          endAngle: _startAngle + _sweepAngle,
          colors: value >= redlineValue
              ? [CivicTheme.civicDeepBlue, CivicTheme.typeRRed]
              : [CivicTheme.civicDeepBlue, activeColor],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(rect, _startAngle, _sweepAngle * ratio, false, activePaint);
    }

    // Tick marks (lightweight vector lines)
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    final totalMinor = majorSteps * 2;
    for (int i = 0; i <= totalMinor; i++) {
      final t = i / totalMinor;
      final angle = _startAngle + _sweepAngle * t;
      final isMajor = i % 2 == 0;
      final isRedTick = t >= redStartRatio;

      final outerR = radius + strokeW * 0.42;
      final innerR = outerR - (isMajor ? strokeW * 0.95 : strokeW * 0.55);

      tickPaint
        ..color = isRedTick
            ? CivicTheme.typeRRed
            : (isMajor
                ? CivicTheme.textPrimary.withValues(alpha: 0.75)
                : CivicTheme.textSecondary.withValues(alpha: 0.4))
        ..strokeWidth = isMajor ? 2.0 : 1.0;

      canvas.drawLine(
        Offset(center.dx + outerR * math.cos(angle),
            center.dy + outerR * math.sin(angle)),
        Offset(center.dx + innerR * math.cos(angle),
            center.dy + innerR * math.sin(angle)),
        tickPaint,
      );
    }

    // Crisp needle indicator tip on active arc edge
    final tipAngle = _startAngle + _sweepAngle * ratio;
    final tipOuter = radius + strokeW * 0.52;
    final tipInner = radius - strokeW * 0.58;
    final needlePaint = Paint()
      ..color = value >= redlineValue
          ? CivicTheme.typeRRed
          : CivicTheme.textPrimary
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx + tipInner * math.cos(tipAngle),
          center.dy + tipInner * math.sin(tipAngle)),
      Offset(center.dx + tipOuter * math.cos(tipAngle),
          center.dy + tipOuter * math.sin(tipAngle)),
      needlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RadialGaugePainter oldDelegate) {
    return (oldDelegate.value - value).abs() > 0.25 ||
        oldDelegate.hudMode != hudMode;
  }
}

/// Compact circular Health Score ring (0–100%) inside [RepaintBoundary].
class HealthScoreRing extends StatelessWidget {
  final int score;
  final double size;

  const HealthScoreRing({
    super.key,
    required this.score,
    this.size = 116,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = score.clamp(0, 100);
    final Color color = clamped >= 85
        ? CivicTheme.emeraldHealthy
        : clamped >= 65
            ? CivicTheme.amberWarn
            : CivicTheme.typeRRed;

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ScoreRingPainter(score: clamped, color: color),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$clamped%',
                  style: CivicTheme.gaugeOrbitron(
                    size: size * 0.24,
                    color: color,
                  ),
                ),
                Text(
                  'HEALTH',
                  style: CivicTheme.labelEn(
                    size: size * 0.1,
                    color: CivicTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScoreRingPainter extends CustomPainter {
  final int score;
  final Color color;

  const _ScoreRingPainter({required this.score, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..color = const Color(0xFF1A202C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9;
    canvas.drawCircle(center, radius, track);

    final active = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      (score / 100.0) * 2 * math.pi,
      false,
      active,
    );
  }

  @override
  bool shouldRepaint(covariant _ScoreRingPainter oldDelegate) =>
      oldDelegate.score != score || oldDelegate.color != color;
}
