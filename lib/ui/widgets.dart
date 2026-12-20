// Small shared pieces: CSS-like sizing helpers, colours and entry animations.
import 'dart:math' as math;

import 'package:flutter/material.dart';

const String uiFont = 'Fredoka';

const Color navy = Color.fromRGBO(22, 30, 52, 0.86);
const Color navySolid = Color(0xFF1b2540);
const Color ring = Color.fromRGBO(170, 190, 225, 0.55);
const Color violet = Color(0xFF8a3ffc);
const Color cyan = Color(0xFF38bdf8);
const Color gold = Color(0xFFfacc15);
const Color textColor = Color(0xFFf8fafc);

/// Container-query units of the game frame (#app): cqw, cqh, cqmin.
class Cq {
  final double w;
  final double h;
  const Cq(this.w, this.h);
  double get cqmin => math.min(w, h) / 100;
  double get cqw => w / 100;
  double get cqh => h / 100;

  /// clamp(lo, cqmin * k, hi)
  double m(double lo, double k, double hi) => (cqmin * k).clamp(lo, hi);
  double hq(double lo, double k, double hi) => (cqh * k).clamp(lo, hi);
}

TextStyle ui(double size, {FontWeight weight = FontWeight.w500, Color color = textColor, double height = 1.2, double? spacing}) =>
    TextStyle(
      fontFamily: uiFont,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: spacing,
      decoration: TextDecoration.none,
    );

/// CSS `pop-in`: opacity 0→1 and scale 0.9→1, with an optional delay.
/// `star` uses the star-pop curve instead (scale 0 → 1.2 → 1).
class PopIn extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final bool star;
  /// Big panels skip the fade: an animated Opacity re-composites the whole
  /// panel offscreen every frame, which costs frames on phones.
  final bool fade;
  const PopIn({super.key, required this.child, this.duration = const Duration(milliseconds: 280), this.delay = Duration.zero, this.star = false, this.fade = true});

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final v = Curves.easeOut.transform(_c.value);
        double scale, opacity;
        if (widget.star) {
          // 0% scale 0 / 70% scale 1.2 opacity 1 / 100% scale 1
          if (v < 0.7) {
            scale = 1.2 * v / 0.7;
            opacity = v / 0.7;
          } else {
            scale = 1.2 - 0.2 * (v - 0.7) / 0.3;
            opacity = 1;
          }
        } else {
          scale = 0.9 + 0.1 * v;
          opacity = v;
        }
        final scaled = Transform.scale(scale: scale, child: child);
        return widget.fade ? Opacity(opacity: opacity.clamp(0.0, 1.0), child: scaled) : scaled;
      },
    );
  }
}

/// A circle / pill decoration with the game's look.
BoxDecoration pillDeco({Color bg = navy, Color border = ring, double width = 2}) => BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: border, width: width),
    );

/// `filter: grayscale(k)` as a colour matrix.
ColorFilter grayscale(double k) {
  final a = 1 - k;
  return ColorFilter.matrix(<double>[
    0.2126 + 0.7874 * a, 0.7152 - 0.7152 * a, 0.0722 - 0.0722 * a, 0, 0,
    0.2126 - 0.2126 * a, 0.7152 + 0.2848 * a, 0.0722 - 0.0722 * a, 0, 0,
    0.2126 - 0.2126 * a, 0.7152 - 0.7152 * a, 0.0722 + 0.9278 * a, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}
