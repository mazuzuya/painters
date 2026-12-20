// Canvas renderer: sky, isometric stone blocks, the Memory layer, ink, props,
// characters, The Blank and effects. Reads state; never changes it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'blank.dart';
import 'board.dart';
import 'canvas2d.dart';
import 'chars.dart';
import 'game_state.dart';
import 'iso.dart';
import 'sprites.dart';

const double _sideSection = 384;
const double _pi = math.pi;

ui.Color _rgba(int r, int g, int b, double a) => ui.Color.fromRGBO(r, g, b, a.clamp(0.0, 1.0));
ui.Color _hex(int v) => ui.Color(0xFF000000 | v);

/// The "image set" the world is drawn with: colourless (filtered) or colour.
class WorldSet {
  final ui.ColorFilter? world; // sky, stone top, stone side
  final ui.ColorFilter? props;
  const WorldSet(this.world, this.props);
}

class Renderer {
  final Sprites sprites;
  View? view;
  ui.Rect rect = const ui.Rect.fromLTWH(0, 0, 1, 1);
  double W = 0;
  double H = 0;
  WorldSet _gray = const WorldSet(null, null);
  final WorldSet _color = const WorldSet(null, null);
  double _amount = -1;
  final Map<String, double> _charRef = {};
  late Ctx ctx;

  // Performance: every settled stone block (sides, top, outline, empty
  // carving) is painted once into an image and reused each frame, instead of
  // re-clipping and re-texturing ~100 faces 60 times a second.
  final Map<String, (ui.Image, ui.Rect)> _blocks = {};
  String _blocksFor = '';
  // Dashed outlines that never move (Memory ghosts, Now-only tiles).
  final Map<String, ui.Path> _dashes = {};
  double dpr = 1;
  bool _lastBaked = false;

  Renderer(this.sprites);

  void setPlayRect(ui.Rect r) => rect = r;

  // Desaturated copies of the world art for the colourless Palette.
  void _ensureSets(double amount) {
    if ((_amount - amount).abs() < 0.01) return;
    _gray = amount > 0.01 ? WorldSet(desatFilter(amount), desatFilter(amount * 0.6)) : _color;
    _amount = amount;
    _clearBlocks();
  }

  void _clearBlocks() {
    for (final e in _blocks.values) {
      e.$1.dispose();
    }
    _blocks.clear();
    _dashes.clear();
  }

  /// Drop the caches when the board, the view or the pixel density changes.
  void _checkCaches(Board b) {
    final v = view!;
    final k = '${identityHashCode(b)}|${v.tw}|${v.ox}|${v.oy}|$dpr';
    if (k != _blocksFor) {
      _clearBlocks();
      _blocksFor = k;
    }
  }

  ui.Path _dashedDiamond(num x, num y, num z, double inset, List<double> pattern) {
    final key = '$x,$y,$z,$inset,$pattern';
    return _dashes[key] ??= () {
      _diamondPath(x, y, z, inset);
      return ctx.dashed(pattern, 0);
    }();
  }

  double _charScale(String id) {
    if (!_charRef.containsKey(id)) {
      final a = sprites.anim(id, 'idle');
      _charRef[id] = a != null ? a.maxH : 300;
    }
    return (view!.tw * 1.3) / _charRef[id]!;
  }

  ui.Image get _sky => sprites.images['SKY_BACKDROP']!;
  ui.Image get _top => sprites.images['STONE_TOP_TEX']!;
  ui.Image get _side => sprites.images['STONE_SIDE_TEX']!;
  ui.Image get _props => sprites.images['PROPS_ATLAS']!;
  ui.Image get _memTop => sprites.images['MEMORY_TOP_TEX']!;

  // ---------- tile-space helpers ----------
  void _tileTransform(num x, num y, num z) {
    final v = view!;
    final n = iso(v, x.toDouble(), y.toDouble(), z.toDouble());
    ctx.transform(v.tw / 2, v.th / 2, -v.tw / 2, v.th / 2, n.dx, n.dy);
  }

  void _diamondPath(num x, num y, num z, [double inset = 0]) {
    final v = view!;
    final a = iso(v, x + inset, y + inset, z.toDouble());
    final b = iso(v, x + 1 - inset, y + inset, z.toDouble());
    final c = iso(v, x + 1 - inset, y + 1 - inset, z.toDouble());
    final d = iso(v, x + inset, y + 1 - inset, z.toDouble());
    ctx.beginPath();
    ctx.moveTo(a.dx, a.dy);
    ctx.lineTo(b.dx, b.dy);
    ctx.lineTo(c.dx, c.dy);
    ctx.lineTo(d.dx, d.dy);
    ctx.closePath();
  }

  void _drawSideFace(WorldSet set, ui.Offset p0, ui.Offset p1, double height, double srcX, double shade) {
    if (height <= 0.5) return;
    final img = _side;
    final s = view!.tw / 2 / _sideSection;
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(p0.dx, p0.dy);
    ctx.lineTo(p1.dx, p1.dy);
    ctx.lineTo(p1.dx, p1.dy + height);
    ctx.lineTo(p0.dx, p0.dy + height);
    ctx.closePath();
    ctx.clip();
    ctx.save();
    ctx.transform((p1.dx - p0.dx) / _sideSection, (p1.dy - p0.dy) / _sideSection, 0, s, p0.dx, p0.dy);
    // The wall art fills 17%-93% of the texture's height; above it is blank.
    final srcY = img.height / (imageScale[img] ?? 1.0) * 0.17;
    final texH = img.height / (imageScale[img] ?? 1.0) * 0.76;
    final need = height / s;
    ctx.imageFilter = set.world;
    for (double v = 0; v < need; v += texH - 1) {
      ctx.drawImage(img, srcX, srcY, _sideSection, texH, 0, v, _sideSection, texH);
    }
    ctx.restore();
    ctx.fillStyle = _rgba(40, 28, 18, shade);
    ctx.fill();
    ctx.restore();
    ctx.strokeStyle = _rgba(70, 52, 38, 0.55);
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(p0.dx, p0.dy + height);
    ctx.lineTo(p1.dx, p1.dy + height);
    ctx.stroke();
  }

