import 'dart:io';
import 'dart:ui';

import 'package:belltide/src/ui/brand_mark.dart';
import 'package:belltide/src/ui/svg_path.dart';
import 'package:flutter_test/flutter_test.dart';

const String _res = 'android/app/src/main/res';

/// Every `android:pathData` value in a vector drawable.
Set<String> _pathData(String file) => RegExp(r'android:pathData="([^"]+)"')
    .allMatches(File('$_res/$file').readAsStringSync())
    .map((m) => m[1]!)
    .toSet();

/// Points along the outline a path draws.
Iterable<Offset> points(String data) sync* {
  for (final metric in parseSvgPath(data).computeMetrics()) {
    const samples = 2000;
    for (var i = 0; i <= samples; i++) {
      yield metric.getTangentForOffset(metric.length * i / samples)!.position;
    }
  }
}

/// The bounds of what a path draws. (Path.getBounds may include curve control
/// points, which lie outside the drawn line.)
Rect drawn(String data) =>
    points(data).map((p) => Rect.fromPoints(p, p)).reduce((a, b) => a.expandToInclude(b));

void expectRect(Rect actual, Rect expected) {
  const tolerance = 0.05;
  expect(actual.left, closeTo(expected.left, tolerance), reason: 'left of $actual');
  expect(actual.top, closeTo(expected.top, tolerance), reason: 'top of $actual');
  expect(actual.right, closeTo(expected.right, tolerance), reason: 'right of $actual');
  expect(actual.bottom, closeTo(expected.bottom, tolerance), reason: 'bottom of $actual');
}

void main() {
  group('the in-app logo matches the launcher icon', () {
    final shapes = [
      BrandPaths.bell,
      BrandPaths.top,
      BrandPaths.water,
      BrandPaths.knob,
      BrandPaths.clapper,
      ...BrandPaths.innerRipples,
      ...BrandPaths.outerRipples,
    ];

    test('foreground', () {
      expect(_pathData('drawable/ic_launcher_foreground.xml'), {...shapes, BrandPaths.shine});
    });

    test('themed icon', () {
      expect(_pathData('drawable/ic_launcher_monochrome.xml'), shapes.toSet());
    });

    test('status bar icon', () {
      expect(
        _pathData('drawable/ic_stat_belltide.xml'),
        {BrandPaths.bell, BrandPaths.top, BrandPaths.water, BrandPaths.knob, BrandPaths.clapper},
      );
    });

    test('everything stays inside the adaptive icon safe zone', () {
      // A 66-unit circle in the middle of the 108-unit canvas. Ripples are
      // strokes 3 units wide, so they need half that much more room.
      const center = Offset(54, 54);
      for (final data in [BrandPaths.bell, BrandPaths.knob, BrandPaths.clapper]) {
        for (final point in points(data)) {
          expect((point - center).distance, lessThanOrEqualTo(33), reason: data);
        }
      }
      for (final data in [...BrandPaths.innerRipples, ...BrandPaths.outerRipples]) {
        for (final point in points(data)) {
          expect((point - center).distance + 1.5, lessThanOrEqualTo(33), reason: data);
        }
      }
    });
  });

  group('parseSvgPath', () {
    test('absolute and relative lines, with implicit repeats', () {
      expectRect(drawn('M0,0L10,0 10,10Z'), const Rect.fromLTRB(0, 0, 10, 10));
      expectRect(drawn('m5,5 l10,0 0,10 h-10 v-10z'), const Rect.fromLTRB(5, 5, 15, 15));
      // Pairs after a move are lines.
      expectRect(drawn('M0 0 20 0 20 5'), const Rect.fromLTRB(0, 0, 20, 5));
      expectRect(drawn('M0,0h108v108h-108z'), const Rect.fromLTRB(0, 0, 108, 108));
    });

    test('arcs draw the circles the icon uses', () {
      expectRect(drawn(BrandPaths.knob), const Rect.fromLTRB(50.6, 26.6, 57.4, 33.4));
      const circle = 'M54,22a30,30 0,1 1,0 60a30,30 0,1 1,0 -60z';
      expectRect(drawn(circle), const Rect.fromLTRB(24, 22, 84, 82));
      expect(parseSvgPath(circle).contains(const Offset(54, 52)), isTrue);
    });

    test('a ripple arc bulges away from the bell', () {
      // Centered on (54, 50) with radius 21.5, so its middle is up and to the left.
      final b = drawn(BrandPaths.innerRipples.first);
      expect(b.left, lessThan(33.44));
      expect(b.top, closeTo(35.34, 0.05));
    });

    test('curves, including smooth ones that reflect the last control point', () {
      final q = drawn('M0,10Q10,0 20,10T40,10');
      expect(q.top, closeTo(5, 0.05));
      expect(q.bottom, closeTo(15, 0.05));
      final c = drawn('M0,0C0,10 10,10 10,0S20,-10 20,0');
      expect(c.bottom, closeTo(7.5, 0.05));
      expect(c.top, closeTo(-7.5, 0.05));
    });

    test('numbers can run together the way exporters write them', () {
      expectRect(drawn('M1.5.5L-1-1'), const Rect.fromLTRB(-1, -1, 1.5, 0.5));
      expectRect(drawn('M1e1,0L2E1,1e1'), const Rect.fromLTRB(10, 0, 20, 10));
    });

    test('rejects data it cannot read', () {
      expect(() => parseSvgPath('10,10'), throwsFormatException);
      expect(() => parseSvgPath('M10'), throwsFormatException);
      expect(() => parseSvgPath('M0,0Z 5,5'), throwsFormatException);
    });
  });
}
