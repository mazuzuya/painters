// A small HTML-canvas-2D-style wrapper over Flutter's Canvas, so the renderer
// reads like the original: save/restore with globalAlpha, composite mode,
// line dash, and a current path that lives outside the saved state.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

class _State {
  double globalAlpha = 1;
  ui.BlendMode blend = ui.BlendMode.srcOver;
  Object fillStyle = const ui.Color(0xFF000000); // Color or Shader
  Object strokeStyle = const ui.Color(0xFF000000);
  double lineWidth = 1;
  List<double> lineDash = const [];
  double lineDashOffset = 0;
  ui.StrokeCap lineCap = ui.StrokeCap.butt;
  ui.StrokeJoin lineJoin = ui.StrokeJoin.miter;
  ui.ColorFilter? imageFilter;

  _State copy() => _State()
    ..globalAlpha = globalAlpha
    ..blend = blend
    ..fillStyle = fillStyle
    ..strokeStyle = strokeStyle
    ..lineWidth = lineWidth
    ..lineDash = lineDash
    ..lineDashOffset = lineDashOffset
    ..lineCap = lineCap
    ..lineJoin = lineJoin
    ..imageFilter = imageFilter;
}

class Ctx {
  final ui.Canvas canvas;
  _State _s = _State();
  final List<_State> _stack = [];
  ui.Path _path = ui.Path();

  Ctx(this.canvas);

  // ---- state ----
  double get globalAlpha => _s.globalAlpha;
  set globalAlpha(double v) => _s.globalAlpha = v.clamp(0.0, 1.0);
  set lighter(bool on) => _s.blend = on ? ui.BlendMode.plus : ui.BlendMode.srcOver;
  set fillStyle(Object v) => _s.fillStyle = v;
  set strokeStyle(Object v) => _s.strokeStyle = v;
  set lineWidth(double v) => _s.lineWidth = v;
  void setLineDash(List<double> d) => _s.lineDash = d;
  set lineDashOffset(double v) => _s.lineDashOffset = v;
  set lineCap(ui.StrokeCap v) => _s.lineCap = v;
  set lineJoin(ui.StrokeJoin v) => _s.lineJoin = v;

  /// Colour filter applied to images drawn while set (used for the desaturated world).
  set imageFilter(ui.ColorFilter? f) => _s.imageFilter = f;

  void save() {
    _stack.add(_s.copy());
    canvas.save();
  }

  void restore() {
    if (_stack.isEmpty) return;
    _s = _stack.removeLast();
    canvas.restore();
  }

