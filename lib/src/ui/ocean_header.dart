import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brand_mark.dart';

/// The home screen's app bar: the logo's ocean gradient with a wave for its
/// bottom edge, the mark, the app name and a status line.
class OceanHeader extends StatelessWidget implements PreferredSizeWidget {
  const OceanHeader({super.key, required this.title, required this.subtitle, this.actions = const []});

  final String title;
  final String subtitle;
  final List<Widget> actions;

  /// How far the wave dips below the header's content.
  static const double waveDepth = 14;
  static const double _contentHeight = 72;

  @override
  Size get preferredSize => const Size.fromHeight(_contentHeight + waveDepth);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status bar icons on the dark ocean, in both themes.
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: ClipPath(
        clipper: const WaveEdgeClipper(depth: waveDepth),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: BrandColors.ocean,
              stops: BrandColors.oceanStops,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.only(top: top, bottom: waveDepth),
            child: SizedBox(
              height: _contentHeight,
              child: IconTheme.merge(
                data: const IconThemeData(color: Colors.white),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    const BrandMark(size: 42),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Text(
                              subtitle,
                              key: ValueKey(subtitle),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: BrandColors.ripple.withValues(alpha: 0.9),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...actions,
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clips a box so its bottom edge is a gentle wave, [depth] deep.
class WaveEdgeClipper extends CustomClipper<Path> {
  const WaveEdgeClipper({required this.depth});

  final double depth;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final mid = h - depth / 2;
    // Three half-waves across the width; a quadratic control point `depth`
    // away from the midline swings the edge by depth / 2 each way.
    const halves = 3;
    final step = w / halves;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, mid);
    for (var i = 0; i < halves; i++) {
      final x = w - i * step;
      final controlY = i.isEven ? mid + depth : mid - depth;
      path.quadraticBezierTo(x - step / 2, controlY, x - step, mid);
    }
    return path..close();
  }

  @override
  bool shouldReclip(WaveEdgeClipper oldClipper) => oldClipper.depth != depth;
}
