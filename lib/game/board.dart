// The puzzle board: tiles, the two time layers, ink, machines and links.
// Everything here is plain data on state.board, changed only from update().
import 'dart:collection';
import 'dart:math' as math;

const Map<String, List<int>> dirs = {
  'xp': [1, 0],
  'yp': [0, 1],
  'xn': [-1, 0],
  'yn': [0, -1],
};
const List<String> dirKeys = ['xp', 'yp', 'xn', 'yn'];

const Map<String, String> _objectTypes = {
  'def:valve': 'valve',
  'def:gear': 'gear',
  'def:pump': 'pump',
  'def:core': 'core',
  'def:well': 'well',
  'def:well-dry': 'well-dry',
  'def:plate': 'plate',
  'def:gate': 'gate',
  'def:portal': 'portal',
  'def:seal': 'seal',
  'def:rotor': 'rotor',
};

// Machines that stand upright and block walking.
const Set<String> _blockers = {'valve', 'pump', 'core', 'well', 'well-dry'};

/// Anything with a grid position.
abstract class GridPos {
  int get x;
  int get y;
}

class Pt implements GridPos {
  @override
  final int x;
  @override
  final int y;
  const Pt(this.x, this.y);
}

class Obj {
  final String? id;
  final String type;
  final String? link;
  final String? link2; // rotor: the side that rises when the first one sinks
  final int cost;
  final bool greedy; // a greedy pump swallows every Dust MOMO carries
  final int phase; // boss seals: which phase of the boss they belong to (0 = always)
  bool on = false;
  bool paid = false;
  double t = 0;
  Obj({this.id, required this.type, this.link, this.link2, this.cost = 3, this.greedy = false, this.phase = 0});
}

/// Tungau Kosong: a paper mite that crawls along carvings and eats wet ink.
class Mite {
  int x;
  int y;
  double px;
  double py;
  double t = 0;
  String dir = 'xn';
  bool gone = false;
  bool frozen = false;
  double goneT = 0;
  Mite(this.x, this.y)
      : px = x.toDouble(),
        py = y.toDouble();
}

class Frag {
  bool seen = false;
  bool found = false;
}

class Cell implements GridPos {
  @override
  final int x;
  @override
  final int y;
  String? floor;
  int z = 0;
  String? link;
  bool carved = false;
  bool plug = false;
  bool smudge = false; // Noda: a plug of old smudged ink that gives 2 Dust
  bool fade = false; // a Now-only tile that vanishes while the Memory layer is up
  int visits = 0;
  int ink = 0;
  double inkT = 0;
  double inkAge = 1;
  double ghostT = 0;
  double dryT = 0;
  bool bridge = false;
  bool revealed = false;
  bool fixed = false;
  double blankT = 0;
  double rise = 0;
  Obj? obj;
  Frag? frag;
  Cell(this.x, this.y);
}

class Reveal {
  double t;
  int x;
  int y;
  double r;
  Reveal({this.t = 0, this.x = 0, this.y = 0, this.r = 3});
}

class EchoEntry {
  final int x;
  final int y;
  final int ink;
  final bool bridge;
  final int z;
  const EchoEntry({required this.x, required this.y, required this.ink, required this.bridge, required this.z});
}

class Board {
  final int cols;
  final int rows;
  final List<Cell> cells;
  final Map<String, Pt> starts;
  Map<String, bool> links = {};
  final Map<String, bool> latched = {};
  Reveal reveal = Reveal();
  List<EchoEntry> echo = [];
  final Map<String, bool> flags = {};
  final List<Mite> mites = [];
  int? dustCap;
  double miteStep = 0.8;
  // Taman yang Diingat: the whole stage swaps between Now and Memory.
  double memoryCycle = 0;
  double cycleT = 0;
  bool memoryPhase = false;
  // Boss seals come in phases; only the current phase's seals are live.
  int sealPhase = 0;
  Board(this.cols, this.rows, this.cells, this.starts);

  /// A link key may combine sources: "a+b" needs both, "!a" is on while a is off.
  bool link(String? k) {
    if (k == null) return false;
    if (links[k] ?? false) return true;
    if (k.contains('+')) return k.split('+').every((p) => link(p));
    if (k.startsWith('!')) return !link(k.substring(1));
    return false;
  }

