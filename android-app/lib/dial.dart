import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'diary.dart' show TimerFocus;
import 'ui.dart';

/// A dial of writing paper with marks drawn round its edge by hand: the
/// face of the practice timer and of the alarm clock. Turns run clockwise
/// from twelve o'clock, 0 to 1.
class DialFace extends StatelessWidget {
  const DialFace({
    required this.side,
    required this.child,
    this.arc = 0,
    this.arcColor,
    this.ringColor,
    this.handle,
    this.handleColor,
    this.numerals = const [],
    super.key,
  });

  final double side;
  final Widget child;

  /// How far the ink arc runs from twelve, in turns.
  final double arc;
  final Color? arcColor;

  /// A pale full ring under the arc (another hour still to go), if set.
  final Color? ringColor;

  /// Where the handle the dial is turned by sits, in turns; none if null.
  final double? handle;
  final Color? handleColor;

  /// Small handwritten labels round the inside of the track.
  final List<({double turns, String text})> numerals;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return SizedBox.square(
      dimension: side,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: dark ? colors.surfaceContainerLow : Kraft.manila,
          image: DecorationImage(
            image: const AssetImage('assets/grain.png'),
            repeat: ImageRepeat.repeat,
            colorFilter: ColorFilter.mode(
              dark ? const Color(0x99FFF0DC) : const Color(0x9946321E),
              BlendMode.srcIn,
            ),
          ),
          shape: SketchBorder(
            side: inkLine(colors),
            radius: side / 2,
            wobble: 1.6,
            seed: 37,
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
              offset: const Offset(1.5, 3),
              blurRadius: 4,
            ),
          ],
        ),
        child: CustomPaint(
          painter: _DialPainter(
            arc: arc,
            arcColor: arcColor ?? colors.accentInk,
            ringColor: ringColor,
            handle: handle,
            handleColor: handleColor ?? colors.accentInk,
            numerals: numerals,
            ink: colors.onSurface,
            pencil: colors.outline,
          ),
          // The dial's text is sized by the dial, not by the font setting.
          child: Center(child: MediaQuery.withNoTextScaling(child: child)),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.arc,
    required this.arcColor,
    required this.ringColor,
    required this.handle,
    required this.handleColor,
    required this.numerals,
    required this.ink,
    required this.pencil,
  });

  final double arc;
  final Color arcColor;
  final Color? ringColor;
  final double? handle;
  final Color handleColor;
  final List<({double turns, String text})> numerals;
  final Color ink;
  final Color pencil;

  /// Deterministic jitter in [-1, 1] so the hand-drawn marks stay put.
  static double _jitter(int i) {
    final h = ((i * 2654435761) ^ (i << 7)) & 0x7fffffff;
    return (h % 2001) / 1000 - 1;
  }

  static Offset _at(Offset c, double r, double turns) {
    final a = turns * 2 * math.pi - math.pi / 2;
    return c + Offset(math.cos(a), math.sin(a)) * r;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Twelve marks, each a little askew; every third one longer.
    for (var i = 0; i < 12; i++) {
      final t = i / 12 + _jitter(i) * 0.002;
      final outer = r * (0.88 + _jitter(i + 99) * 0.006);
      final inner = outer - r * (i % 3 == 0 ? 0.1 : 0.06);
      canvas.drawLine(
        _at(c, inner, t),
        _at(c, outer, t + _jitter(i + 7) * 0.0015),
        stroke
          ..color = ink.withValues(alpha: i % 3 == 0 ? 0.6 : 0.4)
          ..strokeWidth = r * (i % 3 == 0 ? 0.02 : 0.015),
      );
    }

    // A faint pencil track.
    final track = r * 0.7;
    canvas.drawCircle(
      c,
      track,
      stroke
        ..color = pencil.withValues(alpha: 0.28)
        ..strokeWidth = r * 0.012,
    );

    for (final numeral in numerals) {
      final painter = TextPainter(
        text: TextSpan(
          text: numeral.text,
          style: TextStyle(
            fontFamily: handFont,
            fontWeight: FontWeight.w700,
            fontSize: r * 0.1,
            height: 1,
            color: ink.withValues(alpha: 0.55),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = _at(c, track - r * 0.14, numeral.turns);
      painter.paint(canvas, at - painter.size.center(Offset.zero));
    }

    final ring = ringColor;
    if (ring != null) {
      canvas.drawCircle(
        c,
        track,
        stroke
          ..color = ring
          ..strokeWidth = r * 0.055,
      );
    }

    // The arc from twelve, inked with a slight tremor of the hand.
    if (arc > 0) {
      final path = Path();
      final steps = math.max(8, (arc * 120).round());
      for (var i = 0; i <= steps; i++) {
        final t = arc * i / steps;
        final p = _at(c, track + r * 0.008 * math.sin(t * 40), t);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = arcColor
          ..strokeWidth = r * 0.055,
      );
    }

    // The handle the dial is turned by: a small notch on the track.
    final handle = this.handle;
    if (handle != null) {
      final tip = _at(c, track + r * 0.05, handle);
      final a = _at(c, track + r * 0.13, handle - 0.012);
      final b = _at(c, track + r * 0.13, handle + 0.012);
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..close(),
        Paint()..color = handleColor,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.arc != arc ||
      old.arcColor != arcColor ||
      old.ringColor != ringColor ||
      old.handle != handle ||
      old.handleColor != handleColor ||
      old.numerals != numerals ||
      old.ink != ink ||
      old.pencil != pencil;
}

/// Makes the ring of a dial turnable. The middle (the time and its tap)
/// is left alone. Touches report where on the ring the finger landed;
/// moves report how far it went round since, past twelve and back.
class RingTurn extends StatefulWidget {
  const RingTurn({
    required this.child,
    required this.onStart,
    required this.onTurn,
    required this.onEnd,
    super.key,
  });

  final Widget child;

  /// The finger landed on the ring at these turns from twelve.
  final ValueChanged<double> onStart;

  /// The finger went round by this many turns (signed) since the last call.
  final ValueChanged<double> onTurn;
  final VoidCallback onEnd;

  @override
  State<RingTurn> createState() => _RingTurnState();
}

class _RingTurnState extends State<RingTurn> {
  bool _turning = false;
  double _last = 0;

  /// Where [global] lies on the face: turns clockwise from twelve o'clock
  /// and the distance from the centre in radii.
  ({double turns, double radius})? _locate(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final size = box.size;
    final local = box.globalToLocal(global) - size.center(Offset.zero);
    final turns = (math.atan2(local.dy, local.dx) / (2 * math.pi) + 0.25) % 1;
    return (turns: turns, radius: local.distance / (size.shortestSide / 2));
  }

  bool _onRing(Offset global) {
    final at = _locate(global);
    return at != null && at.radius >= 0.45 && at.radius <= 1.1;
  }

  void _start(DragStartDetails details) {
    final at = _locate(details.globalPosition);
    if (at == null || !_onRing(details.globalPosition)) return;
    _turning = true;
    _last = at.turns;
    widget.onStart(at.turns);
  }

  void _update(DragUpdateDetails details) {
    final at = _locate(details.globalPosition);
    if (!_turning || at == null) return;
    final delta = (at.turns - _last + 0.5) % 1 - 0.5;
    _last = at.turns;
    widget.onTurn(delta);
  }

  void _end() {
    if (!_turning) return;
    _turning = false;
    widget.onEnd();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      _RingDragRecognizer:
          GestureRecognizerFactoryWithHandlers<_RingDragRecognizer>(
            () => _RingDragRecognizer(onRing: _onRing),
            (drag) => drag
              ..onStart = _start
              ..onUpdate = _update
              ..onEnd = ((_) => _end())
              ..onCancel = _end,
          ),
    },
    child: widget.child,
  );
}

/// A pan that wins at once when it starts on the dial's ring, so turning the
/// dial is never taken for a scroll; elsewhere it waits like any pan.
class _RingDragRecognizer extends PanGestureRecognizer {
  _RingDragRecognizer({required this.onRing});

  final bool Function(Offset global) onRing;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (onRing(event.position)) resolve(GestureDisposition.accepted);
  }
}

/// A time such as 23:17 with one part in full ink and the other pencilled
/// in lighter ([TimerFocus.minutes]: the part before the last colon leads).
/// Tapping it swaps which part leads; [swapLabel] says so to a screen
/// reader. With no [focus] both parts are inked in full.
class FocusedTime extends StatelessWidget {
  const FocusedTime({
    required this.text,
    required this.focus,
    required this.onTap,
    required this.style,
    this.swapLabel,
    super.key,
  });

  final String text;
  final TimerFocus? focus;
  final VoidCallback? onTap;
  final TextStyle style;
  final String? swapLabel;

  @override
  Widget build(BuildContext context) {
    final focus = this.focus;
    final style = this.style;
    // Caveat's digits sit right of and below the middle of their box.
    final shift = Offset(-0.115 * style.fontSize!, -0.07 * style.fontSize!);
    if (focus == null) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Transform.translate(
          offset: shift,
          child: Text(text, style: style),
        ),
      );
    }
    final split = text.lastIndexOf(':');
    final first = focus == TimerFocus.minutes;
    // "23" + ":17" when the first part leads, "23:" + "17" otherwise.
    final head = text.substring(0, first ? split : split + 1);
    final tail = text.substring(first ? split : split + 1);
    final faint = style.copyWith(
      color: style.color!.withValues(alpha: style.color!.a * 0.35),
    );
    return Semantics(
      button: true,
      label: swapLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Transform.translate(
            offset: shift,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: head, style: first ? style : faint),
                  TextSpan(text: tail, style: first ? faint : style),
                ],
              ),
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}
