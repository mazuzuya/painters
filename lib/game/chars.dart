// NERO and MOMO: tile-stepped movement, jumping, falling, the smart follower
// and which animation row each one plays.
import 'dart:collection';
import 'dart:math' as math;

import 'board.dart';

const _landingDuration = 0.22;
const _jumpAscentFraction = 0.55;

class Pos3 {
  final int x;
  final int y;
  final int z;
  const Pos3(this.x, this.y, this.z);
}

class Act {
  final String anim;
  final String kind;
  final double fireAt;
  bool fired = false;
  final double dur;
  final Pt? target;
  final String? dir;
  Act({required this.anim, required this.kind, required this.fireAt, required this.dur, this.target, this.dir});
}

class Char implements Occupant {
  final String id;
  @override
  int x;
  @override
  int y;
  int z;
  double px;
  double py;
  double pz;
  @override
  String mode = 'idle';
  double modeT = 0;
  String anim = 'idle';
  double animT = 0;
  String dir = 'xp';
  Pos3? from;
  Pos3? to;
  double moveDur = 0.22;
  double arc = 0;
  Pt safe;
  bool waiting = false;
  Act? act;
  String? flash;
  double flashT = 0;
  final List<Pt> trail = [];

  Char(this.id, this.x, this.y, this.z)
      : px = x.toDouble(),
        py = y.toDouble(),
        pz = z.toDouble(),
        safe = Pt(x, y);
}

Char makeChar(String id, Pt start, Board board) {
  final c = cellAt(board, start.x, start.y);
  final z = c != null ? c.z : 0;
  return Char(id, start.x, start.y, z);
}

bool busy(Char ch) => ch.mode != 'idle';

bool _occupied(Map<String, Char> chars, int x, int y, Char except) =>
    chars.values.any((o) => o != except && o.x == x && o.y == y && o.mode != 'fall');

/// Try a plain step in a direction. Returns true when the character starts moving.
bool tryStep(Board board, Map<String, Char> chars, Char ch, String dir, double stepTime, bool isLeader) {
  ch.dir = dir;
  final d = dirs[dir]!;
  final here = cellAt(board, ch.x, ch.y);
  final to = cellAt(board, ch.x + d[0], ch.y + d[1]);
  if (to == null || !walkable(board, to)) return false;
  final dz = to.z - (here != null ? here.z : ch.z);
  if (dz > 0 || dz < -1) return false;
  Char? other;
  for (final o in chars.values) {
    if (o != ch && o.x == to.x && o.y == to.y && o.mode != 'fall') {
      other = o;
      break;
    }
  }
  if (other != null) {
    // The leader trades places with an idle follower instead of being blocked.
    if (!isLeader || busy(other)) return false;
    startMove(other, Pos3(ch.x, ch.y, ch.z), stepTime, 'walk');
    other.dir = opposite(dir);
  }
  startMove(ch, Pos3(to.x, to.y, to.z), stepTime, 'walk');
  return true;
}

String opposite(String dir) => const {'xp': 'xn', 'xn': 'xp', 'yp': 'yn', 'yn': 'yp'}[dir]!;

/// Jump: up one level onto the next tile, or across a one-tile gap.
bool tryJump(Board board, Map<String, Char> chars, Char ch, String dir) {
  ch.dir = dir;
  final d = dirs[dir]!;
  final here = cellAt(board, ch.x, ch.y);
  final hz = here != null ? here.z : ch.z;
  final one = cellAt(board, ch.x + d[0], ch.y + d[1]);
  final two = cellAt(board, ch.x + d[0] * 2, ch.y + d[1] * 2);
  final oneWalk = one != null && walkable(board, one);
  final okOne = oneWalk && one.z - hz <= 1 && one.z - hz >= -2 && !_occupied(chars, one.x, one.y, ch);
  // Across a gap (the next tile has no floor): land two tiles away, same height or lower.
  if (!oneWalk && two != null && walkable(board, two) && two.z - hz <= 0 && two.z - hz >= -2 && !_occupied(chars, two.x, two.y, ch)) {
    startMove(ch, Pos3(two.x, two.y, two.z), 0.46, 'jump');
    return true;
  }
  if (okOne) {
    startMove(ch, Pos3(one.x, one.y, one.z), 0.38, 'jump');
    return true;
  }
  // A hop in place still answers the button.
  startMove(ch, Pos3(ch.x, ch.y, hz), 0.3, 'jump');
  return false;
}

