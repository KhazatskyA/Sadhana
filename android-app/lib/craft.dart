import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The "kraft paper" look: hand-drawn borders, doodle icons and paper.

/// Hand-drawn doodle icons: SVG ink outlines, tinted with the icon colour.
enum Doodle {
  alarm,
  asanas,
  bell,
  book,
  box,
  calendar,
  check,
  checklist,
  chevron,
  diya,
  hands,
  hourglass,
  kaoshikii,
  laugh,
  lotus,
  moon,
  more,
  music,
  pencil,
  restore,
  route,
  running,
  speech,
  sprout,
  star,
  sun,
  sunrise,
  swim,
  tally,
  tandava,
  trash;

  String get asset => 'assets/doodles/$name.svg';
}

/// A doodle drawn like an [Icon]: takes its size and colour from [IconTheme].
class DoodleIcon extends StatelessWidget {
  const DoodleIcon(this.doodle, {this.size, this.color, this.label, super.key});

  final Doodle doodle;
  final double? size;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final tint = color ?? theme.color ?? const Color(0xFF000000);
    return SvgPicture.asset(
      doodle.asset,
      width: side,
      height: side,
      semanticsLabel: label,
      excludeFromSemantics: label == null,
      colorFilter: ColorFilter.mode(
        tint.withValues(alpha: tint.a * (theme.opacity ?? 1)),
        BlendMode.srcIn,
      ),
    );
  }
}

/// Kraft paper behind every page.
class Paper extends StatelessWidget {
  const Paper({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        image: DecorationImage(
          // The dark sheet carries the same fibres as the kraft one,
          // transferred onto brown cardboard.
          image: AssetImage(
            dark ? 'assets/paper_dark.jpg' : 'assets/paper.jpg',
          ),
          repeat: ImageRepeat.repeat,
          scale: 1.6,
          opacity: 0.9,
        ),
      ),
      child: child,
    );
  }
}

/// Wraps each page of the app in [Paper], so pages stay opaque during
/// transitions while their background is a texture.
class PaperPageTransitionsBuilder extends PageTransitionsBuilder {
  const PaperPageTransitionsBuilder();

  static const _inner = ZoomPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    Paper(child: child),
  );
}

/// A rounded rectangle traced by hand: its edge wobbles a little, the same
/// way every time for the same size.
class SketchBorder extends OutlinedBorder {
  const SketchBorder({
    super.side,
    this.radius = 14,
    this.wobble = 1.4,
    this.seed = 0,
  });

  final double radius;
  final double wobble;
  final int seed;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  SketchBorder copyWith({BorderSide? side}) => SketchBorder(
    side: side ?? this.side,
    radius: radius,
    wobble: wobble,
    seed: seed,
  );