  bool flag(String k) => flags[k] ?? false;
}

int _int(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : fallback;

Board buildBoard(Map<String, dynamic> payload) {
  final cols = math.max(1, _int(payload['cols']));
  final rows = math.max(1, _int(payload['rows']));
  final cells = <Cell>[];
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < cols; x++) {
      cells.add(Cell(x, y));
    }
  }
  final starts = <String, Pt>{};
  final mites = <Mite>[];
  for (final raw in (payload['instances'] as List? ?? const [])) {
    final inst = raw as Map<String, dynamic>;
    final ix = _int(inst['x'], -1);
    final iy = _int(inst['y'], -1);
    if (ix < 0 || iy < 0 || ix >= cols || iy >= rows) continue;
    final c = cells[iy * cols + ix];
    final defId = inst['defId'] as String?;
    final z = _int(inst['z']);
    final link = inst['link'] as String?;
    switch (defId) {
      case 'def:stone':
        c.floor = 'stone';
        c.z = z;
        break;
      case 'def:memory':
        c.floor = 'memory';
        c.z = z;
        break;
      case 'def:lift':
        c.floor = 'lift';
        c.z = z;
        c.link = link ?? 'a';
        break;
      case 'def:channel':
        c.carved = true;
        break;
      case 'def:plug':
        c.carved = true;
        c.plug = true;
        break;
      case 'def:smudge':
        c.carved = true;
        c.plug = true;
        c.smudge = true;
        break;
      case 'def:fade':
        c.floor = 'stone';
        c.fade = true;
        c.z = z;
        break;
      case 'def:mite':
        c.carved = true;
        mites.add(Mite(ix, iy));
        break;
      case 'def:nero':
        starts['nero'] = Pt(ix, iy);
        break;
      case 'def:momo':
        starts['momo'] = Pt(ix, iy);
        break;
      case 'def:fragment':
        c.frag = Frag();
        break;
      default:
        final type = _objectTypes[defId];
        if (type == null) break;
        c.obj = Obj(
          id: inst['id'] as String?,
          type: type,
          link: link ?? (type == 'portal' ? null : 'a'),
          link2: inst['link2'] as String?,
          cost: _int(inst['cost'], 3),
          greedy: inst['greedy'] == true,
          phase: _int(inst['phase']),
        );
        if (type == 'valve' || type == 'gear' || type == 'seal' || type == 'rotor') c.carved = true;
    }
  }
  final board = Board(cols, rows, cells, starts);
  board.mites.addAll(mites);
  if (payload['dustCap'] is num) board.dustCap = (payload['dustCap'] as num).toInt();
  if (payload['miteStep'] is num) board.miteStep = (payload['miteStep'] as num).toDouble();
  if (payload['memoryCycle'] is num) board.memoryCycle = (payload['memoryCycle'] as num).toDouble();
  // A rotor starts with its first side up.
  for (final c in cells) {
    final o = c.obj;
    if (o?.type == 'rotor') {
      if (o!.link != null) board.latched[o.link!] = true;
      if (o.link2 != null) board.latched[o.link2!] = false;
    }
    if (o?.type == 'seal' && o!.phase > 0) board.sealPhase = 1;
  }
  return board;
}

Cell? cellAt(Board b, int x, int y) {
  if (x < 0 || y < 0 || x >= b.cols || y >= b.rows) return null;
  return b.cells[y * b.cols + x];
}

Cell? neighbor(Board b, Cell c, String dir) {
  final d = dirs[dir]!;
  return cellAt(b, c.x + d[0], c.y + d[1]);
}

bool hasInk(Cell c) => (c.ink > 0 && c.inkAge >= 0) || c.ghostT > 0;

/// Does the cell have a floor right now (Now layer, a risen lift, or an open Memory window)?
bool floorExists(Board b, Cell? c) {
  if (c == null || c.blankT > 0) return false;
  if (c.floor == 'stone') return !(c.fade && b.memoryPhase);
  if (c.floor == 'lift') return b.link(c.link);
  if (c.floor == 'memory') return c.revealed;
  return false;
}