  bool _blockVisible(Board b, Cell c) {
    if (c.floor == 'stone') return c.blankT <= 0 && !(c.fade && b.memoryPhase);
    if (c.floor == 'lift') return c.rise > 0.02;
    if (c.floor == 'memory') return c.revealed;
    return false;
  }

  double _drawBlock(Board b, Cell c, WorldSet set, double t) {
    final v = view!;
    // a lift that has (all but) finished rising is drawn settled, so it can use the cache
    final lift = c.floor == 'lift' ? (c.rise > 0.995 ? 1.0 : c.rise) : 1.0;
    final z = c.floor == 'lift' ? c.z - (1 - lift) * 1.2 : c.z.toDouble();
    final memory = c.floor == 'memory';
    final alpha = c.floor == 'lift' ? math.min(1.0, lift * 1.4) : 1.0;
    ctx.save();
    ctx.globalAlpha = alpha;
    final depth = (z + 1.25) * v.zh;
    final w = iso(v, c.x.toDouble(), c.y + 1.0, z);
    final s = iso(v, c.x + 1.0, c.y + 1.0, z);
    final e = iso(v, c.x + 1.0, c.y.toDouble(), z);
    final left = cellAt(b, c.x, c.y + 1);
    final right = cellAt(b, c.x + 1, c.y);
    final hideL = left != null && _blockVisible(b, left) && left.floor != 'lift' && left.z >= z;
    final hideR = right != null && _blockVisible(b, right) && right.floor != 'lift' && right.z >= z;
    _lastBaked = !memory && alpha >= 1 && z == c.z;
    if (_lastBaked) {
      ctx.restore();
      final segs = c.carved ? _channelSegments(b, c) : null;
      final key = '${c.x},${c.y},${c.z},$hideL$hideR${c.fixed},${segs?.join()},${identical(set, _color) ? 'c' : 'g'}';
      final hit = _blocks[key] ??= _bakeBlock(b, c, set, z, hideL, hideR, segs);
      ctx.canvas.drawImageRect(hit.$1, ui.Rect.fromLTWH(0, 0, hit.$1.width.toDouble(), hit.$1.height.toDouble()), hit.$2,
          ui.Paint()..filterQuality = ui.FilterQuality.low);
      if (c.fade) _drawFadeOverlay(b, c, z, t);
      return z;
    }
    if (memory) {
      ctx.globalAlpha = 0.9;
      if (!hideL) _sketchFace(w, s, depth * 0.6);
      if (!hideR) _sketchFace(s, e, depth * 0.6);
    } else {
      final sx = ((c.x * 2 + c.y * 3) % 3) * _sideSection;
      if (!hideL) _drawSideFace(set, w, s, depth, sx, 0.12);
      if (!hideR) _drawSideFace(set, s, e, depth, (sx + _sideSection) % (_sideSection * 3), 0.3);
    }
    // top face
    ctx.save();
    _diamondPath(c.x, c.y, z);
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    if (memory) {
      ctx.imageFilter = null;
      ctx.drawWholeImage(_memTop, 0, 0, 1, 1);
    } else {
      ctx.imageFilter = set.world;
      ctx.drawWholeImage(_top, 0, 0, 1, 1);
    }
    ctx.restore();
    if (memory) {
      ctx.strokeStyle = _rgba(70, 110, 170, 0.6 + 0.3 * math.sin(t * 6));
      ctx.lineWidth = 1.5;
      ctx.setLineDash(const [4, 3]);
      _diamondPath(c.x, c.y, z);
      ctx.stroke();
      ctx.setLineDash(const []);
    } else {
      ctx.strokeStyle = _rgba(90, 68, 48, 0.5);
      ctx.lineWidth = 1;
      _diamondPath(c.x, c.y, z);
      ctx.stroke();
    }
    if (c.fixed) _drawVeins(c, z);
    if (c.fade) _drawFadeOverlay(b, c, z, t);
    ctx.restore();
    return z;
  }

  // A Now-only tile: pale and flickering just before the garden turns to Memory.
  void _drawFadeOverlay(Board b, Cell c, double z, double t) {
    final warn = b.memoryCycle > 0 && b.memoryCycle - b.cycleT < 1.5;
    ctx.save();
    _diamondPath(c.x, c.y, z, 0.03);
    ctx.fillStyle = _rgba(255, 250, 235, warn ? 0.25 + 0.25 * math.sin(t * 16).abs() : 0.22);
    ctx.fill();
    ctx.strokeStyle = _rgba(160, 120, 60, 0.8);
    ctx.lineWidth = 1.5;
    ctx.strokePath(_dashedDiamond(c.x, c.y, z, 0.03, const [5, 4]));
    ctx.restore();
  }

  /// Paint one settled block (and its empty carving) into an image at device resolution.
  (ui.Image, ui.Rect) _bakeBlock(Board b, Cell c, WorldSet set, double z, bool hideL, bool hideR, List<String>? segs) {
    final v = view!;
    final top = iso(v, c.x.toDouble(), c.y.toDouble(), z);
    final w = iso(v, c.x.toDouble(), c.y + 1.0, z);
    final s = iso(v, c.x + 1.0, c.y + 1.0, z);
    final e = iso(v, c.x + 1.0, c.y.toDouble(), z);
    final depth = (z + 1.25) * v.zh;
    final r = ui.Rect.fromLTRB(w.dx, top.dy, e.dx, s.dy + depth).inflate(3);
    final rect = ui.Rect.fromLTRB(r.left.floorToDouble(), r.top.floorToDouble(), r.right.ceilToDouble(), r.bottom.ceilToDouble());
    final rec = ui.PictureRecorder();
    final cv = ui.Canvas(rec);
    cv.scale(dpr);
    cv.translate(-rect.left, -rect.top);
    final saved = ctx;
    ctx = Ctx(cv);
    final sx = ((c.x * 2 + c.y * 3) % 3) * _sideSection;
    if (!hideL) _drawSideFace(set, w, s, depth, sx, 0.12);
    if (!hideR) _drawSideFace(set, s, e, depth, (sx + _sideSection) % (_sideSection * 3), 0.3);
    ctx.save();
    _diamondPath(c.x, c.y, z);
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    ctx.imageFilter = set.world;
    ctx.drawWholeImage(_top, 0, 0, 1, 1);
    ctx.restore();
    ctx.strokeStyle = _rgba(90, 68, 48, 0.5);
    ctx.lineWidth = 1;
    _diamondPath(c.x, c.y, z);
    ctx.stroke();
    if (c.fixed) _drawVeins(c, z);
    if (segs != null) {
      ctx.save();
      _diamondPath(c.x, c.y, z);
      ctx.clip();
      _tileTransform(c.x, c.y, z);
      _grooves(segs);
      ctx.restore();
    }
    ctx = saved;
    final pic = rec.endRecording();
    final img = pic.toImageSync((rect.width * dpr).ceil(), (rect.height * dpr).ceil());
    pic.dispose();
    return (img, rect);
  }