void startMove(Char ch, Pos3 to, double dur, String mode) {
  ch.from = Pos3(ch.x, ch.y, ch.z);
  ch.to = to;
  ch.moveDur = dur;
  ch.mode = mode;
  ch.modeT = 0;
  ch.trail.add(Pt(ch.x, ch.y));
  if (ch.trail.length > 6) ch.trail.removeAt(0);
}

void startFall(Char ch) {
  ch.mode = 'fall';
  ch.modeT = 0;
  ch.from = null;
  ch.to = null;
}

/// Advance movement. Returns an event string when something lands.
String? tickChar(Board board, Char ch, double dt, Map<String, Char> chars) {
  ch.modeT += dt;
  if (ch.flash != null) {
    ch.flashT += dt;
    if (ch.flashT > 0.7) ch.flash = null;
  }
  if (ch.mode == 'walk' || ch.mode == 'jump') {
    final from = ch.from!;
    final to = ch.to!;
    final f = math.min(1.0, ch.modeT / ch.moveDur);
    final e = f;
    ch.px = from.x + (to.x - from.x) * e;
    ch.py = from.y + (to.y - from.y) * e;
    final base = from.z + (to.z - from.z) * e;
    ch.arc = ch.mode == 'jump' ? 4 * f * (1 - f) * (0.9 + math.max(0, to.z - from.z) * 0.5) : 0;
    ch.pz = base;
    if (f >= 1) {
      final wasJump = ch.mode == 'jump';
      ch.x = to.x;
      ch.y = to.y;
      ch.z = to.z;
      ch.px = ch.x.toDouble();
      ch.py = ch.y.toDouble();
      ch.pz = ch.z.toDouble();
      ch.arc = 0;
      ch.mode = wasJump ? 'land' : 'idle';
      ch.modeT = 0;
      final c = cellAt(board, ch.x, ch.y);
      if (c != null && permanent(board, c)) ch.safe = Pt(ch.x, ch.y);
      return wasJump ? 'landed' : 'stepped';
    }
  } else if (ch.mode == 'land') {
    if (ch.modeT > _landingDuration) {
      ch.mode = 'idle';
      ch.modeT = 0;
    }
  } else if (ch.mode == 'act') {
    if (ch.modeT >= ch.act!.dur) {
      ch.mode = 'idle';
      ch.modeT = 0;
      ch.act = null;
    }
  } else if (ch.mode == 'fall') {
    ch.pz -= dt * 2.5 * math.min(1, ch.modeT * 2);
    if (ch.modeT > 0.85) {
      // Back to the last safe tile, or the nearest free one if that is gone.
      bool free(Cell c) => permanent(board, c) && !_occupied(chars, c.x, c.y, ch);
      final s = cellAt(board, ch.safe.x, ch.safe.y);
      Cell? spot = s != null && free(s) ? s : null;
      if (spot == null) {
        var best = 1 << 30;
        for (final c in board.cells) {
          if (!free(c)) continue;
          final d = (c.x - ch.safe.x).abs() + (c.y - ch.safe.y).abs();
          if (d < best) {
            best = d;
            spot = c;
          }
        }
      }
      if (spot != null) {
        ch.x = spot.x;
        ch.y = spot.y;
        ch.z = spot.z;
      }
      ch.px = ch.x.toDouble();
      ch.py = ch.y.toDouble();
      ch.pz = ch.z.toDouble();
      ch.mode = 'respawn';
      ch.modeT = 0;
      return 'respawned';
    }
  } else if (ch.mode == 'respawn') {
    if (ch.modeT > 0.8) {
      ch.mode = 'idle';
      ch.modeT = 0;
    }
  }
  return null;
}