bool isSolidBridge(Cell c) => c.bridge && (c.ink >= 2 || (c.ghostT > 0 && c.ink >= 2));

bool gateOpen(Board b, Cell c) => !(c.obj != null && c.obj!.type == 'gate') || b.link(c.obj!.link);

bool walkable(Board b, Cell? c) {
  if (c == null) return false;
  if (c.obj != null && _blockers.contains(c.obj!.type)) return false;
  if (!gateOpen(b, c)) return false;
  if (floorExists(b, c)) return true;
  return c.blankT <= 0 && isSolidBridge(c);
}

/// A cell that stays put: the follower only paths over these, and respawn uses them.
bool permanent(Board b, Cell? c) {
  if (c == null || c.blankT > 0 || !walkable(b, c)) return false;
  if (c.floor == 'stone') return !c.fade;
  if (c.floor == 'lift') return b.latched[c.link] ?? false;
  return false;
}

/// Is this seal part of the boss phase being fought right now?
bool sealLive(Board b, Obj o) => o.phase == 0 || o.phase == b.sealPhase;

/// Has this seal appeared yet (current or an earlier phase)?
bool sealShown(Board b, Obj o) => o.phase == 0 || o.phase <= b.sealPhase;

int? surfaceZ(Board b, Cell c) {
  if (floorExists(b, c) || (c.bridge && c.ink > 0) || c.floor == 'memory') return c.z;
  return null;
}

/// Ink spreads from `start` through connected carvings at the same or lower height.
/// Returns newly inked cells; each gets a negative age so the spread animates outward.
List<Cell> flood(Board b, Cell? start) {
  final out = <Cell>[];
  if (start == null || !start.carved || start.plug || start.dryT > 0 || !floorExists(b, start)) return out;
  final q = Queue<(Cell, int)>()..add((start, 0));
  final seen = <Cell>{start};
  while (q.isNotEmpty) {
    final (c, depth) = q.removeFirst();
    if (c.ink == 0) {
      c.ink = 1;
      c.inkAge = -depth * 0.07;
      out.add(c);
    }
    for (final k in dirKeys) {
      final n = neighbor(b, c, k);
      if (n == null || seen.contains(n) || !n.carved || n.plug || n.dryT > 0 || !floorExists(b, n) || n.z > c.z) continue;
      seen.add(n);
      q.add((n, depth + 1));
    }
  }
  return out;
}

/// Minimal view of a character used by the board (plates, gates).
abstract class Occupant implements GridPos {
  String get mode;
}

/// Links: latching sources (gear, pump, core) stay on; valves and plates only
/// while ink or weight is on them.
bool updateLinks(Board b, Iterable<Occupant> chars) {
  final live = Map<String, bool>.from(b.latched);
  for (final c in b.cells) {
    final o = c.obj;
    if (o == null) continue;
    if (o.type == 'valve') {
      o.on = hasInk(c);
      if (o.on) {
        if (o.link != null) live[o.link!] = true;
        b.flags['valve'] = true;
      }
    } else if (o.type == 'gear') {
      if (!o.on && hasInk(c)) {
        o.on = true;
        o.t = 0;
        if (o.link != null) {
          b.latched[o.link!] = true;
          live[o.link!] = true;
        }
        b.flags['gear'] = true;
      }
    } else if (o.type == 'plate') {
      o.on = chars.any((ch) => ch.x == c.x && ch.y == c.y && ch.mode != 'jump' && ch.mode != 'fall');
      if (o.on && o.link != null) live[o.link!] = true;
    } else if (o.type == 'seal') {
      if (!o.on && sealLive(b, o) && c.ink >= 2 && c.inkAge >= 0) {
        o.on = true;
        o.t = 0;
      }
    } else if (o.type == 'rotor') {
      // Each fresh arrival of ink turns the rotor 90°: one side sinks, the other rises.
      final inked = hasInk(c);
      if (inked && !o.on) {
        o.t = 0;
        flipRotor(b, o);
        for (final k in [o.link, o.link2]) {
          if (k != null) live[k] = b.latched[k] ?? false;
        }
        b.flags['rotor'] = true;
      }
      o.on = inked;
    }
  }
  // Gates hold open while someone stands in them.
  for (final c in b.cells) {
    final o = c.obj;
    if (o?.type == 'gate' && b.link(o!.link) && !(live[o.link] ?? false)) {
      if (chars.any((ch) => ch.x == c.x && ch.y == c.y)) live[o.link!] = true;
    }
  }
  final seals = b.cells.where((c) => c.obj?.type == 'seal' && sealLive(b, c.obj!)).toList();
  if (seals.isNotEmpty && seals.every((c) => c.obj!.on)) {
    if (b.sealPhase > 0) {
      b.flags['phase${b.sealPhase}'] = true;
    } else {
      b.flags['seals'] = true;
    }
  }
  final keys = {...live.keys, ...b.links.keys};
  final changed = keys.any((k) => (live[k] ?? false) != (b.links[k] ?? false));
  b.links = live;
  return changed;
}