  void _grooves(List<String> segs) {
    ctx.lineCap = ui.StrokeCap.round;
    ctx.lineJoin = ui.StrokeJoin.round;
    _strokeChannel(segs, 0.4, _rgba(232, 212, 182, 0.55));
    _strokeChannel(segs, 0.34, _hex(0x6e5a47));
    _strokeChannel(segs, 0.27, _hex(0x58463a));
  }

  void _sketchFace(ui.Offset p0, ui.Offset p1, double h) {
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(p0.dx, p0.dy);
    ctx.lineTo(p1.dx, p1.dy);
    ctx.lineTo(p1.dx, p1.dy + h);
    ctx.lineTo(p0.dx, p0.dy + h);
    ctx.closePath();
    ctx.fillStyle = _rgba(243, 234, 216, 0.85);
    ctx.fill();
    ctx.clip();
    ctx.strokeStyle = _rgba(90, 90, 100, 0.35);
    ctx.lineWidth = 1;
    final minX = math.min(p0.dx, p1.dx);
    for (var i = -h; i < (p1.dx - p0.dx).abs() + h; i += 5) {
      ctx.beginPath();
      ctx.moveTo(minX + i, p0.dy - 10);
      ctx.lineTo(minX + i - h, p0.dy + h + 10);
      ctx.stroke();
    }
    ctx.restore();
    ctx.strokeStyle = _rgba(70, 110, 170, 0.6);
    ctx.setLineDash(const [4, 3]);
    ctx.beginPath();
    ctx.moveTo(p0.dx, p0.dy + h);
    ctx.lineTo(p1.dx, p1.dy + h);
    ctx.stroke();
    ctx.setLineDash(const []);
  }

  // A repaired Memory tile keeps violet veins of the ink that made it real.
  void _drawVeins(Cell c, double z) {
    ctx.save();
    _diamondPath(c.x, c.y, z);
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    ctx.lineCap = ui.StrokeCap.round;
    const paths = [
      [0.1, 0.5, 0.35, 0.42, 0.55, 0.6, 0.9, 0.48],
      [0.5, 0.1, 0.45, 0.35, 0.6, 0.55, 0.52, 0.9],
    ];
    for (final (w, col) in [(0.09, 0x2e1065), (0.055, 0x8b5cf6), (0.018, 0xe9d5ff)]) {
      ctx.strokeStyle = _hex(col);
      ctx.lineWidth = w;
      for (final p in paths) {
        ctx.beginPath();
        ctx.moveTo(p[0], p[1]);
        ctx.bezierCurveTo(p[2], p[3], p[4], p[5], p[6], p[7]);
        ctx.stroke();
      }
    }
    ctx.restore();
  }

  void _drawMemoryGhost(Cell c, double alpha, double t) {
    ctx.save();
    ctx.globalAlpha = alpha;
    _diamondPath(c.x, c.y, c.z);
    ctx.save();
    ctx.clip();
    _tileTransform(c.x, c.y, c.z);
    ctx.imageFilter = null;
    ctx.drawWholeImage(_memTop, 0, 0, 1, 1);
    ctx.restore();
    ctx.globalAlpha = math.min(1, alpha * 3);
    ctx.strokeStyle = _rgba(120, 150, 200, 0.5 + 0.25 * math.sin(t * 2 + c.x));
    ctx.lineWidth = 1.2;
    ctx.strokePath(_dashedDiamond(c.x, c.y, c.z, 0, const [3, 4]));
    ctx.restore();
  }

  // ---------- carvings and ink ----------
  bool _connected(Board b, Cell c, Cell? n) =>
      n != null && n.carved && (floorExists(b, n) || n.floor == 'lift') && (n.z - c.z).abs() <= 3;

  List<String> _channelSegments(Board b, Cell c) {
    final segs = <String>[];
    for (final k in dirKeys) {
      final n = cellAt(b, c.x + dirs[k]![0], c.y + dirs[k]![1]);
      if (_connected(b, c, n)) segs.add(k);
    }
    return segs;
  }

  static const Map<String, List<double>> _end = {
    'xp': [1, 0.5],
    'xn': [0, 0.5],
    'yp': [0.5, 1],
    'yn': [0.5, 0],
  };

  void _strokeChannel(List<String> segs, double width, ui.Color color) {
    ctx.strokeStyle = color;
    ctx.fillStyle = color;
    ctx.lineWidth = width;
    ctx.beginPath();
    for (final k in segs) {
      ctx.moveTo(0.5, 0.5);
      ctx.lineTo(_end[k]![0], _end[k]![1]);
    }
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(0.5, 0.5, width / 2, 0, _pi * 2);
    ctx.fill();
  }

