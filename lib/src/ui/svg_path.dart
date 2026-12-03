import 'dart:ui';

/// Builds a [Path] from SVG path data, the same syntax Android vector drawables
/// use for `android:pathData`. Supports every command (M L H V C S Q T A Z, in
/// absolute and relative forms) and implicit repeats.
///
/// Throws a [FormatException] for data it can't read.
Path parseSvgPath(String data) {
  final tokens = _tokenRe.allMatches(data).map((m) => m[0]!).toList(growable: false);
  final path = Path();
  var i = 0;
  String? command;
  var current = Offset.zero;
  var start = Offset.zero;
  // Control points of the previous curve, for the smooth S and T commands.
  Offset? lastCubic;
  Offset? lastQuad;

  bool isCommand(String t) => _commands.contains(t);

  double number() {
    if (i >= tokens.length || isCommand(tokens[i])) {
      throw FormatException('Expected a number in path data', data);
    }
    return double.parse(tokens[i++]);
  }

  bool flag() => number() != 0;

  while (i < tokens.length) {
    if (isCommand(tokens[i])) {
      command = tokens[i++];
    } else if (command == null) {
      throw FormatException('Path data must start with a command', data);
    } else if (command == 'Z' || command == 'z') {
      throw FormatException('Numbers after a close command', data);
    } else if (command == 'M') {
      // Extra pairs after a move are lines.
      command = 'L';
    } else if (command == 'm') {
      command = 'l';
    }

    final cmd = command;
    final relative = cmd == cmd.toLowerCase();
    Offset point(double x, double y) => relative ? current + Offset(x, y) : Offset(x, y);

    switch (cmd.toUpperCase()) {
      case 'M':
        current = point(number(), number());
        start = current;
        path.moveTo(current.dx, current.dy);
        lastCubic = lastQuad = null;
      case 'L':
        current = point(number(), number());
        path.lineTo(current.dx, current.dy);
        lastCubic = lastQuad = null;
      case 'H':
        final x = number();
        current = Offset(relative ? current.dx + x : x, current.dy);
        path.lineTo(current.dx, current.dy);
        lastCubic = lastQuad = null;
      case 'V':
        final y = number();
        current = Offset(current.dx, relative ? current.dy + y : y);
        path.lineTo(current.dx, current.dy);
        lastCubic = lastQuad = null;
      case 'C':
        final c1 = point(number(), number());
        final c2 = point(number(), number());
        final end = point(number(), number());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastCubic = c2;
        lastQuad = null;
        current = end;
      case 'S':
        final c1 = lastCubic == null ? current : current * 2 - lastCubic;
        final c2 = point(number(), number());
        final end = point(number(), number());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastCubic = c2;
        lastQuad = null;
        current = end;
      case 'Q':
        final c = point(number(), number());
        final end = point(number(), number());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastQuad = c;
        lastCubic = null;
        current = end;
      case 'T':
        final c = lastQuad == null ? current : current * 2 - lastQuad;
        final end = point(number(), number());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastQuad = c;
        lastCubic = null;
        current = end;
      case 'A':
        final rx = number();
        final ry = number();
        final rotation = number();
        final largeArc = flag();
        final sweep = flag();
        final end = point(number(), number());
        // In SVG's y-down coordinates, a positive sweep is clockwise.
        path.arcToPoint(
          end,
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: largeArc,
          clockwise: sweep,
        );
        lastCubic = lastQuad = null;
        current = end;
      case 'Z':
        path.close();
        current = start;
        lastCubic = lastQuad = null;
      default:
        throw FormatException('Unknown path command $cmd', data);
    }
  }
  return path;
}

const Set<String> _commands = {
  'M', 'm', 'L', 'l', 'H', 'h', 'V', 'v', 'C', 'c', 'S', 's', 'Q', 'q', 'T', 't', 'A', 'a', 'Z', 'z',
};

final RegExp _tokenRe = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?');