/// Follower: find a way back to the leader over tiles that stay put, walking,
/// hopping up one level, or jumping a one-tile gap like the player can.
bool followStep(Board board, Map<String, Char> chars, Char ch, Char leader, double stepTime) {
  if (ch.waiting || busy(ch) || busy(leader)) return false;
  if ((ch.x - leader.x).abs() + (ch.y - leader.y).abs() <= 1) return false;
  int key(Cell c) => c.y * board.cols + c.x;
  final prev = <int, Cell?>{};
  final start = cellAt(board, ch.x, ch.y);
  if (start == null) return false;
  final q = Queue<Cell>()..add(start);
  prev[key(start)] = null;
  Cell? goal;
  while (q.isNotEmpty) {
    final c = q.removeFirst();
    if ((c.x - leader.x).abs() + (c.y - leader.y).abs() == 1) {
      goal = c;
      break;
    }
    for (final k in dirKeys) {
      final d = dirs[k]!;
      final n = cellAt(board, c.x + d[0], c.y + d[1]);
      final nWalk = n != null && permanent(board, n);
      final options = <Cell>[];
      if (nWalk && n.z - c.z <= 1 && n.z - c.z >= -1) options.add(n);
      if (n == null || !walkable(board, n)) {
        final n2 = cellAt(board, c.x + d[0] * 2, c.y + d[1] * 2);
        if (n2 != null && permanent(board, n2) && n2.z - c.z <= 0 && n2.z - c.z >= -2) options.add(n2);
      }
      for (final o in options) {
        if (prev.containsKey(key(o)) || (o.x == leader.x && o.y == leader.y)) continue;
        prev[key(o)] = c;
        q.add(o);
      }
    }
  }
  if (goal == null || goal == start) return false;
  var step = goal;
  while (prev[key(step)] != start) {
    step = prev[key(step)]!;
  }
  final dx = (step.x - ch.x).sign;
  final dy = (step.y - ch.y).sign;
  final dir = dirKeys.firstWhere((k) => dirs[k]![0] == dx && dirs[k]![1] == dy, orElse: () => ch.dir);
  final dist = (step.x - ch.x).abs() + (step.y - ch.y).abs();
  if (dist == 1 && step.z - ch.z <= 0) return tryStep(board, chars, ch, dir, stepTime * 1.05, false);
  if (_occupied(chars, step.x, step.y, ch)) return false;
  ch.dir = dir;
  startMove(ch, Pos3(step.x, step.y, step.z), dist == 2 ? 0.46 : 0.38, 'jump');
  return true;
}

const Set<String> _back = {'xn', 'yn'};

/// Choose the animation row from what the character is doing.
String pickAnim(Char ch, {required bool win, required bool refilling}) {
  if (win) return 'victory';
  switch (ch.mode) {
    case 'walk':
      return _back.contains(ch.dir) ? 'walk_back' : 'walk';
    case 'jump':
      return ch.modeT / ch.moveDur < _jumpAscentFraction ? 'jump' : 'fall';
    case 'land':
      return 'land';
    case 'act':
      return ch.act!.anim;
    case 'fall':
      return 'void_fall';
    case 'respawn':
      return 'respawn';
    default:
      if (ch.flash != null) return ch.flash!;
      if (ch.waiting) return 'wait';
      if (refilling) return 'refill';
      return _back.contains(ch.dir) ? 'idle_back' : 'idle';
  }
}

/// Progress through a rear-facing jump pose sequence, when one applies.
double? rearAirProgress(Char ch) {
  if (!_back.contains(ch.dir)) return null;
  switch (ch.anim) {
    case 'jump':
      return ch.modeT / (ch.moveDur * _jumpAscentFraction);
    case 'fall':
      final progress = ch.modeT / ch.moveDur;
      return (progress - _jumpAscentFraction) / (1 - _jumpAscentFraction);
    case 'land':
      return ch.modeT / _landingDuration;
    default:
      return null;
  }
}

bool flipFor(String dir) => dir == 'yp' || dir == 'xn';