  bool _drawChannel(Board b, Cell c, double z, double t, {bool baked = false}) {
    final inked = hasInk(c) || (c.ink > 0 && c.inkAge > -0.01);
    final wet = c.ink > 0 || c.ghostT > 0;
    final segs = (wet || !baked) ? _channelSegments(b, c) : const <String>[];
    if (wet || !baked) {
    ctx.save();
    _diamondPath(c.x, c.y, z);
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    ctx.lineCap = ui.StrokeCap.round;
    ctx.lineJoin = ui.StrokeJoin.round;
    if (!baked) _grooves(segs);
    if (wet) {
      final grow = ((c.inkAge + 0.15) / 0.2).clamp(0.0, 1.0);
      if (grow > 0 || c.ghostT > 0) {
        final g = c.ghostT > 0 ? 1.0 : grow;
        ctx.globalAlpha = c.ghostT > 0 ? 0.55 + 0.25 * math.sin(t * 10) : 1;
        final solid = c.ink >= 2;
        final flick = c.ink == 2 && c.inkT < 2 ? 0.5 + 0.5 * math.sin(t * 18) : 1.0;
        ctx.lighter = true;
        _strokeChannel(segs, 0.46 * g, _rgba(138, 63, 252, 0.25 * flick));
        ctx.lighter = false;
        _strokeChannel(segs, 0.27 * g, solid ? _hex(0x7c3aed) : _hex(0x5b21b6));
        _strokeChannel(segs, 0.2 * g, solid ? _hex(0xc4b5fd) : _hex(0x8b5cf6));
        // wet sheen travels along the ink; locked ink shows crystal glints
        ctx.save();
        ctx.lineWidth = 0.06 * g;
        ctx.strokeStyle = solid ? _rgba(255, 255, 255, 0.8 * flick) : _rgba(237, 233, 254, 0.75);
        if (!solid) {
          ctx.setLineDash(const [0.12, 0.22]);
          ctx.lineDashOffset = -t * 0.6;
        } else {
          ctx.setLineDash(const [0.05, 0.12]);
        }
        ctx.beginPath();
        for (final k in segs) {
          ctx.moveTo(0.47, 0.47);
          ctx.lineTo(_end[k]![0] - 0.03, _end[k]![1] - 0.03);
        }
        if (segs.isEmpty) ctx.arc(0.5, 0.5, 0.04, 0, _pi * 2);
        ctx.stroke();
        ctx.restore();
      }
    }
    ctx.restore();
    }
    if (c.plug && c.smudge) {
      final a = sprites.atlas(inkKey('creatures'), 'noda');
      final p = cellCenter(view!, c.x.toDouble(), c.y.toDouble(), z);
      if (a != null) drawCentered(ctx, a.img, a.frame, p.dx, p.dy - view!.th * 0.25 + math.sin(t * 3 + c.x) * 1.5, view!.tw * 0.62);
    } else if (c.plug) {
      final a = sprites.atlas('PROPS_ATLAS', 'old_ink');
      final p = cellCenter(view!, c.x.toDouble(), c.y.toDouble(), z);
      if (a != null) drawCentered(ctx, a.img, a.frame, p.dx, p.dy, view!.tw * 0.62);
    }
    return inked;
  }

  void _wavyLines(double t) {
    final off = (t * 0.5) % 0.4;
    ctx.beginPath();
    for (var k = -0.4; k < 1.4; k += 0.4) {
      ctx.moveTo(0.1, k + off);
      ctx.quadraticCurveTo(0.5, k + off - 0.12, 0.9, k + off);
    }
    ctx.stroke();
  }

  // Wet ribbon bridges over gaps and ink coats on Memory tiles.
  void _drawBridge(Cell c, double t) {
    final v = view!;
    final grow = ((c.inkAge + 0.15) / 0.25).clamp(0.0, 1.0);
    if (grow <= 0 && c.ghostT <= 0) return;
    final solid = c.ink >= 2;
    final z = c.z.toDouble();
    ctx.save();
    ctx.globalAlpha = c.ghostT > 0 ? 0.6 : grow;
    final inset = 0.08 + (1 - grow) * 0.3;
    final w = iso(v, c.x + inset, c.y + 1 - inset, z);
    final s = iso(v, c.x + 1 - inset, c.y + 1 - inset, z);
    final e = iso(v, c.x + 1 - inset, c.y + inset, z);
    final th = v.zh * (solid ? 0.35 : 0.18);
    ctx.fillStyle = solid ? _hex(0x6d28d9) : _hex(0x4c1d95);
    ctx.beginPath();
    ctx.moveTo(w.dx, w.dy);
    ctx.lineTo(s.dx, s.dy);
    ctx.lineTo(e.dx, e.dy);
    ctx.lineTo(e.dx, e.dy + th);
    ctx.lineTo(s.dx, s.dy + th);
    ctx.lineTo(w.dx, w.dy + th);
    ctx.closePath();
    ctx.fill();
    _diamondPath(c.x, c.y, z, inset);
    final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
    ctx.fillStyle = ui.Gradient.linear(
      ui.Offset(p.dx, p.dy - v.th / 2),
      ui.Offset(p.dx, p.dy + v.th / 2),
      solid ? [_hex(0xede9fe), _hex(0xa78bfa)] : [_hex(0xa78bfa), _hex(0x6d28d9)],
    );
    ctx.fill();
    ctx.strokeStyle = _hex(0x2e1065);
    ctx.lineWidth = 1.5;
    ctx.stroke();
    ctx.save();
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    ctx.lineWidth = 0.05;
    if (solid) {
      ctx.strokeStyle = _rgba(255, 255, 255, 0.7);
      ctx.beginPath();
      ctx.moveTo(0.2, 0.3);
      ctx.lineTo(0.5, 0.55);
      ctx.lineTo(0.8, 0.25);
      ctx.moveTo(0.5, 0.55);
      ctx.lineTo(0.55, 0.85);
      ctx.stroke();
      if (c.inkT < 2) {
        ctx.fillStyle = _rgba(255, 255, 255, 0.3 + 0.3 * math.sin(t * 18));
        ctx.fillRect(0, 0, 1, 1);
      }
    } else {
      ctx.strokeStyle = _rgba(237, 233, 254, 0.7);
      _wavyLines(t);
    }
    ctx.restore();
    ctx.restore();
  }

  void _drawMemoryCoat(Cell c, double z, double t) {
    final grow = ((c.inkAge + 0.15) / 0.25).clamp(0.0, 1.0);
    if (grow <= 0) return;
    ctx.save();
    _diamondPath(c.x, c.y, z, 0.06);
    ctx.fillStyle = _rgba(124, 58, 237, 0.55 * grow);
    ctx.fill();
    ctx.clip();
    _tileTransform(c.x, c.y, z);
    ctx.strokeStyle = _rgba(237, 233, 254, 0.7);
    ctx.lineWidth = 0.05;
    _wavyLines(t);
    ctx.restore();
  }

