import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../model/timer_preset.dart';
import '../util/format.dart';

/// One round of a sequence drawn as a bar. Each step is a segment as wide as
/// its share of the round; a dot marks a step that chimes as it starts, and
/// thin ticks mark the chimes that ring while a step runs.
class ScheduleStrip extends StatelessWidget {
  const ScheduleStrip({super.key, required this.preset, this.height = 28, this.showLabels = true});

  final TimerPreset preset;
  final double height;

  /// Writes each step's name inside its segment when it fits.
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = [
      (scheme.primaryContainer, scheme.onPrimaryContainer),
      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      (scheme.secondaryContainer, scheme.onSecondaryContainer),
    ];
    return Semantics(
      label: scheduleDescription(preset),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _StripPainter(
            preset: preset,
            palette: palette,
            labelStyle: showLabels
                ? theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600)
                : null,
            textDirection: Directionality.of(context),
          ),
        ),
      ),
    );
  }
}

/// What the strip shows, read out by screen readers.
String scheduleDescription(TimerPreset p) {
  final steps = [
    for (final (i, s) in p.steps.indexed)
      '${s.displayLabel}, ${formatSpan(s.duration)}, '
          '${_startsWithSound(p, i) ? 'starts with ${s.sound.label}' : 'starts silently'}'
          '${s.repeats && s.repeatCount > 0 ? ', rings every ${formatSpan(s.repeatEvery)}' : ''}',
  ];
  return 'Each round: ${steps.join('. ')}.';
}

/// Whether step [i] has a sound of its own when it starts. (The very first
/// start is silent unless the timer chimes when started, but every later round
/// plays it, so the strip shows it either way.)
bool _startsWithSound(TimerPreset p, int i) => !p.steps[i].sound.isSilent;

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.preset,
    required this.palette,
    required this.labelStyle,
    required this.textDirection,
  });

  final TimerPreset preset;
  final List<(Color, Color)> palette;
  final TextStyle? labelStyle;
  final TextDirection textDirection;

  static const double _gap = 3;
  static const double _minSegment = 8;

  /// Segment widths: proportional to step length, but never too thin to see.
  List<double> _widths(double available) {
    final total = preset.cycle.inMilliseconds;
    final n = preset.steps.length;
    if (total <= 0) return List.filled(n, available / n);
    final raw = [for (final s in preset.steps) s.duration.inMilliseconds / total * available];
    final small = raw.where((w) => w < _minSegment).length;
    final bigTotal = raw.where((w) => w >= _minSegment).fold(0.0, (a, b) => a + b);
    final spare = available - small * _minSegment;
    if (bigTotal <= 0 || spare <= 0) return List.filled(n, available / n);
    return [for (final w in raw) w < _minSegment ? _minSegment : w / bigTotal * spare];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final steps = preset.steps;
    if (steps.isEmpty) return;
    final available = size.width - _gap * (steps.length - 1);
    if (available <= 0) return;
    final widths = _widths(available);
    final radius = Radius.circular(math.min(size.height / 2, 8));
    final isRtl = textDirection == TextDirection.rtl;

    var x = 0.0;
    for (final (i, step) in steps.indexed) {
      final w = widths[i];
      final left = isRtl ? size.width - x - w : x;
      final rect = Rect.fromLTWH(left, 0, w, size.height);
      final (fill, ink) = palette[i % palette.length];
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), Paint()..color = fill);

      // A dot where the step's own sound plays.
      final dot = math.min(size.height * 0.16, 3.5);
      final hasDot = _startsWithSound(preset, i) && w > dot * 4;
      final dotCenter = Offset(isRtl ? rect.right - dot - 3 : rect.left + dot + 3, size.height / 2);
      if (hasDot) canvas.drawCircle(dotCenter, dot, Paint()..color = ink);

      // The step name, when it fits. Ticks stay clear of it and of the dot;
      // in a step that rings, the name may cover at most half of them.
      final count = step.repeatCount;
      var label = _layoutLabel(step.displayLabel, rect, ink);
      if (label != null && count > 0 && label.width + 8 > w / 2) label = null;
      final labelRect = label == null
          ? null
          : Rect.fromCenter(center: rect.center, width: label.width + 8, height: label.height);
      label?.paint(canvas, labelRect!.topLeft + const Offset(4, 0));

      // Ticks for the chimes that ring while the step runs.
      if (count > 0) {
        final spacing = step.repeatEvery.inMilliseconds / step.duration.inMilliseconds * w;
        final every = math.max(1, (3 / spacing).ceil());
        final tick = Paint()
          ..color = ink.withValues(alpha: 0.7)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round;
        final top = size.height * 0.28;
        final bottom = size.height * 0.72;
        for (var j = every; j <= count; j += every) {
          final dx = j * spacing;
          final tx = isRtl ? rect.right - dx : rect.left + dx;
          if (hasDot && (tx - dotCenter.dx).abs() < dot + 2.5) continue;
          if (labelRect != null && tx > labelRect.left && tx < labelRect.right) continue;
          canvas.drawLine(Offset(tx, top), Offset(tx, bottom), tick);
        }
      }

      x += w + _gap;
    }
  }

  /// Lays out the step name for its segment, or returns null when names are
  /// off or this one doesn't fit.
  TextPainter? _layoutLabel(String text, Rect rect, Color ink) {
    final style = labelStyle;
    if (style == null || rect.height < 18) return null;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(color: ink)),
      textDirection: textDirection,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(0, rect.width - 28));
    if (painter.width < 24 || painter.didExceedMaxLines) return null;
    return painter;
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.preset != preset ||
      old.labelStyle != labelStyle ||
      old.textDirection != textDirection ||
      !_samePalette(old.palette, palette);

  static bool _samePalette(List<(Color, Color)> a, List<(Color, Color)> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