void flipRotor(Board b, Obj o) {
  final a = !(b.latched[o.link!] ?? false);
  b.latched[o.link!] = a;
  if (o.link2 != null) b.latched[o.link2!] = !a;
}

String dirToward(GridPos from, GridPos to) {
  final dx = to.x - from.x;
  final dy = to.y - from.y;
  if (dx.abs() >= dy.abs()) return dx >= 0 ? 'xp' : 'xn';
  return dy >= 0 ? 'yp' : 'yn';
}

int chebyshev(GridPos a, GridPos b) => math.max((a.x - b.x).abs(), (a.y - b.y).abs());

// ---------- NERO: where would an Ink Thread land? ----------
bool threadTargetValid(Board b, Cell? c) {
  if (c == null) return false;
  if (c.carved && !c.plug && floorExists(b, c)) return true;
  if (c.floor == 'memory' && c.revealed) return true;
  if (!floorExists(b, c) && !(c.bridge && c.ink > 0) && c.obj == null) return true;
  return false;
}

class ThreadAim {
  final Cell cell;
  final String dir;
  const ThreadAim(this.cell, this.dir);
}

ThreadAim? autoThreadTarget(Board b, GridPos from, String dir, int range) {
  final order = [dir, ...dirKeys.where((k) => k != dir)];
  // An open Memory window first (it closes soon), then the nearest empty carving,
  // then a gap straight ahead. Ties go to the direction NERO faces.
  ThreadAim? nearest(bool Function(Cell) want) {
    Cell? best;
    var score = double.infinity;
    for (final c in b.cells) {
      if (!want(c)) continue;
      final d = chebyshev(c, from);
      if (d < 1 || d > range) continue;
      final sc = d + (c.x - from.x).abs() * 0.01 + (c.y - from.y).abs() * 0.01 - (dirToward(from, c) == dir ? 0.5 : 0);
      if (sc < score) {
        score = sc;
        best = c;
      }
    }
    return best != null ? ThreadAim(best, dirToward(from, best)) : null;
  }

  final hit = nearest((c) => c.floor == 'memory' && c.revealed && c.ink == 0) ??
      nearest((c) => c.carved && !c.plug && c.dryT <= 0 && floorExists(b, c) && c.ink == 0);
  if (hit != null) return hit;
  for (final k in order) {
    final d = dirs[k]!;
    for (var i = 1; i <= range; i++) {
      final c = cellAt(b, from.x + d[0] * i, from.y + d[1] * i);
      if (c == null) break;
      if (c.carved && !c.plug && floorExists(b, c) && c.ink == 0) return ThreadAim(c, k);
      if (c.floor == 'memory' && c.revealed && c.ink == 0) return ThreadAim(c, k);
      if (!floorExists(b, c) && !(c.bridge && c.ink > 0) && c.obj == null) {
        // A gap: bridge the whole run when land waits on the far side.
        var j = i;
        while (j < range) {
          final nx = cellAt(b, from.x + d[0] * (j + 1), from.y + d[1] * (j + 1));
          if (nx == null || floorExists(b, nx) || (nx.bridge && nx.ink > 0)) break;
          j++;
        }
        final after = cellAt(b, from.x + d[0] * (j + 1), from.y + d[1] * (j + 1));
        if (after != null && (floorExists(b, after) || after.floor == 'memory')) {
          return ThreadAim(cellAt(b, from.x + d[0] * j, from.y + d[1] * j)!, k);
        }
        if (k == dir) return ThreadAim(c, k);
        break;
      }
      if (walkable(b, c) || c.obj != null) continue;
    }
  }
  return null;
}

