// Campaign: every GDD v0.2 stage of World 1 (1-6 .. 1-15 and the Penjaga Gir
// Kosong boss) is played to a win through the real Game, with the same
// commands the HUD sends. A small path-finder walks the leader tile by tile.
import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbound/game/board.dart';
import 'package:inkbound/game/chars.dart';
import 'package:inkbound/game/game.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Driver {
  final Game g;
  Driver(this.g);
  static const dt = 1 / 60;

  Board get b => g.state.board!;
  Char get lead => g.leader();

  void frames(int n) {
    for (var i = 0; i < n; i++) {
      g.update(dt);
    }
  }

  void wait(double seconds) => frames((seconds / dt).round());

  bool waitUntil(bool Function() f, {double max = 20}) {
    for (var i = 0; i < max / dt; i++) {
      if (f()) return true;
      g.update(dt);
    }
    return f();
  }

  void settle() => waitUntil(() => lead.mode == 'idle', max: 4);

  void select(String id) {
    g.input.queue.add('select:$id');
    frames(2);
    settle();
  }

  /// Fire a skill slot, optionally aimed at a tile, and wait for it to finish.
  void skill(String slot, [int? x, int? y]) {
    settle();
    if (x != null) g.state.aim = Pt(x, y!);
    g.input.queue.add(slot);
    frames(2);
    expect(lead.mode, 'act', reason: '${g.state.levelName}: $slot at ($x,$y) was refused (${g.state.toast?.text})');
    settle();
  }

  bool _free(Cell c) => !g.state.chars.values.any((o) => o != lead && o.x == c.x && o.y == c.y);

  /// Breadth-first over the board as it is right now: steps, jumps up one, and
  /// jumps over one-tile gaps.
  List<(String, bool)>? _path(int tx, int ty) {
    final start = cellAt(b, lead.x, lead.y)!;
    final prev = <Cell, (Cell, String, bool)?>{start: null};
    final q = Queue<Cell>()..add(start);
    Cell? goal;
    while (q.isNotEmpty) {
      final c = q.removeFirst();
      if (c.x == tx && c.y == ty) {
        goal = c;
        break;
      }
      for (final k in dirKeys) {
        final d = dirs[k]!;
        final n = cellAt(b, c.x + d[0], c.y + d[1]);
        if (n != null && walkable(b, n)) {
          final dz = n.z - c.z;
          // a plain step may swap places with the partner; jumps may not land on them
          if ((dz == 0 || dz == -1) && !prev.containsKey(n)) {
            prev[n] = (c, k, false);
            q.add(n);
          } else if (dz == 1 && !prev.containsKey(n) && _free(n)) {
            prev[n] = (c, k, true);
            q.add(n);
          }
        } else {
          final n2 = cellAt(b, c.x + d[0] * 2, c.y + d[1] * 2);
          if (n2 != null && walkable(b, n2) && n2.z - c.z <= 0 && n2.z - c.z >= -2 && !prev.containsKey(n2) && _free(n2)) {
            prev[n2] = (c, k, true);
            q.add(n2);
          }
        }
      }
    }
    if (goal == null) return null;
    final moves = <(String, bool)>[];
    var c = goal;
    while (prev[c] != null) {
      final p = prev[c]!;
      moves.insert(0, (p.$2, p.$3));
      c = p.$1;
    }
    return moves;
  }

  /// Walk the leader to (x, y), re-planning after every move.
  void walkTo(int x, int y, {int maxMoves = 60}) {
    for (var i = 0; i < maxMoves; i++) {
      settle();
      if (g.state.win != null) return;
      if (lead.x == x && lead.y == y) return;
      var path = _path(x, y);
      if (path == null) {
        // The board may be mid-change (an erased row, a lift on its way): give it a moment.
        waitUntil(() => _path(x, y) != null, max: 4);
        path = _path(x, y);
      }
      if (path == null) {
        fail('${g.state.levelName}: no path from (${lead.x},${lead.y}) to ($x,$y)');
      }
      final (dir, jump) = path.first;
      if (jump) {
        g.input.stickDir = dir;
        g.input.queue.add('jump');
        frames(2);
        g.input.stickDir = null;
      } else {
        g.input.buffer = MoveBuffer(dir, 0.3);
        frames(2);
      }
      waitUntil(() => lead.mode == 'idle' || g.state.win != null, max: 3);
    }
    if (g.state.win == null) expect([lead.x, lead.y], [x, y], reason: '${g.state.levelName}: walk');
  }

  void expectWin() {
    waitUntil(() => g.state.win != null, max: 3);
    expect(g.state.win, isNotNull, reason: '${g.state.levelName}: not won (lead at ${lead.x},${lead.y}, toast ${g.state.toast?.text})');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Game game;
  late Driver d;

  setUpAll(() async {});

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      game = await Game.create();
      await game.loadArt();
    });
    d = Driver(game);
  }

  int indexOf(String id) => game.levelList.indexWhere((l) => l['id'] == id);

  void play(String id) {
    game.loadLevel(indexOf(id));
    d.frames(2);
  }

  testWidgets('World 1 has three areas, a bonus area and nineteen stages', (tester) async {
    await boot(tester);
    expect(game.levelList.length, 19);
    final areas = game.levelList.map((l) => l['area']).toSet();
    expect(areas, {'taman_bawah', 'menara_gir', 'kebun_langit', 'jejak_ungu'});
    expect(game.groups.length, 7);
    final m = game.mapData();
    expect(m.worlds.length, 7);
    expect(m.worlds.where((w) => w.playable).length, 1);
  });

  testWidgets('1-6 Gigi yang Berputar', (tester) async {
    await boot(tester);
    play('lv_6');
    d.walkTo(5, 2);
    d.waitUntil(() => (game.follower().x - 5).abs() + (game.follower().y - 2).abs() <= 1, max: 3);
    d.skill('primary', 4, 3);
    d.wait(0.4);
    expect(d.b.flag('rotor'), isTrue);
    d.walkTo(8, 2);
    d.waitUntil(() => game.follower().x == 7 && game.follower().y == 2, max: 4);
    d.skill('primary', 7, 3);
    d.wait(0.4);
    d.walkTo(8, 0);
    d.wait(0.5);
    d.walkTo(7, 0);
    d.expectWin();
    expect(game.state.win!.stars, [true, true, true]);
    expect(game.state.win!.crown, isTrue);
  });

  testWidgets('1-7 Tekanan Ganda', (tester) async {
    await boot(tester);
    play('lv_7');
    d.skill('primary', 5, 5);
    d.select('momo');
    d.walkTo(5, 5);
    d.skill('primary', 5, 4);
    d.wait(0.6);
    expect(d.b.flag('valve'), isTrue);
    d.walkTo(1, 4);
    game.toggleWait('momo');
    d.select('nero');
    d.walkTo(5, 1);
    d.select('momo');
    d.walkTo(4, 1);
    d.select('nero');
    d.walkTo(5, 0);
    d.walkTo(4, 0);
    d.expectWin();
    expect(game.state.win!.stars, [true, true, true]);
  });

  testWidgets('1-8 Tungau di Pipa', (tester) async {
    await boot(tester);
    play('lv_8');
    d.skill('primary', 5, 3);
    d.wait(0.5);
    d.skill('b');
    d.walkTo(6, 0);
    d.expectWin();
    expect(game.state.win!.stars[0], isTrue);
  });

  testWidgets('1-9 Gema Pertama', (tester) async {
    await boot(tester);
    play('lv_9');
    d.skill('primary', 4, 4);
    d.wait(0.6);
    d.select('momo');
    d.walkTo(5, 4);
    d.skill('primary', 4, 4);
    d.walkTo(2, 4);
    d.skill('primary', 1, 4);
    expect(game.state.dust, 5);
    d.walkTo(4, 5);
    d.skill('b');
    expect(d.b.flag('pump'), isTrue);
    d.select('nero');
    d.walkTo(4, 3);
    d.select('momo');
    d.skill('b'); // Rewind: the valve's echo opens the gate for a moment
    d.select('nero');
    d.walkTo(6, 0);
    d.walkTo(7, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-10 Jantung Menara', (tester) async {
    await boot(tester);
    play('lv_10');
    d.skill('primary', 4, 5);
    d.wait(0.5);
    d.skill('b');
    d.select('momo');
    d.walkTo(3, 5);
    d.skill('primary', 2, 5);
    d.wait(0.5);
    expect(d.b.flag('valve'), isTrue);
    d.skill('b');
    d.select('nero');
    d.walkTo(6, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-11 Pulau Terapung', (tester) async {
    await boot(tester);
    play('lv_11');
    d.select('momo');
    d.walkTo(2, 5);
    d.skill('primary', 1, 5);
    d.walkTo(2, 3);
    d.skill('a');
    d.select('nero');
    d.skill('primary', 3, 3);
    d.wait(0.4);
    d.skill('b');
    expect(d.b.flag('bridge'), isTrue);
    d.walkTo(7, 3);
    d.skill('primary', 7, 1);
    d.wait(0.4);
    d.skill('b');
    d.walkTo(7, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-12 Air Terjun Tinta', (tester) async {
    await boot(tester);
    play('lv_12');
    d.walkTo(4, 0);
    d.skill('primary', 5, 0);
    d.wait(0.6);
    d.select('momo');
    d.walkTo(5, 4);
    d.skill('primary', 5, 5);
    d.wait(0.8);
    expect(d.b.flag('valve'), isTrue);
    d.select('nero');
    d.walkTo(7, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-13 Katup Rakus', (tester) async {
    await boot(tester);
    play('lv_13');
    d.skill('primary', 2, 4);
    d.wait(0.6);
    d.select('momo');
    d.walkTo(0, 4);
    d.skill('primary', 1, 4);
    expect(game.state.dust, 3);
    d.walkTo(2, 4);
    d.skill('b');
    expect(game.state.dust, 0);
    d.walkTo(3, 4);
    d.skill('primary', 4, 4);
    d.walkTo(3, 2);
    d.skill('a');
    d.select('nero');
    d.skill('primary', 4, 2);
    d.wait(0.4);
    d.skill('b');
    d.walkTo(7, 0);
    d.walkTo(8, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-14 Taman yang Diingat', (tester) async {
    await boot(tester);
    play('lv_14');
    d.walkTo(1, 2);
    d.waitUntil(() => d.b.memoryPhase, max: 6);
    d.walkTo(6, 2);
    d.waitUntil(() => !d.b.memoryPhase, max: 6);
    d.walkTo(9, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
    expect(game.state.win!.crown, isTrue);
  });

  testWidgets('1-15 Gerbang Warna', (tester) async {
    await boot(tester);
    play('lv_15');
    d.walkTo(1, 4);
    d.skill('primary', 1, 3);
    d.wait(0.4);
    d.walkTo(3, 4);
    d.skill('primary', 4, 4);
    d.wait(0.4);
    d.skill('b');
    d.select('momo');
    d.walkTo(3, 4);
    d.skill('primary', 4, 4);
    expect(game.state.dust, greaterThanOrEqualTo(3));
    d.select('nero');
    d.walkTo(8, 2);
    d.select('momo');
    d.walkTo(7, 2);
    d.skill('a');
    d.select('nero');
    d.skill('primary', 8, 1);
    d.wait(0.4);
    d.skill('b');
    d.select('momo');
    d.skill('b');
    expect(d.b.flag('pump'), isTrue);
    d.select('nero');
    d.walkTo(9, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('Boss: Penjaga Gir Kosong, three phases', (tester) async {
    await boot(tester);
    play('lv_boss1');
    expect(game.state.blank!.kind, 'gir');
    // MOMO gathers Dust from the old ink on both edges first.
    d.select('momo');
    d.walkTo(0, 2);
    d.skill('primary', 0, 3);
    d.walkTo(8, 2);
    d.skill('primary', 8, 3);
    expect(game.state.dust, 8);
    d.select('nero');

    // Lock every live seal; re-plan after each one since the warden erases rows.
    for (var guard = 0; guard < 60 && !d.b.flag('seals'); guard++) {
      final live = d.b.cells.where((c) => c.obj?.type == 'seal' && sealLive(d.b, c.obj!) && !c.obj!.on).toList();
      if (live.isEmpty) {
        d.wait(0.5);
        continue;
      }
      if (game.state.ink < 40) {
        d.walkTo(3, 3);
        d.waitUntil(() => game.state.ink >= 99, max: 4);
      }
      final s = live.first;
      // stand right next to the seal (on plain stone)
      final spots = [for (final k in dirKeys) cellAt(d.b, s.x + dirs[k]![0], s.y + dirs[k]![1])]
          .whereType<Cell>()
          .where((c) => c.floor == 'stone' && c.obj == null && !c.carved)
          .toList();
      final spot = spots.isNotEmpty ? spots.first : cellAt(d.b, s.x, s.y + (s.y == 0 ? 1 : -1))!;
      d.waitUntil(() => game.state.blank!.phase != 'telegraph', max: 3);
      d.walkTo(spot.x, spot.y);
      d.settle();
      if (game.state.blank!.phase == 'telegraph') continue;
      d.g.state.aim = Pt(s.x, s.y);
      d.g.input.queue.add('primary');
      d.frames(2);
      d.settle();
      d.wait(0.2);
      d.g.input.queue.add('b');
      d.frames(2);
      d.settle();
      d.wait(0.3);
    }
    expect(d.b.flag('seals'), isTrue, reason: 'seal phase ${d.b.sealPhase}');
    expect(d.b.sealPhase, 3);
    d.select('momo');
    d.walkTo(4, 5);
    d.skill('b'); // Recycle 5 Dust into the core
    expect(game.state.blank!.phase, 'sealed');
    d.select('nero');
    d.walkTo(4, 1);
    d.expectWin();
    expect(game.state.win!.restored, isTrue);
  });

  testWidgets('1-B1 Kebun Rahasia', (tester) async {
    await boot(tester);
    play('lv_b1');
    d.select('momo');
    d.walkTo(3, 4);
    d.skill('primary', 3, 3);
    expect(game.state.dust, greaterThanOrEqualTo(1));
    d.select('nero');
    d.skill('primary', 5, 3);
    d.wait(0.8);
    expect(d.b.flag('valve'), isTrue);
    d.walkTo(6, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
  });

  testWidgets('1-B2 Jam Pasir', (tester) async {
    await boot(tester);
    play('lv_b2');
    d.walkTo(1, 1);
    void edge(bool memory) {
      d.waitUntil(() => d.b.memoryPhase != memory, max: 8);
      d.waitUntil(() => d.b.memoryPhase == memory, max: 8);
    }
    edge(true);
    d.walkTo(4, 1);
    edge(false);
    d.walkTo(8, 1);
    edge(true);
    d.walkTo(11, 1);
    d.walkTo(12, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
    expect(game.state.win!.crown, isTrue);
  });

  testWidgets('1-B3 Kanvas Kecil', (tester) async {
    await boot(tester);
    play('lv_b3');
    d.select('momo');
    d.walkTo(2, 3);
    d.skill('primary', 2, 2);
    expect(game.state.dust, 2);
    d.select('nero');
    d.walkTo(3, 3);
    d.skill('primary', 3, 2);
    d.wait(0.8);
    expect(d.b.flag('valve'), isTrue);
    d.walkTo(3, 0);
    d.expectWin();
    expect(game.state.win!.stars.take(2), [true, true]);
    expect(game.state.win!.crown, isTrue);
  });
}