  @override
  ShapeBorder scale(double t) => SketchBorder(
    side: side.scale(t),
    radius: radius * t,
    wobble: wobble * t,
    seed: seed,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is SketchBorder ? _lerp(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is SketchBorder ? _lerp(this, b, t) : super.lerpTo(b, t);

  static SketchBorder _lerp(SketchBorder a, SketchBorder b, double t) =>
      SketchBorder(
        side: BorderSide.lerp(a.side, b.side, t),
        radius: a.radius + (b.radius - a.radius) * t,
        wobble: a.wobble + (b.wobble - a.wobble) * t,
        seed: t < 0.5 ? a.seed : b.seed,
      );

  Path _path(Rect rect, {double extra = 0}) {
    final r = math.min(radius, rect.shortestSide / 2);
    final base = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
    if (wobble <= 0 || rect.isEmpty) return base;
    final metric = base.computeMetrics().first;
    final length = metric.length;
    final steps = math.max(24, (length / 7).round());
    // Periodic noise so the outline closes without a seam.
    final s = (seed + rect.width.round() * 7 + rect.height.round() * 13) % 97;
    final p1 = s * 0.37, p2 = s * 1.13, p3 = s * 0.71;
    final k1 = 2 + s % 3, k2 = 5 + s % 4;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final d = length * i / steps;
      final tangent = metric.getTangentForOffset(d % length)!;
      final u = d / length * 2 * math.pi;
      final n =
          wobble *
              (0.55 * math.sin(k1 * u + p1) +
                  0.3 * math.sin(k2 * u + p2) +
                  0.15 * math.sin(11 * u + p3)) +
          extra;
      final normal = Offset(tangent.vector.dy, -tangent.vector.dx);
      final point = tangent.position + normal * n;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    final paint = Paint()
      ..color = side.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = side.width
      ..strokeJoin = StrokeJoin.round;
    // Trace the very edge the fill and clip use, just inside it, so the
    // line never wanders off the card and fades against the page.
    canvas.drawPath(_path(rect, extra: -side.width / 2), paint);
  }

  @override
  bool operator ==(Object other) =>
      other is SketchBorder &&
      other.side == side &&
      other.radius == radius &&
      other.wobble == wobble &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(side, radius, wobble, seed);
}

/// The border of a text field: a hand-traced box with the label floating
/// inside it (not cut into the outline, which looks broken on filled fields).
class InkInputBorder extends InputBorder {
  const InkInputBorder({super.borderSide, this.radius = 12, this.seed = 0});

  final double radius;
  final int seed;

  @override
  bool get isOutline => false;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  InkInputBorder copyWith({BorderSide? borderSide}) => InkInputBorder(
    borderSide: borderSide ?? this.borderSide,
    radius: radius,
    seed: seed,
  );

  @override
  ShapeBorder scale(double t) => InkInputBorder(
    borderSide: borderSide.scale(t),
    radius: radius * t,
    seed: seed,
  );

  SketchBorder get _sketch =>
      SketchBorder(side: borderSide, radius: radius, wobble: 1.1, seed: seed);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _sketch.getInnerPath(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _sketch.getOuterPath(rect);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) => _sketch.paint(canvas, rect);

  @override
  bool operator ==(Object other) =>
      other is InkInputBorder &&
      other.borderSide == borderSide &&
      other.radius == radius &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(borderSide, radius, seed);
}

/// A text link underlined by hand: a slightly curved pen stroke under the
/// words. Terracotta on kraft; on the dark sheet white words over a
/// terracotta line.
class InkLink extends StatelessWidget {
  const InkLink(
    this.text, {
    required this.onPressed,
    this.leading,
    this.style,
    super.key,
  });
  final String text;
  final VoidCallback? onPressed;

  /// An icon before the words; the underline stays under the words only.
  final Widget? leading;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: dark ? colors.onSurface : colors.primary,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading case final leading?) ...[
            leading,
            const SizedBox(width: 8),
          ],
          Flexible(
            child: CustomPaint(
              foregroundPainter: _UnderlinePainter(colors.accentInk),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(text, style: style),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnderlinePainter extends CustomPainter {
  _UnderlinePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, y = size.height - 1.5;
    final path = Path()
      ..moveTo(0, y - 0.6)
      ..cubicTo(w * 0.28, y + 1.4, w * 0.62, y - 2.2, w, y - 0.2);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_UnderlinePainter old) => old.color != color;
}

/// A note torn from tinted paper and laid on the page: slightly turned,
/// with paper grain, a frayed edge and a soft shadow.
class PaperNote extends StatelessWidget {
  const PaperNote({
    required this.child,
    required this.color,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final Widget child;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return Transform.rotate(
      angle: -0.012,
      child: Container(
        padding: padding,
        decoration: ShapeDecoration(
          color: color,
          // Paper grain: fibres and specks from the kraft scan, as a
          // mask tinted brown on kraft and cream on the dark sheet.
          image: DecorationImage(
            image: const AssetImage('assets/grain.png'),
            repeat: ImageRepeat.repeat,
            colorFilter: ColorFilter.mode(
              dark ? const Color(0xFFFFF0DC) : const Color(0x9946321E),
              BlendMode.srcIn,
            ),
          ),
          shape: DeckleBorder(
            rim: dark ? const Color(0x33FFF0DC) : const Color(0x8CFFFBF0),
            seed: 31,
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.35 : 0.14),
              offset: const Offset(1.5, 2.5),
              blurRadius: 3,
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// A strip of paper torn at the edges, with its grain showing: pale paper
/// on kraft, cardboard on the dark sheet. Used for small tappable labels.
class KraftStrip extends StatelessWidget {
  const KraftStrip({
    required this.child,
    this.onTap,
    this.angle = 0,
    this.seed = 0,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double angle;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Transform.rotate(
      angle: angle,
      child: Material(
        // On kraft the same tone as the outlined buttons below it.
        color: dark ? const Color(0xFF3B3024) : Kraft.button,
        shape: DeckleBorder(
          rim: dark ? const Color(0x22FFF0DC) : const Color(0x66FFF6E2),
          depth: 1.4,
          seed: seed,
        ),
        clipBehavior: Clip.antiAlias,
        elevation: 1,
        shadowColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.2),
        child: Ink(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: const AssetImage('assets/grain.png'),
              repeat: ImageRepeat.repeat,
              colorFilter: ColorFilter.mode(
                dark ? const Color(0x99FFF0DC) : const Color(0x6646321E),
                BlendMode.srcIn,
              ),
            ),
          ),
          child: InkWell(onTap: onTap, child: child),
        ),
      ),
    );
  }
}

/// The edge of torn paper: every side frays a little, the bottom most,
/// with a pale rim of fibres along the tear. The same each time for a size.
class DeckleBorder extends OutlinedBorder {
  const DeckleBorder({this.rim, this.depth = 1.8, this.seed = 0});

  final Color? rim;
  final double depth;
  final int seed;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  DeckleBorder copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) =>
      DeckleBorder(rim: rim, depth: depth * t, seed: seed);

  /// Deterministic noise in [-1, 1].
  double _noise(int i) {
    var h = (i * 374761393 + seed * 668265263) & 0x7fffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
    return (h % 2001) / 1000.0 - 1;
  }

  Path _path(Rect r) {
    final path = Path();
    var k = 0;
    // Walks one side, pushing points inwards by a frayed amount.
    void side(Offset from, Offset to, Offset inward, double tear) {
      final length = (to - from).distance;
      final steps = math.max(2, (length / 3.2).round());
      for (var i = 0; i < steps; i++) {
        final t = i / steps;
        final p = Offset.lerp(from, to, t)!;
        final n = _noise(k++);
        final slow = math.sin(t * math.pi * 3 + seed) * 0.5 + 0.5;
        final d =
            depth * tear * (0.35 + 0.65 * (n * 0.5 + 0.5)) * (0.6 + slow * 0.8);
        final q = p + inward * d;
        if (k == 1) {
          path.moveTo(q.dx, q.dy);
        } else {
          path.lineTo(q.dx, q.dy);
        }
      }
    }

    side(r.topLeft, r.topRight, const Offset(0, 1), 0.8);
    side(r.topRight, r.bottomRight, const Offset(-1, 0), 0.7);
    side(r.bottomRight, r.bottomLeft, const Offset(0, -1), 1.6);
    side(r.bottomLeft, r.topLeft, const Offset(1, 0), 0.7);
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final color = rim;
    if (color == null) return;
    // Light fibres where the paper was torn.
    canvas.save();
    final path = _path(rect);
    canvas.clipPath(path);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool operator ==(Object other) =>
      other is DeckleBorder &&
      other.rim == rim &&
      other.depth == depth &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(rim, depth, seed);
}

/// A short upright pencil stroke that separates figures.
class SketchTick extends StatelessWidget {
  const SketchTick({this.height = 32, this.color, super.key});
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(4, height),
    painter: _TickPainter(
      color ?? Theme.of(context).colorScheme.outlineVariant,
    ),
  );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2, h = size.height;
    final path = Path()
      ..moveTo(x + 0.6, 1)
      ..cubicTo(x - 1.2, h * 0.35, x + 1.2, h * 0.65, x - 0.4, h - 1);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.color != color;
}

/// A hand-drawn rule across the page, like a pencil line.
class SketchDivider extends StatelessWidget {
  const SketchDivider({this.indent = 0, this.endIndent = 0, super.key});
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: indent, end: endIndent),
    child: CustomPaint(
      size: const Size(double.infinity, 3),
      painter: _LinePainter(Theme.of(context).colorScheme.outlineVariant),
    ),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(0, 1.5);
    final w = size.width;
    for (var x = 0.0; x <= w; x += 8) {
      final u = x / math.max(w, 1) * 2 * math.pi;
      path.lineTo(x, 1.5 + 0.7 * math.sin(3 * u + 1) + 0.3 * math.sin(9 * u));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.color != color;
}

/// Terracotta for text, icons and lines. On the dark sheet the brand
/// terracotta is too dim to read, so a lighter step of the same hue is used.
extension AccentInk on ColorScheme {
  Color get accentInk =>
      brightness == Brightness.dark ? Kraft.terracottaInk : primary;
}

/// The day's kraft palette.
abstract final class Kraft {
  // Light: kraft paper, cream note cards, brown ink, terracotta and olive.
  static const paper = Color(0xFFE6D3B3);
  static const card = Color(0xFFFBF4E4);
  static const manila = Color(0xFFFCF0CC);

  /// An outlined button on kraft, as it reads on screen.
  static const button = Color(0xFFEEDFC6);
  static const cardDeep = Color(0xFFF3E7CF);
  static const ink = Color(0xFF3B2C20);
  static const inkSoft = Color(0xFF544130);
  static const pencil = Color(0xFFB59C7C);
  static const terracotta = Color(0xFFA34B26);
  static const terracottaPale = Color(0xFFF3D5BF);
  static const olive = Color(0xFF5F6B34);
  static const olivePale = Color(0xFFE2E2BC);
  static const indigo = Color(0xFF3A4C78);
  static const indigoPale = Color(0xFFD9DEEE);

  // Dark: brown cardboard by lamplight, cream chalk.
  static const paperDark = Color(0xFF231C15);
  static const cardDark = Color(0xFF30271E);
  static const cardDeepDark = Color(0xFF3A3025);
  static const inkDark = Color(0xFFF1E5CF);
  static const inkSoftDark = Color(0xFFC9B79C);
  static const pencilDark = Color(0xFF6E5D48);
  static const terracottaDark = Color(0xFFEA9C72);
  static const terracottaInk = Color(0xFFCC6A3D);
  static const terracottaDeep = Color(0xFF6B3018);
  static const oliveDark = Color(0xFFC3CC8E);
  static const oliveDeep = Color(0xFF434A23);
  static const indigoDark = Color(0xFFB4C1E8);
  static const indigoDeep = Color(0xFF2B3757);
}
