// Isometric projection. One function owns where everything draws: tiles, ink,
// props, characters and hit-testing all use iso().
import 'dart:math' as math;
import 'dart:ui';

import 'board.dart';

const double zhRatio = 0.34; // one height step, in tile widths
const double baseRatio = 0.42; // block thickness below z = 0, in tile widths

class View {
  final double tw;
  final double th;
  final double zh;
  final double base;
  final double ox;
  final double oy;
  final int cols;
  final int rows;
  const View({
    required this.tw,
    required this.th,
    required this.zh,
    required this.base,
    required this.ox,
    required this.oy,
    required this.cols,
    required this.rows,
  });
}

/// Fit the tiles that exist (not the whole grid) into `rect`, leaving
/// `headroom` tile widths above the highest tile for characters and props.
View computeView(Board board, Rect rect, [double headroom = 1.3]) {
  final cols = board.cols;
  final rows = board.rows;
  var minX = double.infinity;
  var maxX = double.negativeInfinity;
  var minY = double.infinity;
  var maxY = double.negativeInfinity;
  for (final c in board.cells) {
    if (c.floor == null && c.obj == null) continue;
    final x = c.x, y = c.y, z = c.z;
    minX = math.min(minX, (x - y - 1) / 2);
    maxX = math.max(maxX, (x - y + 1) / 2);
    minY = math.min(minY, (x + y) / 4 - z * zhRatio - headroom);
    maxY = math.max(maxY, (x + y + 2) / 4 + 1.25 * zhRatio);
  }
  if (!minX.isFinite) {
    minX = -rows / 2;
    maxX = cols / 2;
    minY = -headroom;
    maxY = (cols + rows) / 4 + baseRatio;
  }
  final tw = math.max(16.0, math.min(math.min(rect.width / (maxX - minX), rect.height / (maxY - minY)), 120.0));
  final ox = rect.left + rect.width / 2 - ((minX + maxX) / 2) * tw;
  final oy = rect.top + rect.height / 2 - ((minY + maxY) / 2) * tw;
  return View(tw: tw, th: tw / 2, zh: tw * zhRatio, base: tw * baseRatio, ox: ox, oy: oy, cols: cols, rows: rows);
}

Offset iso(View v, double gx, double gy, [double gz = 0]) =>
    Offset(v.ox + ((gx - gy) * v.tw) / 2, v.oy + ((gx + gy) * v.th) / 2 - gz * v.zh);

Offset cellCenter(View v, double x, double y, double z) => iso(v, x + 0.5, y + 0.5, z);

bool inDiamond(View v, int x, int y, double z, double sx, double sy) {
  final c = cellCenter(v, x.toDouble(), y.toDouble(), z);
  return (sx - c.dx).abs() / (v.tw / 2) + (sy - c.dy).abs() / (v.th / 2) <= 1;
}

/// Front-most cell under a screen point. Surfaces first; empty cells are tested
/// at `fallbackZ` so a tap on open sky can still target a gap to bridge.
Cell? screenToCell(View v, Board board, double sx, double sy, int? Function(Cell) surfaceZ, [int fallbackZ = 0]) {
  // Stable like Array.prototype.sort: ties keep board order.
  int idx(Cell c) => c.y * board.cols + c.x;
  final order = [...board.cells]..sort((a, b) {
      final d = (b.x + b.y) - (a.x + a.y);
      return d != 0 ? d : idx(a) - idx(b);
    });
  for (final c in order) {
    final z = surfaceZ(c);
    if (z != null && inDiamond(v, c.x, c.y, z.toDouble(), sx, sy)) return c;
  }
  for (final c in order) {
    if (inDiamond(v, c.x, c.y, fallbackZ.toDouble(), sx, sy)) return c;
  }
  return null;
}