/// Apply an Ink Thread. Returns the cells that received ink.
List<Cell> applyThread(Board b, GridPos from, int fromZ, Cell target) {
  final out = <Cell>[];
  if (target.carved && !target.plug && floorExists(b, target)) return flood(b, target);
  if (target.floor == 'memory' && target.revealed) {
    // Coat every connected open Memory tile.
    final q = Queue<Cell>()..add(target);
    final seen = <Cell>{target};
    var depth = 0;
    while (q.isNotEmpty) {
      final c = q.removeFirst();
      if (c.ink == 0) {
        c.ink = 1;
        c.inkAge = -depth * 0.05;
        out.add(c);
      }
      depth++;
      for (final k in dirKeys) {
        final n = neighbor(b, c, k);
        if (n != null && !seen.contains(n) && n.floor == 'memory' && n.revealed) {
          seen.add(n);
          q.add(n);
        }
      }
    }
    return out;
  }
  // Over a gap: a wet ribbon bridge from the thrower to the target along a straight line.
  final dx = (target.x - from.x).sign;
  final dy = (target.y - from.y).sign;
  final straight = target.x == from.x || target.y == from.y;
  final cells = <Cell>[];
  if (straight) {
    var x = from.x + dx;
    var y = from.y + dy;
    while (true) {
      final c = cellAt(b, x, y);
      if (c == null) break;
      if (!floorExists(b, c) && c.obj == null) cells.add(c);
      if (x == target.x && y == target.y) break;
      x += dx;
      y += dy;
    }
  } else {
    cells.add(target);
  }
  for (var i = 0; i < cells.length; i++) {
    final c = cells[i];
    if (c.bridge && c.ink > 0) continue;
    c.bridge = true;
    c.ink = 1;
    c.inkAge = -i * 0.08;
    c.z = fromZ;
    out.add(c);
  }
  return out;
}

List<Cell> applyPulse(Board b, GridPos at) {
  final out = <Cell>[];
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      final c = cellAt(b, at.x + dx, at.y + dy);
      if (c != null) out.addAll(flood(b, c));
    }
  }
  return out;
}

/// Wet ink near NERO hardens. Ink locked on an open Memory tile repairs the past:
/// the tile becomes real stone in the Now layer.
List<Cell> applyLock(Board b, GridPos at, int radius, double seconds) {
  final locked = <Cell>[];
  for (final c in b.cells) {
    if (chebyshev(c, at) > radius || c.ink != 1 || c.inkAge < 0) continue;
    if (c.floor == 'memory' && c.revealed) {
      c.floor = 'stone';
      c.fixed = true;
      c.revealed = false;
      c.ink = 0;
      b.flags['bridge'] = true;
    } else {
      c.ink = 2;
      c.inkT = seconds;
    }
    locked.add(c);
  }
  return locked;
}

// ---------- MOMO ----------
List<Cell> sweepCells(Board b, GridPos from, String dir) {
  final d = dirs[dir]!;
  final out = <Cell>[];
  for (var i = 1; i <= 3; i++) {
    final c = cellAt(b, from.x + d[0] * i, from.y + d[1] * i);
    if (c != null) out.add(c);
  }
  return out;
}

double sweepScore(Board b, GridPos from, String dir) {
  // Old hardened ink counts a little more, so a tie goes to clearing a plug.
  return sweepCells(b, from, dir).fold(
      0.0,
      (n, c) =>
          n +
          (c.plug ? 1.25 : (c.ink > 0 && c.ghostT <= 0 ? 1 : 0)) +
          (b.mites.any((m) => !m.gone && m.x == c.x && m.y == c.y) ? 1.5 : 0));
}

