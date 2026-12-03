import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'svg_path.dart';

/// The shapes of the Belltide logo on the launcher icon's 108-unit canvas: a
/// bell with the tide rising into it, and sound ripples on either side.
///
/// These are the exact path strings in
/// android/app/src/main/res/drawable/ic_launcher_foreground.xml, so the mark in
/// the app matches the one on the home screen. test/brand_mark_test.dart fails
/// if the two drift apart.
abstract final class BrandPaths {
  static const String bell =
      'M54,33.5C45.2,33.5 40,40.2 40,49L40,58.6C40,63.4 37.9,66.4 34,68.8'
      'L34,72L74,72L74,68.8C70.1,66.4 68,63.4 68,58.6L68,49C68,40.2 62.8,33.5 54,33.5Z';

  /// The part of the bell above the tide line.
  static const String top =
      'M24,59.15Q30,54.95 36,59.15Q42,63.35 48,59.15Q54,54.95 60,59.15Q66,63.35 72,59.15'
      'Q78,54.95 84,59.15L84,20L24,20Z';

  /// The part below it. The gap between the two is the wave.
  static const String water =
      'M24,61.85Q30,57.65 36,61.85Q42,66.05 48,61.85Q54,57.65 60,61.85Q66,66.05 72,61.85'
      'Q78,57.65 84,61.85L84,90L24,90Z';

  static const String knob = 'M54,26.6a3.4,3.4 0,1 1,0 6.8a3.4,3.4 0,1 1,0 -6.8Z';
  static const String clapper = 'M54,73.7a3.5,3.5 0,1 1,0 7a3.5,3.5 0,1 1,0 -7Z';
  static const String shine = 'M44.6,47.5C44.8,43.2 46.9,40.1 50.2,38.6';

  static const List<String> innerRipples = [
    'M33.44,43.71A21.5,21.5 0 0,1 38.28,35.34',
    'M69.72,35.34A21.5,21.5 0 0,1 74.56,43.71',
  ];
  static const List<String> outerRipples = [
    'M27.69,40.42A28,28 0 0,1 32.55,32',
    'M75.45,32A28,28 0 0,1 80.31,40.42',
  ];
}

/// The colors of the launcher icon.
abstract final class BrandColors {
  static const List<Color> ocean = [Color(0xFF0B1B38), Color(0xFF0D3F5C), Color(0xFF0E7A7C)];
  static const List<double> oceanStops = [0, 0.55, 1];
  static const Color glow = Color(0xFF5EE6D6);
  static const List<Color> gold = [Color(0xFFFFF4D8), Color(0xFFF6B84B)];
  static const List<Color> sea = [Color(0xFF7CF2E0), Color(0xFF1AA6A6)];
  static const Color ripple = Color(0xFF7FE7D8);
}

/// The Belltide logo on a rounded ocean tile, drawn from the launcher icon's paths.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: BrandMarkPainter()),
      ),
    );
  }
}

class BrandMarkPainter extends CustomPainter {
  const BrandMarkPainter();

  /// The square of the 108-unit canvas that the tile shows: the logo with a
  /// little ocean around it.
  static const Offset cropOrigin = Offset(24, 23);
  static const double cropSize = 60;

  static final Path _bell = parseSvgPath(BrandPaths.bell);
  static final Path _top = parseSvgPath(BrandPaths.top);
  static final Path _water = parseSvgPath(BrandPaths.water);
  static final Path _knob = parseSvgPath(BrandPaths.knob);
  static final Path _clapper = parseSvgPath(BrandPaths.clapper);
  static final Path _shine = parseSvgPath(BrandPaths.shine);
  static final List<Path> _inner = BrandPaths.innerRipples.map(parseSvgPath).toList(growable: false);
  static final List<Path> _outer = BrandPaths.outerRipples.map(parseSvgPath).toList(growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final tile = RRect.fromRectAndRadius(Offset.zero & Size.square(side), Radius.circular(side * 0.28));
    canvas.save();
    canvas.clipRRect(tile);
    canvas.scale(side / cropSize);
    canvas.translate(-cropOrigin.dx, -cropOrigin.dy);

    // Ocean and the glow behind the bell.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 108, 108),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          const Offset(108, 108),
          BrandColors.ocean,
          BrandColors.oceanStops,
        ),
    );
    canvas.drawCircle(
      const Offset(54, 52),
      30,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(54, 52), 30, [
          BrandColors.glow.withValues(alpha: 0.35),
          BrandColors.glow.withValues(alpha: 0),
        ]),
    );

    final ripple = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = BrandColors.ripple;
    for (final p in _inner) {
      canvas.drawPath(p, ripple);
    }
    ripple.color = BrandColors.ripple.withValues(alpha: 0.55);
    for (final p in _outer) {
      canvas.drawPath(p, ripple);
    }

    final gold = Paint()..shader = ui.Gradient.linear(const Offset(0, 26), const Offset(0, 60), BrandColors.gold);
    final sea = Paint()..shader = ui.Gradient.linear(const Offset(0, 60), const Offset(0, 82), BrandColors.sea);
    canvas.save();
    canvas.clipPath(_bell);
    canvas.drawPath(_top, gold);
    canvas.drawPath(_water, sea);
    canvas.restore();
    canvas.drawPath(_knob, gold);
    canvas.drawPath(_clapper, sea);
    canvas.drawPath(
      _shine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xBFFFFFFF),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(BrandMarkPainter oldDelegate) => false;
}