  void transform(double a, double b, double c, double d, double e, double f) {
    canvas.transform(Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1]));
  }

  void translate(double x, double y) => canvas.translate(x, y);
  void scale(double x, double y) => canvas.scale(x, y);

  // ---- path ----
  void beginPath() => _path = ui.Path();
  void moveTo(double x, double y) => _path.moveTo(x, y);
  void lineTo(double x, double y) => _path.lineTo(x, y);
  void closePath() => _path.close();
  void bezierCurveTo(double a, double b, double c, double d, double e, double f) => _path.cubicTo(a, b, c, d, e, f);
  void quadraticCurveTo(double a, double b, double c, double d) => _path.quadraticBezierTo(a, b, c, d);

  void arc(double x, double y, double r, double a0, double a1) {
    final sweep = a1 - a0;
    final rect = ui.Rect.fromCircle(center: ui.Offset(x, y), radius: r.abs());
    if (sweep.abs() >= math.pi * 2 - 1e-6) {
      _path.addOval(rect);
    } else {
      _path.arcTo(rect, a0, sweep, false);
    }
  }

  void ellipse(double x, double y, double rx, double ry, double rot, double a0, double a1) {
    final rect = ui.Rect.fromCenter(center: ui.Offset(x, y), width: rx.abs() * 2, height: ry.abs() * 2);
    if ((a1 - a0).abs() >= math.pi * 2 - 1e-6) {
      _path.addOval(rect);
    } else {
      _path.arcTo(rect, a0, a1 - a0, false);
    }
  }

  // ---- paint ----
  ui.Paint _paint(Object style) {
    final p = ui.Paint()
      ..isAntiAlias = true
      ..blendMode = _s.blend;
    if (style is ui.Color) {
      p.color = style.withValues(alpha: style.a * _s.globalAlpha);
    } else if (style is ui.Shader) {
      p.shader = style;
      p.color = ui.Color.fromRGBO(0, 0, 0, _s.globalAlpha);
    }
    return p;
  }

  void fill() => canvas.drawPath(_path, _paint(_s.fillStyle));

  void stroke() {
    final p = _paint(_s.strokeStyle)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = _s.lineWidth
      ..strokeCap = _s.lineCap
      ..strokeJoin = _s.lineJoin;
    final path = _s.lineDash.isEmpty ? _path : _dash(_path, _s.lineDash, _s.lineDashOffset);
    canvas.drawPath(path, p);
  }

  void clip() => canvas.clipPath(_path);

  /// The current path cut into dashes (for caching outlines that never move).
  ui.Path dashed(List<double> pattern, double offset) => _dash(_path, pattern, offset);

  /// Stroke an already-built path with the current stroke style (no dashing).
  void strokePath(ui.Path path) {
    final p = _paint(_s.strokeStyle)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = _s.lineWidth
      ..strokeCap = _s.lineCap
      ..strokeJoin = _s.lineJoin;
    canvas.drawPath(path, p);
  }

  void fillRect(double x, double y, double w, double h) =>
      canvas.drawRect(ui.Rect.fromLTWH(x, y, w, h), _paint(_s.fillStyle));

  /// drawImage(img, sx, sy, sw, sh, dx, dy, dw, dh)
  void drawImage(ui.Image img, double sx, double sy, double sw, double sh, double dx, double dy, double dw, double dh) {
    final p = ui.Paint()
      ..isAntiAlias = true
      ..filterQuality = ui.FilterQuality.medium
      ..blendMode = _s.blend
      ..color = ui.Color.fromRGBO(255, 255, 255, _s.globalAlpha);
    if (_s.imageFilter != null) p.colorFilter = _s.imageFilter;
    final k = imageScale[img] ?? 1.0;
    canvas.drawImageRect(img, ui.Rect.fromLTWH(sx * k, sy * k, sw * k, sh * k), ui.Rect.fromLTWH(dx, dy, dw, dh), p);
  }

  /// drawImage(img, dx, dy, dw, dh) – the whole image.
  void drawWholeImage(ui.Image img, double dx, double dy, double dw, double dh) =>
      drawImage(img, 0, 0, img.width / (imageScale[img] ?? 1.0), img.height / (imageScale[img] ?? 1.0), dx, dy, dw, dh);

  static ui.Path _dash(ui.Path source, List<double> pattern, double offset) {
    final total = pattern.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return source;
    final out = ui.Path();
    for (final m in source.computeMetrics()) {
      // Position within the pattern at distance 0.
      var phase = offset % total;
      if (phase < 0) phase += total;
      var idx = 0;
      while (phase >= pattern[idx]) {
        phase -= pattern[idx];
        idx = (idx + 1) % pattern.length;
      }
      var d = 0.0;
      var remaining = pattern[idx] - phase;
      while (d < m.length) {
        final end = math.min(m.length, d + remaining);
        if (idx.isEven) out.addPath(m.extractPath(d, end), ui.Offset.zero);
        d = end;
        idx = (idx + 1) % pattern.length;
        remaining = pattern[idx];
      }
    }
    return out;
  }
}

/// Decode scale of images loaded below their source size (sprite sheets are
/// decoded at reduced resolution to save GPU memory). Frame rects stay in
/// source pixels; drawing multiplies them by this factor.
final Expando<double> imageScale = Expando<double>('imageScale');