String bestSweepDir(Board b, GridPos from, String dir) {
  var best = dir;
  var score = sweepScore(b, from, dir);
  for (final k in dirKeys) {
    final s = sweepScore(b, from, k);
    if (s > score) {
      best = k;
      score = s;
    }
  }
  return best;
}

class SweepResult {
  final List<EchoEntry> erased;
  final List<Cell> flowed;
  int dust;
  int mites = 0;
  SweepResult(this.erased, this.flowed) : dust = erased.length;
}

/// Erase ink in a line; every erased tile gives one Memory Dust and is remembered for Rewind.
/// Freshly swept ink stays dry for a moment; a cleared plug lets nearby ink flow on.
SweepResult applySweep(Board b, GridPos from, String dir) {
  final erased = <EchoEntry>[];
  final opened = <Cell>[];
  var bonus = 0;
  var shooed = 0;
  for (final c in sweepCells(b, from, dir)) {
    for (final m in b.mites) {
      if (!m.gone && m.x == c.x && m.y == c.y) {
        m.gone = true;
        shooed++;
      }
    }
    if (c.ghostT > 0) continue;
    if (c.smudge) {
      bonus++;
      c.smudge = false;
    }
    if (c.plug || c.ink > 0) {
      erased.add(EchoEntry(x: c.x, y: c.y, ink: c.plug ? 1 : c.ink, bridge: c.bridge, z: c.z));
      if (c.plug) {
        opened.add(c);
      } else {
        c.dryT = 1.2;
      }
      c.plug = false;
      c.ink = 0;
      c.inkT = 0;
      if (c.bridge) c.bridge = false;
    }
  }
  if (erased.isNotEmpty) b.echo = erased;
  final flowed = <Cell>[];
  for (final c in opened) {
    Cell? src;
    for (final k in dirKeys) {
      final n = neighbor(b, c, k);
      if (n != null && n.carved && n.ink > 0 && n.dryT <= 0 && n.z >= c.z && floorExists(b, n)) {
        src = n;
        break;
      }
    }
    if (src != null && c.ink == 0) flowed.addAll(flood(b, c));
  }
  final res = SweepResult(erased, flowed);
  res.dust += bonus + shooed;
  res.mites = shooed;
  return res;
}

List<Cell> applyReveal(Board b, GridPos at, int radius, double seconds) {
  b.reveal = Reveal(t: seconds, x: at.x, y: at.y, r: radius.toDouble());
  final found = <Cell>[];
  for (final c in b.cells) {
    final d = math.sqrt(math.pow(c.x - at.x, 2) + math.pow(c.y - at.y, 2));
    if (d > radius + 0.25) continue;
    if (c.floor == 'memory') c.revealed = true;
    if (c.frag != null && !c.frag!.seen) {
      c.frag!.seen = true;
      found.add(c);
    }
  }
  return found;
}

class MachineNear {
  final Cell cell;
  final bool locked;
  const MachineNear(this.cell, this.locked);
}

MachineNear? dustMachineNear(Board b, GridPos at) {
  for (final c in b.cells) {
    final o = c.obj;
    if (o == null || (o.type != 'pump' && o.type != 'core') || o.paid) continue;
    if (chebyshev(c, at) <= 1) {
      final locked = o.type == 'core' && !b.flag('seals');
      return MachineNear(c, locked);
    }
  }
  return null;
}

void applyRecycle(Board b, Cell cell) {
  final o = cell.obj!;
  o.paid = true;
  o.on = true;
  o.t = 0;
  if (o.link != null) b.latched[o.link!] = true;
  b.flags['pump'] = true;
}

List<Cell> applyRewind(Board b, double seconds) {
  final out = <Cell>[];
  for (final e in b.echo) {
    final c = cellAt(b, e.x, e.y);
    if (c == null || c.ink > 0) continue;
    c.ink = e.ink;
    c.inkT = e.ink == 2 ? seconds : 0;
    c.ghostT = seconds;
    c.inkAge = 0;
    if (e.bridge) {
      c.bridge = true;
      c.z = e.z;
    }
    out.add(c);
  }
  b.echo = [];
  return out;
}

