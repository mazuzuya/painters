import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbound/game/chars.dart';
import 'package:inkbound/game/game.dart';
import 'package:inkbound/game/canvas2d.dart';
import 'package:inkbound/game/sprites.dart';
import 'package:inkbound/ui/game_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('rear air poses follow each movement phase in both rear directions', () {
    final ch = Char('momo', 0, 0, 0)..moveDur = 0.4;
    for (final dir in ['xn', 'yn']) {
      ch.dir = dir;
      for (final (anim, time) in [('jump', 0.11), ('fall', 0.31), ('land', 0.11)]) {
        ch
          ..anim = anim
          ..modeT = time;
        expect(rearAirProgress(ch), closeTo(0.5, 0.0001));
      }
    }
    ch.dir = 'xp';
    expect(rearAirProgress(ch), isNull);
    ch
      ..dir = 'xn'
      ..anim = 'void_fall';
    expect(rearAirProgress(ch), isNull);
  });

  testWidgets('boots past the loading cover into a playable stage with its HUD', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GameView(audio: false))));
      expect(find.byKey(const ValueKey('loading-logo')), findsOneWidget); // loading cover
      // Real time for asset loading and image decoding.
      for (var i = 0; i < 100 && find.byKey(const ValueKey('loading-logo')).evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    // A few frames of the loop.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byKey(const ValueKey('loading-logo')), findsNothing);
    expect(find.text('1-1'), findsOneWidget); // stage pill
    expect(find.text('Lompat'), findsOneWidget); // jump button
    expect(find.text('Ink Thread'), findsOneWidget); // NERO's primary skill
    expect(find.text('Tukar'), findsOneWidget);
    expect(find.text('Taman yang Lupa'), findsOneWidget); // objectives panel
    expect(find.text('100%'), findsOneWidget); // ink pill
    expect(tester.takeException(), isNull);

    // Swap to MOMO with Q: the skill buttons follow the active character.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Clean Sweep'), findsOneWidget);
    expect(find.text('Echo Reveal'), findsOneWidget);

    // Pause with Escape shows the pause screen; Escape again closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Jeda'), findsOneWidget);
    expect(find.text('Ulangi'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Jeda'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('game loads every image and frame sheet from assets/', (tester) async {
    SharedPreferences.setMockInitialValues({});
    late Game game;
    await tester.runAsync(() async {
      game = await Game.create();
      await game.loadArt();
    });
    expect(game.state.loadError, isNull);
    expect(game.state.ready, isTrue);
    final sp = game.sprites!;
    // Start-up keeps stage-only and unused sheets out of memory.
    expect(sp.has('INK_PENJAGA_GIR_KOSONG'), isFalse);
    expect(sp.has('INK_KUTU_AGUNG'), isFalse);
    expect(sp.has('NERO_SHEET'), isTrue);
    await tester.runAsync(() => sp.ensure(sp.allKeys));
    // 33 from assets/json/assets.json + 17 GDD v0.2 sheets in assets/inkbound/sprites
    expect(sp.images.length, 33 + inkboundSheets.length);
    for (final g in ['nero', 'momo']) {
      for (final a in ['idle', 'walk', 'jump', 'fall', 'land', 'idle_back', 'walk_back', 'void_fall', 'respawn', 'swap_in', 'victory', 'wait']) {
        expect(sp.anim(g, a), isNotNull, reason: '$g:$a');
      }
      for (final name in ['jump_back', 'fall_back', 'land_back']) {
        final anim = sp.anim(g, name)!;
        expect(anim.frames, hasLength(4), reason: '$g:$name');
        expect(anim.frames.map((frame) => frame.crop).toSet(), hasLength(4));
        expect(anim.loop, isFalse);
        for (final frame in anim.frames) {
          expect(frame.content, isNotNull, reason: frame.name);
          expect(frame.anchor, isNotNull, reason: frame.name);
          expect(frame.source.contains(frame.anchor!), isTrue, reason: frame.name);
          expect(frame.crop.right, lessThanOrEqualTo(anim.img.width / (imageScale[anim.img] ?? 1.0) + 0.5));
          expect(frame.crop.bottom, lessThanOrEqualTo(anim.img.height / (imageScale[anim.img] ?? 1.0) + 0.5));
        }
      }
    }
    for (final (group, name) in [
      ('momo', 'walk_back'),
      ('nero', 'refill'),
      ('blank', 'hover'),
    ]) {
      final anim = sp.anim(group, name)!;
      expect(anim.frames, hasLength(10), reason: '$group:$name');
      for (final frame in anim.frames) {
        expect(frame.content, isNotNull, reason: frame.name);
        expect(frame.anchor, isNotNull, reason: frame.name);
        expect(frame.source.right, lessThanOrEqualTo(anim.img.width / (imageScale[anim.img] ?? 1.0) + 0.5));
        expect(frame.source.bottom, lessThanOrEqualTo(anim.img.height / (imageScale[anim.img] ?? 1.0) + 0.5));
      }
    }
    for (final n in ['portrait_nero', 'portrait_momo', 'star', 'star_empty', 'ink_vial', 'dust', 'swap', 'jump']) {
      expect(sp.atlas('UI_ICONS', n), isNotNull, reason: n);
    }
    for (final n in ['valve', 'gear', 'portal', 'portal_closed', 'pump', 'seal', 'gate', 'plate', 'fragment', 'old_ink', 'ink_well', 'ink_well_dry']) {
      expect(sp.atlas('PROPS_ATLAS', n), isNotNull, reason: n);
    }
    // GDD v0.2 art wired into the game
    expect(sp.atlas(inkKey('creatures'), 'noda'), isNotNull);
    expect(sp.atlas(inkKey('puzzle_props'), 'gear_90'), isNotNull);
    expect(sp.atlas(inkKey('npc_easel'), 'tuan_gir'), isNotNull);
    expect(sp.anim('hazard', 'tungau_kosong'), isNotNull);
    for (final ph in ['phase_1', 'phase_2', 'phase_3']) {
      expect(sp.anim('gir', ph), isNotNull, reason: ph);
    }
    expect(game.levels().length, 19);
    expect(game.state.stageLabel, '1-1');
    // every area painting and boss-phase painting the levels point at exists
    await tester.runAsync(() async {
      for (final g in game.groups) {
        for (final a in (g['areas'] as List)) {
          final img = (a as Map)['image'] as String;
          expect((await rootBundle.load(img)).lengthInBytes, greaterThan(1000), reason: img);
        }
      }
      for (var ph = 1; ph <= 3; ph++) {
        final img = 'assets/inkbound/boss_phases/penjaga_gir_kosong_$ph.webp';
        expect((await rootBundle.load(img)).lengthInBytes, greaterThan(1000), reason: img);
      }
    });
  });
}