  // ---------- props ----------
  void _propUpright(String name, Cell c, double z, double height, WorldSet set, [double alpha = 1, double lift = 0]) {
    final a = sprites.atlas('PROPS_ATLAS', name);
    if (a == null) return;
    final crop = a.frame.crop;
    final s = height / crop.height;
    final p = cellCenter(view!, c.x.toDouble(), c.y.toDouble(), z);
    ctx.save();
    ctx.globalAlpha *= alpha;
    ctx.imageFilter = set.props;
    ctx.drawImage(_props, crop.left, crop.top, crop.width, crop.height, p.dx - (crop.width * s) / 2,
        p.dy + view!.th * 0.28 - crop.height * s - lift, crop.width * s, crop.height * s);
    ctx.restore();
  }

  void _propFlat(String name, Cell c, double z, double width, WorldSet set, [double dy = 0]) {
    final a = sprites.atlas('PROPS_ATLAS', name);
    if (a == null) return;
    final crop = a.frame.crop;
    final s = width / crop.width;
    final p = cellCenter(view!, c.x.toDouble(), c.y.toDouble(), z);
    ctx.save();
    ctx.imageFilter = set.props;
    ctx.drawImage(_props, crop.left, crop.top, crop.width, crop.height, p.dx - (crop.width * s) / 2,
        p.dy - (crop.height * s) / 2 + dy, crop.width * s, crop.height * s);
    ctx.restore();
  }

  (Anim, Frame)? _fxFrame(String name, double t) {
    final a = sprites.anim('fx', name);
    if (a == null) return null;
    return (a, a.frames[sprites.frameIndex(a, t)]);
  }

  void _drawProp(Board b, Cell c, double z, WorldSet set, double t) {
    final o = c.obj!;
    final v = view!;
    final tw = v.tw;
    switch (o.type) {
      case 'valve':
        if (o.on) {
          final fr = _fxFrame('valve_turn', math.min(o.t, 0.7));
          if (fr != null) {
            final crop = fr.$2.crop;
            final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
            drawAnchored(ctx, fr.$1.img, fr.$2, p.dx, p.dy + v.th * 0.28, (tw * 0.95) / crop.height);
            break;
          }
        }
        _propUpright('valve', c, z, tw * 0.95, set);
        break;
      case 'gear':
        if (o.on) {
          final fr = _fxFrame('gear_spin', o.t);
          final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
          if (fr != null) drawCentered(ctx, fr.$1.img, fr.$2, p.dx, p.dy - v.th * 0.05, tw * 0.92);
        } else {
          _propFlat('gear', c, z, tw * 0.86, set, -v.th * 0.05);
        }
        break;
      case 'pump':
      case 'core':
        final locked = o.type == 'core' && !b.flag('seals');
        _propUpright('pump', c, z, tw * (o.type == 'core' ? 1.15 : 1.0), set, locked ? 0.6 : 1);
        if (o.paid || (o.type == 'core' && b.flag('seals'))) {
          final fr = _fxFrame('memory_dust', t);
          final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
          if (fr != null) drawCentered(ctx, fr.$1.img, fr.$2, p.dx, p.dy - tw * 0.9, tw * 0.55);
        }
        break;
      case 'well':
        _propUpright('ink_well', c, z, tw * 0.62, set);
        break;
      case 'well-dry':
        final on = b.link(o.link);
        _propUpright(on ? 'ink_well' : 'ink_well_dry', c, z, tw * 0.62, on ? _color : set);
        break;
      case 'plate':
        _propFlat('plate', c, z, tw * 0.78, set, o.on ? 2 : 0);
        if (o.on) {
          ctx.save();
          _diamondPath(c.x, c.y, z, 0.2);
          ctx.fillStyle = _rgba(250, 204, 21, 0.25);
          ctx.fill();
          ctx.restore();
        }
        break;
      case 'gate':
        final open = b.link(o.link);
        _propUpright('gate', c, z, tw * 0.9, set, open ? 0.22 : 1, open ? -v.th * 0.6 : 0);
        break;
      case 'portal':
        final open = o.link == null || b.link(o.link);
        _propUpright(open ? 'portal' : 'portal_closed', c, z, tw * 1.2, set);
        if (open) {
          final fr = _fxFrame('portal_swirl', t);
          final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
          if (fr != null) {
            ctx.save();
            ctx.globalAlpha = 0.85;
            final crop = fr.$2.crop;
            final hgt = tw * 0.72;
            final s = hgt / crop.height;
            ctx.imageFilter = null;
            ctx.drawImage(fr.$1.img, crop.left, crop.top, crop.width, crop.height, p.dx - (crop.width * s) / 2,
                p.dy + v.th * 0.28 - tw * 1.2 * 0.08 - hgt, crop.width * s, hgt);
            ctx.restore();
          }
        }
        break;
      case 'rotor':
        _drawRotor(b, c, z, set, t);
        break;
      case 'seal':
        if (!sealShown(b, o)) break;
        _propFlat('seal', c, z, tw * 0.8, set);
        if (!o.on && sealLive(b, o) && b.sealPhase > 0) {
          final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
          ctx.save();
          ctx.strokeStyle = _rgba(250, 204, 21, 0.55 + 0.35 * math.sin(t * 5));
          ctx.lineWidth = 2;
          ctx.beginPath();
          ctx.ellipse(p.dx, p.dy, tw * 0.42, tw * 0.21, 0, 0, _pi * 2);
          ctx.stroke();
          ctx.restore();
        }
        if (o.on) {
          final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
          ctx.save();
          ctx.lighter = true;
          ctx.fillStyle = ui.Gradient.radial(p, tw * 0.6, [
            _rgba(167, 139, 250, 0.55 + 0.15 * math.sin(t * 3)),
            _rgba(167, 139, 250, 0),
          ]);
          ctx.beginPath();
          ctx.ellipse(p.dx, p.dy, tw * 0.6, tw * 0.3, 0, 0, _pi * 2);
          ctx.fill();
          ctx.restore();
          final fr = _fxFrame('lock_crystal', 9);
          if (fr != null) drawCentered(ctx, fr.$1.img, fr.$2, p.dx, p.dy - v.th * 0.15, tw * 0.5, 0.9);
        }
        break;
      default:
        break;
    }
  }

