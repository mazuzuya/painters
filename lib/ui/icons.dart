// Icons: crops from the generated UI atlas, and the stroke icons the
// original drew as inline SVG (24×24 viewBox, round 2.4px strokes).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../game/canvas2d.dart';
import '../game/sprites.dart';

/// One frame of an atlas sheet, contained and centred in a square box.
class AtlasIcon extends StatelessWidget {
  final Sprites? sprites;
  final String sheet;
  final String name;
  final double? size;
  const AtlasIcon(this.sprites, this.name, {super.key, this.sheet = 'UI_ICONS', this.size});

  @override
  Widget build(BuildContext context) {
    final a = sprites?.atlas(sheet, name);
    final child = CustomPaint(painter: _AtlasPainter(a), size: Size.infinite);
    if (size != null) return SizedBox(width: size, height: size, child: child);
    return SizedBox.expand(child: child);
  }
}

class _AtlasPainter extends CustomPainter {
  final AtlasEntry? a;
  _AtlasPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final e = a;
    if (e == null) return;
    final crop = e.frame.crop;
    final s = math.min(size.width, size.height) / math.max(crop.width, crop.height);
    final w = crop.width * s, h = crop.height * s;
    final k = imageScale[e.img] ?? 1.0;
    canvas.drawImageRect(
      e.img,
      Rect.fromLTRB(crop.left * k, crop.top * k, crop.right * k, crop.bottom * k),
      Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_AtlasPainter old) => old.a != a;
}

enum Svg { pause, eye, close, music, sound, restart, map, lock }

class SvgIcon extends StatelessWidget {
  final Svg icon;
  final double size;
  final Color color;
  const SvgIcon(this.icon, {super.key, this.size = 22, this.color = Colors.white});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SvgPainter(icon, color));
}

class _SvgPainter extends CustomPainter {
  final Svg icon;
  final Color color;
  _SvgPainter(this.icon, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path();
    switch (icon) {
      case Svg.pause:
        path
          ..moveTo(8, 5)
          ..lineTo(8, 19)
          ..moveTo(16, 5)
          ..lineTo(16, 19);
        break;
      case Svg.eye:
        path
          ..moveTo(2, 12)
          ..cubicTo(2, 12, 5.6, 5.5, 12, 5.5)
          ..cubicTo(18.4, 5.5, 22, 12, 22, 12)
          ..cubicTo(22, 12, 18.4, 18.5, 12, 18.5)
          ..cubicTo(5.6, 18.5, 2, 12, 2, 12)
          ..close()
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 3));
        break;
      case Svg.close:
        path
          ..moveTo(6, 6)
          ..lineTo(18, 18)
          ..moveTo(18, 6)
          ..lineTo(6, 18);
        break;
      case Svg.music:
        path
          ..moveTo(9, 18)
          ..lineTo(9, 6)
          ..lineTo(19, 4)
          ..lineTo(19, 16)
          ..addOval(Rect.fromCircle(center: const Offset(6.5, 18), radius: 2.5))
          ..addOval(Rect.fromCircle(center: const Offset(16.5, 16), radius: 2.5));
        break;
      case Svg.sound:
        path
          ..moveTo(4, 9)
          ..lineTo(8, 9)
          ..lineTo(13, 5)
          ..lineTo(13, 19)
          ..lineTo(8, 15)
          ..lineTo(4, 15)
          ..close()
          ..moveTo(16.5, 8.5)
          ..arcToPoint(const Offset(16.5, 15.5), radius: const Radius.circular(5))
          ..moveTo(19, 6)
          ..arcToPoint(const Offset(19, 18), radius: const Radius.circular(8.5));
        break;
      case Svg.restart:
        path
          ..moveTo(4, 12)
          ..arcToPoint(const Offset(12, 4), radius: const Radius.circular(8), largeArc: true, clockwise: false)
          ..lineTo(8, 4)
          ..moveTo(6, 1)
          ..lineTo(6, 7)
          ..lineTo(12, 7);
        break;
      case Svg.map:
        path
          ..moveTo(3, 6)
          ..lineTo(9, 4)
          ..lineTo(15, 6)
          ..lineTo(21, 4)
          ..lineTo(21, 18)
          ..lineTo(15, 20)
          ..lineTo(9, 18)
          ..lineTo(3, 20)
          ..close()
          ..moveTo(9, 4)
          ..lineTo(9, 18)
          ..moveTo(15, 6)
          ..lineTo(15, 20);
        break;
      case Svg.lock:
        path
          ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(5, 11, 14, 10), const Radius.circular(2)))
          ..moveTo(8, 11)
          ..lineTo(8, 8)
          ..arcToPoint(const Offset(16, 8), radius: const Radius.circular(4))
          ..lineTo(16, 11);
        break;
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_SvgPainter old) => old.icon != icon || old.color != color;
}

/// Raw ui.Image painted like CSS `background-size: cover`.
class CoverImage extends StatelessWidget {
  final ui.Image? image;
  const CoverImage(this.image, {super.key});

  @override
  Widget build(BuildContext context) => SizedBox.expand(child: CustomPaint(painter: _CoverPainter(image)));
}

class _CoverPainter extends CustomPainter {
  final ui.Image? image;
  _CoverPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img == null) return;
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    final s = math.max(size.width / iw, size.height / ih);
    final w = iw * s, h = ih * s;
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, iw, ih),
        Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h), Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.image != image;
}