// ---------- per-frame timers ----------
class BoardEvents {
  bool closed = false;
  final List<Cell> unlocked = [];
  final List<Cell> bitten = [];
  bool cycled = false;
}

bool _miteCanEnter(Board b, Cell? n) =>
    n != null && n.carved && !n.plug && n.ink < 2 && floorExists(b, n) && !b.mites.any((m) => !m.gone && m.x == n.x && m.y == n.y);

/// One mite action: eat the wet ink under it, or crawl on along the carving,
/// preferring ink ahead. Locked (solid) ink is too hard: a mite on it freezes.
Cell? _tickMite(Board b, Mite m) {
  final here = cellAt(b, m.x, m.y)!;
  m.frozen = here.ink >= 2;
  if (m.frozen) return null;
  if (here.ink == 1 && here.inkAge >= 0 && here.ghostT <= 0) {
    here.ink = 0;
    here.dryT = 0.6;
    return here;
  }
  final order = [m.dir, ...dirKeys.where((k) => k != m.dir && k != opposite4(m.dir)), opposite4(m.dir)];
  String? pick;
  for (final k in order) {
    final n = neighbor(b, here, k);
    if (_miteCanEnter(b, n) && n!.ink == 1) {
      pick = k;
      break;
    }
  }
  pick ??= order.cast<String?>().firstWhere((k) => _miteCanEnter(b, neighbor(b, here, k!)), orElse: () => null);
  if (pick != null) {
    final n = neighbor(b, here, pick)!;
    m.dir = pick;
    m.x = n.x;
    m.y = n.y;
  }
  return null;
}

String opposite4(String d) => const {'xp': 'xn', 'xn': 'xp', 'yp': 'yn', 'yn': 'yp'}[d]!;

BoardEvents tickBoard(Board b, double dt) {
  final events = BoardEvents();
  for (final c in b.cells) {
    if (c.inkAge < 1) c.inkAge += dt;
    if (c.dryT > 0) c.dryT = math.max(0, c.dryT - dt);
    if (c.ink == 2 && c.inkT > 0) {
      c.inkT -= dt;
      if (c.inkT <= 0) {
        c.ink = 1;
        events.unlocked.add(c);
      }
    }
    if (c.ghostT > 0) {
      c.ghostT -= dt;
      if (c.ghostT <= 0) {
        c.ghostT = 0;
        c.ink = 0;
        c.inkT = 0;
        if (c.bridge) c.bridge = false;
      }
    }
    if (c.blankT > 0) c.blankT = math.max(0, c.blankT - dt);
    final up = c.floor == 'lift' ? (b.link(c.link) ? 1.0 : 0.0) : 1.0;
    c.rise += (up - c.rise) * math.min(1, dt * 10);
    if (c.obj != null) c.obj!.t += dt;
  }
  for (final m in b.mites) {
    if (m.gone) {
      m.goneT += dt;
      continue;
    }
    m.px += (m.x - m.px) * math.min(1, dt * 8);
    m.py += (m.y - m.py) * math.min(1, dt * 8);
    m.t += dt;
    if (m.t >= b.miteStep) {
      m.t = 0;
      final eaten = _tickMite(b, m);
      if (eaten != null) {
        events.bitten.add(eaten);
        b.flags['bitten'] = true;
      }
    }
  }
  if (b.memoryCycle > 0) {
    b.cycleT += dt;
    if (b.cycleT >= b.memoryCycle) {
      b.cycleT = 0;
      b.memoryPhase = !b.memoryPhase;
      events.cycled = true;
      for (final c in b.cells) {
        if (c.floor == 'memory') {
          c.revealed = b.memoryPhase;
          if (!b.memoryPhase) c.ink = 0;
        }
      }
    }
  }
  if (b.reveal.t > 0) {
    b.reveal.t -= dt;
    if (b.reveal.t <= 0) {
      b.reveal.t = 0;
      events.closed = true;
      for (final c in b.cells) {
        if (c.floor == 'memory' && c.revealed && !b.memoryPhase) {
          c.revealed = false;
          c.ink = 0;
        }
      }
    }
  }
  return events;
}