  // Gir Putar: a brass quarter-gear; it faces the side whose lifts are up.
  void _drawRotor(Board b, Cell c, double z, WorldSet set, double t) {
    final o = c.obj!;
    final v = view!;
    final a = sprites.atlas(inkKey('puzzle_props'), 'gear_90');
    final p = cellCenter(v, c.x.toDouble(), c.y.toDouble(), z);
    final first = b.latched[o.link] ?? false;
    final spin = math.max(0.0, 1 - o.t / 0.35);
    if (a != null) {
      final crop = a.frame.crop;
      final w = v.tw * 0.8;
      final s = w / crop.width;
      ctx.save();
      ctx.imageFilter = set.props;
      ctx.translate(p.dx, p.dy + v.th * 0.25);
      ctx.scale((first ? 1 : -1) * (1 - spin * 0.5), 1);
      ctx.drawImage(a.img, crop.left, crop.top, crop.width, crop.height, -w / 2, -crop.height * s, w, crop.height * s);
      ctx.restore();
    }
    // a little tag shows which side is up
    ctx.save();
    ctx.fillStyle = first ? _rgba(167, 139, 250, 0.95) : _rgba(56, 189, 248, 0.95);
    ctx.beginPath();
    ctx.arc(p.dx, p.dy - v.tw * 0.62, v.tw * 0.07, 0, _pi * 2);
    ctx.fill();
    ctx.restore();
  }

  void _drawMite(Mite m, Board b, double t) {
    final v = view!;
    final here = cellAt(b, m.x, m.y);
    final z = here?.z.toDouble() ?? 0;
    final a = sprites.anim('hazard', 'tungau_kosong');
    final p = iso(v, m.px + 0.5, m.py + 0.5, z);
    final alpha = m.gone ? math.max(0.0, 1 - m.goneT * 2) : 1.0;
    if (alpha <= 0) return;
    ctx.save();
    ctx.globalAlpha = alpha;
    ctx.imageFilter = m.frozen ? desatFilter(0.8) : null;
    if (a != null) {
      final f = a.frames[sprites.frameIndex(a, m.frozen ? 0 : t)];
      drawAnchored(ctx, a.img, f, p.dx, p.dy + v.th * 0.18 - (m.gone ? m.goneT * v.tw : 0), (v.tw * 0.62) / a.maxW, m.dir == 'xn' || m.dir == 'yp');
    }
    ctx.restore();
    if (m.frozen && !m.gone) {
      final fr = _fxFrame('lock_crystal', 9);
      if (fr != null) drawCentered(ctx, fr.$1.img, fr.$2, p.dx, p.dy - v.th * 0.2, v.tw * 0.35, 0.8);
    }
  }

  void _drawFragment(Cell c, double z, double t) {
    final a = sprites.atlas('PROPS_ATLAS', 'fragment');
    if (a == null) return;
    final p = cellCenter(view!, c.x.toDouble(), c.y.toDouble(), z);
    drawCentered(ctx, a.img, a.frame, p.dx, p.dy - view!.tw * 0.45 + math.sin(t * 2.5) * 3, view!.tw * 0.48);
  }

  // ---------- characters ----------
  ui.Offset _charScreen(Char ch) => iso(view!, ch.px + 0.5, ch.py + 0.5, ch.pz + ch.arc);

  void _drawChar(GameState state, Char ch, double t) {
    final v = view!;
    final rearProgress = rearAirProgress(ch);
    final rear = rearProgress == null ? null : sprites.anim(ch.id, '${ch.anim}_back');
    final a = rear ?? sprites.anim(ch.id, ch.anim) ?? sprites.anim(ch.id, 'idle');
    if (a == null) return;
    final scale = _charScale(ch.id);
    final ground = iso(v, ch.px + 0.5, ch.py + 0.5, ch.pz);
    final p = _charScreen(ch);
    if (ch.mode != 'fall') {
      ctx.save();
      ctx.fillStyle = _rgba(30, 20, 40, 0.28);
      ctx.beginPath();
      ctx.ellipse(ground.dx, ground.dy + v.th * 0.12, v.tw * 0.26 * (1 - ch.arc * 0.25), v.th * 0.24 * (1 - ch.arc * 0.25), 0, 0, _pi * 2);
      ctx.fill();
      if (state.active == ch.id && state.win == null) {
        ctx.strokeStyle = ch.id == 'nero' ? _rgba(167, 139, 250, 0.9) : _rgba(56, 189, 248, 0.9);
        ctx.lineWidth = 2;
        ctx.setLineDash(const [5, 4]);
        ctx.lineDashOffset = -t * 12;
        ctx.beginPath();
        ctx.ellipse(ground.dx, ground.dy + v.th * 0.12, v.tw * 0.34, v.th * 0.32, 0, 0, _pi * 2);
        ctx.stroke();
      }
      ctx.restore();
    }
    final frameTime = rear == null ? ch.animT : rearProgress! * sprites.duration(a);
    final f = a.frames[sprites.frameIndex(a, frameTime)];
    ctx.save();
    ctx.imageFilter = null;
    drawAnchored(ctx, a.img, f, p.dx, p.dy + v.th * 0.15, scale, flipFor(ch.dir));
    ctx.restore();
  }

  // ---------- the whole frame ----------
  void render(ui.Canvas canvas, ui.Size size, GameState state) {
    ctx = Ctx(canvas);
    W = size.width;
    H = size.height;
    final b = state.board;
    if (b == null || !state.ready) return;
    final boss = state.blank != null;
    view = computeView(b, rect, boss ? 2.3 : 1.25);
    _ensureSets(state.desat);
    _checkCaches(b);
    final t = state.time;
    final v = view!;

    if (state.spread != null) {
      final spreadT = state.spread!;
      _drawWorld(state, _gray, t);
      final p = cellCenter(v, b.cols / 2 - 0.5, b.rows / 2 - 0.5, 0);
      final k = math.min(1.0, spreadT / 2.4);
      final r = math.sqrt(W * W + H * H) * (k * k * (3 - 2 * k));
      ctx.save();
      ctx.beginPath();
      ctx.arc(p.dx, p.dy, math.max(0.001, r), 0, _pi * 2);
      ctx.clip();
      _drawWorld(state, _color, t);
      ctx.restore();
      final fr = _fxFrame('color_spread', spreadT * 0.9);
      if (fr != null && spreadT < 1.2) drawCentered(ctx, fr.$1.img, fr.$2, p.dx, p.dy, v.tw * 4 * (0.5 + spreadT));
    } else {
      _drawWorld(state, state.desat > 0.01 ? _gray : _color, t);
    }
  }

