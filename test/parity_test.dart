// Parity: the Flutter port must play exactly like the original JavaScript game.
//
// test/parity/script.json is a seeded input script (stick, keys, every skill,
// jump, swap, portrait holds, pause/resume) over all five stages.
// test/parity/js_trace.json.gz is the state trace the ORIGINAL game.js logic
// produced for that script (recorded headless in Node). This test replays the
// same script through the Dart Game and compares every snapshot field.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbound/game/game.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<String> _keys(Map<String, bool> m) => (m.keys.where((k) => m[k] == true).toList())..sort();

Map<String, Object?> snap(Game game, int seg, int f) {
  final s = game.state;
  final b = s.board!;
  return {
    'seg': seg,
    'f': f,
    'time': s.time,
    'screen': s.screen,
    'active': s.active,
    'ink': s.ink,
    'dust': s.dust,
    'dustGot': s.dustGot,
    'falls': s.falls,
    'desat': s.desat,
    'showMemory': s.showMemory,
    'objectivesOpen': s.objectivesOpen,
    'toast': s.toast != null ? [s.toast!.text, s.toast!.who, s.toast!.t] : null,
    'aim': s.aim != null ? [s.aim!.x, s.aim!.y] : null,
    'aimView': s.aimView != null ? [s.aimView!.kind, s.aimView!.cells.map((c) => [c.x, c.y, c.z]).toList()] : null,
    'objectiveDone': s.objectiveDone,
    'disabled': ['primary', 'a', 'b'].map((k) => s.disabled[k] ?? false).toList(),
    'recycleHere': s.recycleHere != null ? [s.recycleHere!.cost, s.recycleHere!.locked] : null,
    'chars': ['nero', 'momo'].map((id) {
      final c = s.chars[id]!;
      return [c.x, c.y, c.z, c.px, c.py, c.pz, c.mode, c.modeT, c.dir, c.anim, c.animT, c.waiting, c.arc, c.safe.x, c.safe.y, c.flash];
    }).toList(),
    'links': _keys(b.links),
    'latched': _keys(b.latched),
    'flags': _keys(b.flags),
    'reveal': [b.reveal.t, b.reveal.x, b.reveal.y, b.reveal.r],
    'echo': b.echo.map((e) => [e.x, e.y, e.ink, e.bridge, e.z]).toList(),
    'cells': b.cells
        .map((c) => [
              c.floor, c.z, c.carved, c.plug, c.ink, c.inkT, c.inkAge, c.ghostT, c.dryT, c.bridge, c.revealed, c.fixed, c.blankT, c.rise,
              c.obj != null ? [c.obj!.type, c.obj!.on, c.obj!.paid, c.obj!.t] : null,
              c.frag != null ? [c.frag!.seen, c.frag!.found] : null,
            ])
        .toList(),
    'blank': s.blank != null
        ? [s.blank!.phase, s.blank!.t, s.blank!.next, s.blank!.band != null ? [s.blank!.band!.axis, s.blank!.band!.i] : null, s.blank!.count, s.blank!.anim, s.blank!.animT, s.blank!.gone]
        : null,
    'win': s.win != null ? [s.win!.t, s.win!.stars, s.win!.frag, s.win!.restored, s.win!.shown] : null,
    'spread': s.spread,
    'fx': s.fx.map((x) => [x.name, x.x, x.y, x.z, x.size, x.t, x.dur, x.ground, x.lift]).toList(),
    'ribbons': s.ribbons.map((r) => [r.fx, r.fy, r.fz, r.tx, r.ty, r.tz, r.t]).toList(),
    'tips': _keys(s.tips),
    'progress': [
      s.progress.restored,
      (s.progress.stages.keys.toList()..sort()).map((k) {
        final r = s.progress.stages[k]!;
        return [k, r.stars, r.frag, r.cleared];
      }).toList(),
    ],
  };
}

/// Deep compare with a float tolerance; returns the path of the first difference.
String? diff(Object? a, Object? b, String path) {
  if (a is num && b is num) return (a - b).abs() <= 1e-6 ? null : '$path: js=$a dart=$b';
  if (a is List && b is List) {
    if (a.length != b.length) return '$path: length js=${a.length} dart=${b.length}  js=$a  dart=$b';
    for (var i = 0; i < a.length; i++) {
      final d = diff(a[i], b[i], '$path[$i]');
      if (d != null) return d;
    }
    return null;
  }
  if (a is Map && b is Map) {
    for (final k in a.keys) {
      final d = diff(a[k], b[k], '$path.$k');
      if (d != null) return d;
    }
    return null;
  }
  return a == b ? null : '$path: js=$a dart=$b';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Flutter port replays the original JS game state frame by frame', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final script = jsonDecode(File('test/parity/script.json').readAsStringSync()) as Map<String, dynamic>;
    final golden = jsonDecode(utf8.decode(gzip.decode(File('test/parity/js_trace.json.gz').readAsBytesSync()))) as List;

    late Game game;
    await tester.runAsync(() async {
      game = await Game.create();
      await game.loadArt();
    });
    // The golden trace covers the original five stages (Taman Bawah). Later
    // GDD v0.2 stages are new content the JS game never had.
    game.levelList.removeRange(5, game.levelList.length);
    expect(game.state.ready, isTrue, reason: game.state.loadError);

    final dt = (script['dt'] as num).toDouble();
    final every = script['every'] as int;
    final input = game.input;
    var gi = 0;
    final segments = (script['segments'] as List).cast<Map<String, dynamic>>();
    for (var si = 0; si < segments.length; si++) {
      final seg = segments[si];
      game.loadLevel(seg['level'] as int);
      input.stickDir = null;
      input.keys = [];
      input.buffer = null;
      input.hold = null;
      final events = (seg['events'] as List).cast<List>();
      var ei = 0;
      for (var f = 0; f < (seg['frames'] as int); f++) {
        while (ei < events.length && events[ei][0] == f) {
          final e = events[ei++];
          final kind = e[1] as String;
          final v = e[2] as String?;
          switch (kind) {
            case 'stick':
              input.stickDir = v;
            case 'key':
              input.buffer = MoveBuffer(v!, 0.3);
            case 'cmd':
              input.queue.add(v!);
            case 'holdStart':
              input.hold = Hold(v!);
            case 'holdEnd':
              final h = input.hold;
              if (h != null && h.char == v) {
                if (!h.done) input.queue.add('select:$v');
                input.hold = null;
              }
          }
        }
        game.update(dt);
        if (f % every == 0) {
          final want = golden[gi++] as Map<String, dynamic>;
          final got = jsonDecode(jsonEncode(snap(game, si, f)));
          final d = diff(want, got, 'seg $si (level ${seg['level'] + 1}) frame $f');
          if (d != null) fail('Diverged from the original game: $d');
        }
      }
    }
    expect(gi, golden.length);
  });
}