  void _drawBackdrop(WorldSet set, double t) {
    final img = _sky;
    final iw = img.width.toDouble();
    final ih = img.height.toDouble();
    final s = math.max(W / iw, H / ih) * 1.04;
    final dx = (W - iw * s) / 2 + math.sin(t * 0.08) * W * 0.012;
    final dy = (H - ih * s) / 2;
    ctx.save();
    ctx.imageFilter = set.world;
    ctx.drawWholeImage(img, dx, dy, iw * s, ih * s);
    ctx.restore();
  }

  void _drawWorld(GameState state, WorldSet set, double t) {
    final b = state.board!;
    _drawBackdrop(set, t);

    // Memory layer ghosts sit under everything.
    final ghostAlpha = state.showMemory ? 0.5 : 0.14;
    for (final c in b.cells) {
      if (c.floor == 'memory' && !c.revealed) _drawMemoryGhost(c, ghostAlpha, t);
    }

    // Depth-sorted draw list (stable, like Array.prototype.sort).
    final list = <(double, int, Object)>[];
    var n = 0;
    for (final c in b.cells) {
      final depth = c.x + c.y;
      if (_blockVisible(b, c) ||
          c.blankT > 0 ||
          (c.bridge && (c.ink > 0 || c.ghostT > 0)) ||
          (c.obj != null && c.floor != null) ||
          (c.frag != null && c.frag!.seen && !c.frag!.found)) {
        list.add((depth * 10.0, n++, c));
      }
    }
    for (final ch in state.chars.values) {
      final d0 = ch.from != null ? math.max(ch.from!.x + ch.from!.y, ch.to!.x + ch.to!.y).toDouble() : (ch.x + ch.y).toDouble();
      final depth = ch.mode == 'walk' || ch.mode == 'jump' ? d0 : ch.px + ch.py;
      list.add((depth * 10 + 6, n++, ch));
    }
    for (final fx in state.fx) {
      if (fx.ground) list.add(((fx.x + fx.y) * 10 + 3, n++, fx));
    }
    for (final m in b.mites) {
      if (!m.gone || m.goneT < 0.5) list.add(((m.px + m.py) * 10 + 5, n++, m));
    }
    list.sort((a, b2) {
      final d = a.$1.compareTo(b2.$1);
      return d != 0 ? d : a.$2 - b2.$2;
    });

    for (final item in list) {
      final o = item.$3;
      if (o is Cell) {
        _drawCell(state, o, set, t);
      } else if (o is Char) {
        _drawChar(state, o, t);
      } else if (o is Fx) {
        _drawFx(o);
      } else if (o is Mite) {
        _drawMite(o, b, t);
      }
    }

    _drawBand(state, t);
    _drawRevealRing(state, t);
    _drawAim(state, t);
    for (final fx in state.fx) {
      if (!fx.ground) _drawFx(fx);
    }
    _drawRibbons(state);
    _drawBlank(state, t);
  }

  void _drawCell(GameState state, Cell c, WorldSet set, double t) {
    final b = state.board!;
    var z = c.z.toDouble();
    if (c.blankT > 0) {
      _drawBlankPaper(c, t);
      return;
    }
    if (_blockVisible(b, c)) {
      z = _drawBlock(b, c, set, t);
      if (c.carved) _drawChannel(b, c, z, t, baked: _lastBaked);
      if (c.floor == 'memory' && c.ink > 0) _drawMemoryCoat(c, z, t);
    } else if (c.bridge && (c.ink > 0 || c.ghostT > 0)) {
      _drawBridge(c, t);
    }
    if (c.obj != null && c.floor != null && (_blockVisible(b, c) || c.floor == 'lift')) {
      if (c.floor != 'lift' || c.rise > 0.5) _drawProp(b, c, z, set, t);
    }
    if (c.frag != null && c.frag!.seen && !c.frag!.found && _blockVisible(b, c)) _drawFragment(c, z, t);
  }

  void _drawBlankPaper(Cell c, double t) {
    ctx.save();
    _diamondPath(c.x, c.y, c.z, 0.04);
    ctx.fillStyle = _rgba(248, 245, 236, 0.92);
    ctx.fill();
    ctx.strokeStyle = _rgba(120, 120, 130, 0.7);
    ctx.lineWidth = 1;
    ctx.stroke();
    ctx.clip();
    _tileTransform(c.x, c.y, c.z);
    ctx.strokeStyle = _rgba(150, 150, 160, 0.5);
    ctx.lineWidth = 0.03;
    ctx.beginPath();
    for (var i = 0; i < 4; i++) {
      final y = 0.2 + i * 0.2 + math.sin(t * 3 + i) * 0.02;
      ctx.moveTo(0.1, y);
      ctx.bezierCurveTo(0.3, y - 0.1, 0.6, y + 0.1, 0.9, y);
    }
    ctx.stroke();
    ctx.restore();
  }

  void _drawFx(Fx fx) {
    final a = sprites.anim('fx', fx.name);
    if (a == null) return;
    final f = a.frames[sprites.frameIndex(a, fx.t)];
    final content = f.content;
    if (content == null) return;
    final v = view!;
    final p = iso(v, fx.x + 0.5, fx.y + 0.5, fx.z.toDouble());
    final w = v.tw * fx.size;
    ctx.save();
    ctx.imageFilter = null;
    drawCentered(ctx, a.img, f, p.dx, p.dy - fx.lift * v.tw, w * (content.width / a.maxW), fx.alpha ?? 1);
    ctx.restore();
  }

  void _drawRibbons(GameState state) {
    final v = view!;
    for (final r in state.ribbons) {
      final from = iso(v, r.fx + 0.5, r.fy + 0.5, r.fz + 0.75);
      final to = iso(v, r.tx + 0.5, r.ty + 0.5, r.tz.toDouble());
      final grow = math.min(1.0, r.t / 0.22);
      final fade = r.t > 0.35 ? math.max(0.0, 1 - (r.t - 0.35) / 0.3) : 1.0;
      final cx = (from.dx + to.dx) / 2;
      final cy = math.min(from.dy, to.dy) - v.tw * 0.9;
      final pts = <ui.Offset>[];
      for (var i = 0; i <= 20; i++) {
        final u = (i / 20) * grow;
        pts.add(ui.Offset(
          (1 - u) * (1 - u) * from.dx + 2 * (1 - u) * u * cx + u * u * to.dx,
          (1 - u) * (1 - u) * from.dy + 2 * (1 - u) * u * cy + u * u * to.dy,
        ));
      }
      ctx.save();
      ctx.globalAlpha = fade;
      ctx.lineCap = ui.StrokeCap.round;
      ctx.lineJoin = ui.StrokeJoin.round;
      for (final (w, col) in [(0.17, 0x2e1065), (0.12, 0x8b5cf6), (0.04, 0xede9fe)]) {
        ctx.strokeStyle = _hex(col);
        ctx.lineWidth = v.tw * w;
        ctx.beginPath();
        for (var i = 0; i < pts.length; i++) {
          if (i == 0) {
            ctx.moveTo(pts[i].dx, pts[i].dy);
          } else {
            ctx.lineTo(pts[i].dx, pts[i].dy);
          }
        }
        ctx.stroke();
      }
      ctx.restore();
    }
  }

  void _drawAim(GameState state, double t) {
    final aim = state.aimView;
    if (aim == null || state.win != null || state.screen != null) return;
    ctx.save();
    for (final cellRef in aim.cells) {
      _diamondPath(cellRef.x, cellRef.y, cellRef.z, 0.08);
      ctx.fillStyle = aim.kind == 'thread' ? _rgba(139, 92, 246, 0.18) : _rgba(56, 189, 248, 0.16);
      ctx.fill();
      ctx.strokeStyle = aim.kind == 'thread' ? _rgba(196, 181, 253, 0.95) : _rgba(125, 211, 252, 0.9);
      ctx.lineWidth = 2;
      ctx.setLineDash(const [6, 4]);
      ctx.lineDashOffset = -t * 20;
      ctx.stroke();
    }
    ctx.restore();
  }

  void _drawRevealRing(GameState state, double t) {
    final r = state.board!.reveal;
    if (r.t <= 0) return;
    final v = view!;
    final p = cellCenter(v, r.x.toDouble(), r.y.toDouble(), 0);
    final rx = (r.r + 0.5) * v.tw * 0.72;
    ctx.save();
    ctx.globalAlpha = math.min(1, r.t);
    ctx.strokeStyle = _rgba(56, 189, 248, 0.85);
    ctx.lineWidth = 2;
    ctx.setLineDash(const [7, 5]);
    ctx.lineDashOffset = t * 15;
    ctx.beginPath();
    ctx.ellipse(p.dx, p.dy, rx, rx / 2, 0, 0, _pi * 2);
    ctx.stroke();
    ctx.restore();
  }

  void _drawBand(GameState state, double t) {
    final bl = state.blank;
    if (bl == null || bl.phase != 'telegraph' || bl.band == null) return;
    final b = state.board!;
    ctx.save();
    for (final c in b.cells) {
      final inBand = bl.band!.axis == 'row' ? c.y == bl.band!.i : c.x == bl.band!.i;
      if (!inBand || (c.floor == null && !c.bridge)) continue;
      _diamondPath(c.x, c.y, c.z, 0.05);
      ctx.fillStyle = _rgba(250, 250, 245, 0.35 + 0.3 * math.sin(t * 9).abs());
      ctx.fill();
      ctx.strokeStyle = _rgba(60, 60, 70, 0.85);
      ctx.lineWidth = 2;
      ctx.setLineDash(const [4, 3]);
      ctx.stroke();
    }
    ctx.restore();
  }

  // The Blank hovers centred above the board's far edge.
  ui.Offset _blankAnchor(GameState state) {
    final b = state.board!;
    final v = view!;
    final top = iso(v, 0, 0, 0);
    final mid = (iso(v, 0, b.rows.toDouble(), 0).dx + iso(v, b.cols.toDouble(), 0, 0).dx) / 2;
    return ui.Offset(mid + v.tw * 1.2, top.dy - v.tw * 0.15);
  }

  void _drawBlank(GameState state, double t) {
    final bl = state.blank;
    if (bl == null || bl.gone) return;
    if (bl.kind == 'gir') return _drawWarden(state, bl, t);
    final a = sprites.anim('blank', bl.anim);
    if (a == null) return;
    final v = view!;
    final p = _blankAnchor(state);
    final f = a.frames[sprites.frameIndex(a, bl.animT)];
    final s = (v.tw * 2.0) / a.maxH;
    final weak = bl.phase == 'weak';
    ctx.save();
    ctx.imageFilter = null;
    drawAnchored(ctx, a.img, f, p.dx, p.dy + math.sin(t * 1.6) * 4 + (weak ? v.tw * 0.4 : 0), s, false, weak ? 0.65 : 0.95);
    ctx.restore();
  }

  // Penjaga Gir Kosong: one looping animation per phase.
  void _drawWarden(GameState state, Blank bl, double t) {
    final a = sprites.anim('gir', 'phase_${bl.phaseNo.clamp(1, 3)}');
    if (a == null) return;
    final v = view!;
    final p = _blankAnchor(state);
    final dur = sprites.duration(a);
    final f = a.frames[sprites.frameIndex(a, bl.animT % dur)];
    final s = (v.tw * 2.3) / a.maxH;
    final weak = bl.phase == 'weak' || bl.phase == 'shift';
    final alpha = bl.phase == 'sealed' ? math.max(0.0, 1 - bl.t) : (weak ? 0.7 : 1.0);
    ctx.save();
    ctx.imageFilter = weak ? desatFilter(0.6) : null;
    drawAnchored(ctx, a.img, f, p.dx, p.dy + math.sin(t * 1.4) * 5 + (weak ? v.tw * 0.3 : 0) + v.tw * 0.4, s, false, alpha);
    ctx.restore();
  }
}
