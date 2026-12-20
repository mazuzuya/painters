// INKBOUND – The Lost Pigments. Game composes the board, characters,
// renderer, HUD and sound, and owns the state plus the init/update hooks the
// frame loop drives. Every action is a named method on the game.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio.dart';
import 'blank.dart';
import 'board.dart';
import 'chars.dart';
import 'game_state.dart';
import 'iso.dart';
import 'render.dart';
import 'sprites.dart';
import 'tweaks.dart';

const String _saveKey = 'inkbound.gameState';

class Hold {
  final String char;
  double t = 0;
  bool done = false;
  Hold(this.char);
}

class MoveBuffer {
  final String dir;
  double t;
  MoveBuffer(this.dir, this.t);
}

/// What the HUD records; update() acts on it.
class GameInput {
  String? stickDir;
  List<String> keys = [];
  final List<String> queue = [];
  Offset? tap;
  Hold? hold;
  bool gesture = false;
  MoveBuffer? buffer;
}

class Game {
  final Tweaks tweaks;
  final List<Map<String, dynamic>> levelList;
  final List<Map<String, dynamic>> groups;
  String groupName;
  final GameState state;
  final GameInput input = GameInput();
  Sprites? sprites;
  Renderer? renderer;
  GameAudio? audio;
  int currentIndex = 0;
  int _fxId = 0;
  final List<void Function()> _unsubs = [];

  String? _lastArea;

  Game._(this.tweaks, this.levelList, this.groups, this.groupName, this.state) {
    currentIndex = _pickStartIndex();
    _unsubs.add(tweaks.subscribe('worldDesaturation', (_) {
      if (state.board != null && !state.progress.restored) state.desat = _desatFor();
    }));
    _unsubs.add(tweaks.subscribe('showMemoryLayer', (v) => state.showMemory = v == true));
    state.showMemory = tweaks.b('showMemoryLayer');
  }

  /// Loads tweaks, levels and the save, then the art. The first level is
  /// built right away; `state.ready` turns true once sprites are in.
  static Future<Game> create({GameAudio? Function(Tweaks tweaks)? audio}) async {
    final tweaks = await Tweaks.load();
    final doc = jsonDecode(await rootBundle.loadString('assets/json/levels.json')) as Map<String, dynamic>;
    final levels = (doc['levels'] as List).cast<Map<String, dynamic>>();
    final groups = (doc['groups'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    Object? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_saveKey);
      if (raw != null) saved = jsonDecode(raw);
    } catch (_) {
      saved = null;
    }
    final game = Game._(tweaks, levels, groups, groups.isNotEmpty ? groups.first['name'] as String? ?? '' : '', GameState(Progress.read(saved)));
    game.init();
    try {
      game.audio = audio?.call(tweaks);
    } catch (_) {
      game.audio = null;
    }
    game.audio?.setPrefs(music: game.state.progress.music, sfx: game.state.progress.sfx);
    return game;
  }

  void attachAudio(GameAudio a) {
    audio = a;
    a.setPrefs(music: state.progress.music, sfx: state.progress.sfx);
    // Music starts on its own once the player is ready. Browsers may block this
    // until the first tap, which still triggers it through unlock().
    a.startMusic();
  }

  Future<void> loadArt() async {
    try {
      final sp = await Sprites.load();
      sprites = sp;
      await sp.ensure(_sheetsFor(currentIndex));
      renderer = Renderer(sp);
      state.ready = true;
      _syncSheets();
    } catch (e) {
      state.loadError = '$e';
    }
  }

  // ---------- save data ----------
  void _writeSave() {
    final json = jsonEncode(state.progress.toJson());
    SharedPreferences.getInstance().then((p) => p.setString(_saveKey, json)).catchError((_) => false);
  }

  List<Map<String, dynamic>> levels() => levelList;

  int _pickStartIndex() {
    final i = levelList.indexWhere((l) => !(state.progress.stages[l['id']]?.cleared ?? false));
    return i < 0 ? 0 : i;
  }

  int unlockedUpTo() {
    final list = levels();
    if (state.progress.unlockAll) return list.length - 1;
    var i = 0;
    while (i < list.length - 1 && (state.progress.stages[list[i]['id']]?.cleared ?? false)) {
      i++;
    }
    return i;
  }

  // ---------- helpers ----------
  double tw(String k) => tweaks.n(k);

  double _rand() {
    state.seed = (state.seed * 16807) % 2147483647;
    return (state.seed - 1) / 2147483646;
  }

  void _haptic(Object p) {
    try {
      final strong = p is List || (p is num && p >= 25);
      if (strong) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    } catch (_) {
      /* unsupported */
    }
  }

  void _sfx(String name, [double gap = 0.05]) => audio?.play(name, gap);

  void toast(String text, [double dur = 3.2, String who = 'nero']) {
    state.toast = Toast(text, dur, who);
  }

  void _tipOnce(String key, String text, [String who = 'nero']) {
    if (state.tips[key] == true) return;
    state.tips[key] = true;
    toast(text, 3.6, who);
  }

  void _spawnFx(String name, num x, num y, int z, [double size = 1, bool ground = false, double lift = 0, double? dur, double? alpha]) {
    final a = sprites?.anim('fx', name);
    final d = a != null ? sprites!.duration(a) : 0.8;
    state.fx.add(Fx(id: ++_fxId, name: name, x: x.toDouble(), y: y.toDouble(), z: z, size: size, dur: dur ?? d, ground: ground, lift: lift, alpha: alpha));
  }

  Char leader() => state.chars[state.active]!;
  Char follower() => state.chars[state.active == 'nero' ? 'momo' : 'nero']!;

  double _desatFor() {
    final cleared = state.progress.stages.values.where((s) => s.cleared).length;
    return math.max(0.15, tw('worldDesaturation') * (1 - 0.15 * cleared));
  }

  // ---------- level building ----------
  /// The world (group) a level belongs to, and the area inside it.
  Map<String, dynamic>? groupOf(Map<String, dynamic> level) =>
      groups.cast<Map<String, dynamic>?>().firstWhere((g) => g!['id'] == level['group'], orElse: () => null);

  AreaInfo? areaOf(Map<String, dynamic> level) {
    final g = groupOf(level);
    final id = level['area'] as String?;
    if (g == null || id == null) return null;
    for (final a in (g['areas'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(a as Map);
      if (m['id'] == id) return AreaInfo(id, m['name'] as String? ?? id, m['image'] as String?, g['name'] as String? ?? '');
    }
    return null;
  }

  String labelOf(int i) => levelList[i]['label'] as String? ?? '1-${i + 1}';

  void _buildLevel(int index) {
    final list = levels();
    final idx = index.clamp(0, list.length - 1);
    final entry = list[idx];
    currentIndex = idx;
    final p = (entry['payload'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    state.levelIndex = idx;
    state.levelId = entry['id'] as String;
    state.levelName = entry['name'] as String? ?? '';
    state.stageLabel = labelOf(idx);
    groupName = groupOf(entry)?['name'] as String? ?? groupName;
    // Entering a new area shows its painting once.
    final area = areaOf(entry);
    state.area = area;
    if (area != null && area.id != _lastArea) {
      state.areaIntro = AreaIntroCard(area);
    }
    _lastArea = area?.id;
    state.par = (p['par'] as num?)?.toInt();
    state.skillsUsed = 0;
    state.bossSplash = null;
    state.board = buildBoard(p);
    final b = state.board!;
    final fallback = b.cells.cast<Cell?>().firstWhere((c) => c!.floor == 'stone', orElse: () => null);
    final fallbackStart = fallback != null ? Pt(fallback.x, fallback.y) : const Pt(0, 0);
    state.chars = {
      'nero': makeChar('nero', b.starts['nero'] ?? fallbackStart, b),
      'momo': makeChar('momo', b.starts['momo'] ?? fallbackStart, b),
    };
    state.chars['momo']!.dir = 'xn';
    state.active = 'nero';
    state.ink = ((p['startInk'] as num?)?.toDouble() ?? 100).clamp(0, 100).toDouble();
    state.dust = 0;
    state.dustGot = 0;
    state.falls = 0;
    state.aim = null;
    state.aimView = null;
    state.fx = [];
    state.ribbons = [];
    state.win = null;
    state.spread = null;
    state.tips = {};
    state.seed = 7 + idx * 31;
    state.blank = p['boss'] == true ? makeBlank(p['bossKind'] as String? ?? 'shadow') : null;
    if (state.blank?.kind == 'gir') state.bossSplash = BossSplash('penjaga_gir_kosong', 1);
    state.objectives = ((p['objectives'] as List?) ?? const []).take(3).map((o) => Objective.fromJson(Map<String, dynamic>.from(o as Map))).toList();
    while (state.objectives.length < 3) {
      state.objectives.add(const Objective(type: 'together', label: 'Masuk portal bersama'));
    }
    state.objectiveDone = [false, false, false];
    state.objectivesOpen = true;
    state.objectivesT = 0;
    final hint = p['hint'] as String?;
    state.toast = hint != null && hint.isNotEmpty ? Toast(hint, 7, p['hintWho'] as String? ?? 'nero') : null;
    state.desat = state.progress.restored ? 0 : _desatFor();
    updateLinks(b, state.chars.values);
  }

  // ---------- named actions ----------
  void loadLevel(int index) {
    currentIndex = index.clamp(0, levels().length - 1);
    state.screen = null;
    init();
    _syncSheets();
  }

  /// Stage-only sprite sheets a level draws (see [stageSheets]).
  Set<String> _sheetsFor(int index) {
    final list = levels();
    if (index < 0 || index >= list.length) return const {};
    final p = (list[index]['payload'] as Map?) ?? const {};
    final defs = {for (final i in (p['instances'] as List? ?? const [])) (i as Map)['defId']};
    return {
      if (p['boss'] == true) ...(p['bossKind'] == 'gir' ? const ['INK_PENJAGA_GIR_KOSONG'] : const ['BLANK_SHEET', 'BLANK_ACT']),
      if (defs.contains('def:mite')) 'INK_HAZARDS_GARDEN_GALLERY_CATACOMB',
      if (defs.contains('def:smudge')) 'INK_CREATURES',
      if (defs.contains('def:rotor')) 'INK_PUZZLE_PROPS',
    };
  }

  /// Keep in memory only the stage sheets of this stage and the next one;
  /// free the rest. Missing ones decode in the background (a frame or two).
  void _syncSheets() {
    final sp = sprites;
    if (sp == null) return;
    final keep = {..._sheetsFor(currentIndex), ..._sheetsFor(currentIndex + 1)};
    sp.release(stageSheets.where((k) => !keep.contains(k) && sp.has(k)));
    sp.ensure(keep);
  }

  void restartLevel() => loadLevel(currentIndex);

  void showScreen(String? id) {
    state.screen = id;
    if (id == 'screen:result' && state.resultData == null) state.resultData = resultData();
    input.stickDir = null;
    input.keys = [];
  }

  void switchTo(String id) {
    if (state.active == id || state.win != null) return;
    state.active = id;
    final ch = leader();
    ch.waiting = false;
    ch.flash = 'swap_in';
    ch.flashT = 0;
    state.aim = null;
    _sfx('swap');
    _haptic(12);
  }

  void swapCharacter() => switchTo(state.active == 'nero' ? 'momo' : 'nero');

  void toggleWait(String id) {
    final ch = state.chars[id]!;
    ch.waiting = !ch.waiting;
    _sfx('tap');
    _haptic(15);
    final name = id == 'nero' ? 'NERO' : 'MOMO';
    toast(ch.waiting ? '$name menunggu di sini.' : '$name ikut lagi.', 2.2, id);
  }

  void _deny(String slot, [String? text]) {
    state.shakeSlot = slot;
    state.shakeNonce++;
    _sfx('deny', 0.12);
    _haptic(35);
    if (text != null) toast(text, 2.4, state.active);
  }

  // Where would the active character's main skill land right now?
  ({Cell? cell, String dir, List<Cell>? cells})? _currentAim() {
    final b = state.board!;
    final ch = leader();
    if (state.active == 'nero') {
      final range = tw('threadRange').round();
      final aim = state.aim;
      if (aim != null) {
        final c = cellAt(b, aim.x, aim.y);
        if (c != null && chebyshev(c, ch) <= range && chebyshev(c, ch) >= 1 && threadTargetValid(b, c)) {
          return (cell: c, dir: dirToward(ch, c), cells: null);
        }
      }
      final t = autoThreadTarget(b, ch, ch.dir, range);
      return t == null ? null : (cell: t.cell, dir: t.dir, cells: null);
    }
    var dir = ch.dir;
    if (state.aim != null) {
      dir = dirToward(ch, state.aim!);
    } else {
      dir = bestSweepDir(b, ch, ch.dir);
    }
    return (cell: null, dir: dir, cells: sweepCells(b, ch, dir));
  }

  void _startAct(Char ch, String anim, String kind, double fireAt, {Pt? target, String? dir}) {
    state.skillsUsed++;
    ch.mode = 'act';
    ch.modeT = 0;
    final a = sprites?.anim(ch.id, anim);
    ch.act = Act(
      anim: anim,
      kind: kind,
      fireAt: fireAt,
      dur: math.min(0.68, a != null ? sprites!.duration(a) * 0.9 : 0.6),
      target: target,
      dir: dir,
    );
  }

  void useSkill(String slot) {
    final ch = leader();
    if (state.win != null || state.screen != null) return;
    if (busy(ch) && ch.mode != 'land') return;
    final b = state.board!;
    if (state.active == 'nero') {
      if (slot == 'primary') {
        final cost = tw('threadCost');
        if (state.ink < cost) return _deny(slot, 'Tinta habis! Isi ulang di sumur tinta.');
        final aim = _currentAim();
        if (aim == null) return _deny(slot, 'Tidak ada sasaran. Ketuk ukiran atau celah di dekat NERO.');
        ch.dir = aim.dir;
        state.ink -= cost;
        _startAct(ch, 'ink_thread', 'thread', 0.24, target: Pt(aim.cell!.x, aim.cell!.y));
        state.aim = null;
      } else if (slot == 'a') {
        final cost = tw('pulseCost');
        if (state.ink < cost) return _deny(slot, 'Tinta tidak cukup untuk Ink Pulse.');
        var any = false;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final c = cellAt(b, ch.x + dx, ch.y + dy);
            if (c != null && c.carved && !c.plug && c.ink == 0 && floorExists(b, c)) any = true;
          }
        }
        if (!any) return _deny(slot, 'Tidak ada ukiran kosong di sekitar NERO.');
        state.ink -= cost;
        _startAct(ch, 'ink_pulse', 'pulse', 0.3);
      } else if (slot == 'b') {
        final cost = tw('lockCost');
        if (state.ink < cost) return _deny(slot, 'Tinta tidak cukup untuk Ink Lock.');
        final r = tw('lockRadius');
        final any = b.cells.any((c) => c.ink == 1 && c.inkAge >= 0 && chebyshev(c, ch) <= r);
        if (!any) return _deny(slot, 'Tidak ada tinta basah di dekat NERO.');
        state.ink -= cost;
        _startAct(ch, 'ink_lock', 'lock', 0.3);
      }
    } else {
      if (slot == 'primary') {
        final aim = _currentAim()!;
        ch.dir = aim.dir;
        _startAct(ch, 'clean_sweep', 'sweep', 0.26, dir: aim.dir);
        state.aim = null;
      } else if (slot == 'a') {
        if (state.dust < 1) return _deny(slot, 'Butuh 1 Memory Dust. Sapu tinta dulu!');
        state.dust -= 1;
        _startAct(ch, 'echo_reveal', 'echo', 0.3);
      } else if (slot == 'b') {
        final m = dustMachineNear(b, ch);
        if (m != null) {
          if (m.locked) return _deny(slot, 'Kunci ketiga segel dulu!');
          if (state.dust < m.cell.obj!.cost) return _deny(slot, 'Butuh ${m.cell.obj!.cost} Memory Dust.');
          if (m.cell.obj!.greedy) {
            if (state.dust > m.cell.obj!.cost) toast('Pompa rakus menelan semua ${state.dust} Dust!', 2.4, 'momo');
            state.dust = 0;
          } else {
            state.dust -= m.cell.obj!.cost;
          }
          ch.dir = dirToward(ch, m.cell);
          _startAct(ch, 'recycle_dust', 'recycle', 0.4, target: Pt(m.cell.x, m.cell.y));
        } else {
          if (b.echo.isEmpty) return _deny(slot, 'Belum ada jejak tinta yang terhapus.');
          if (state.dust < 2) return _deny(slot, 'Butuh 2 Memory Dust untuk Rewind.');
          state.dust -= 2;
          _startAct(ch, 'rewind_echo', 'rewind', 0.35);
        }
      }
    }
  }

  void _fireAction(Char ch) {
    final b = state.board!;
    final act = ch.act!;
    act.fired = true;
    switch (act.kind) {
      case 'thread':
        final target = cellAt(b, act.target!.x, act.target!.y);
        if (target == null) break;
        final cells = applyThread(b, ch, ch.z, target);
        final tz = surfaceZ(b, target) ?? ch.z;
        state.ribbons.add(Ribbon(ch.x, ch.y, ch.z, target.x, target.y, tz));
        _spawnFx('ink_splash', target.x, target.y, tz, 1.1, false, 0.15);
        _sfx('thread');
        _haptic(15);
        if (target.bridge && !cells.any((c) => c.ink >= 2)) _tipOnce('bridge', 'Jembatan tinta masih basah. Kunci dengan Ink Lock!');
        break;
      case 'pulse':
        applyPulse(b, ch);
        _spawnFx('pulse_wave', ch.x, ch.y, ch.z, 3.4, true);
        _sfx('pulse');
        _haptic(25);
        break;
      case 'lock':
        final locked = applyLock(b, ch, tw('lockRadius').round(), tw('lockSeconds'));
        for (final c in locked.take(10)) {
          _spawnFx('lock_crystal', c.x, c.y, c.z, 0.75, false, 0.1);
        }
        _sfx('lock');
        _haptic(20);
        if (locked.any((c) => c.fixed)) toast('Masa lalu diperbaiki! Jembatan itu kini nyata.', 3, 'nero');
        break;
      case 'sweep':
        final res = applySweep(b, ch, act.dir!);
        if (res.flowed.isNotEmpty) {
          _sfx('thread', 0.2);
          _tipOnce('flowed', 'Sumbatan hilang, tinta mengalir lagi!', 'momo');
        }
        final d = dirs[act.dir!]!;
        _spawnFx('sweep_trail', ch.x + d[0] * 1.5, ch.y + d[1] * 1.5, ch.z, 2, false, 0.1);
        for (final e in res.erased) {
          _spawnFx('memory_dust', e.x, e.y, e.z, 0.6, false, 0.3, 0.9);
        }
        state.dust += res.dust;
        state.dustGot += res.dust;
        final cap = b.dustCap;
        if (cap != null && state.dust > cap) {
          state.dust = cap;
          _tipOnce('cap', 'Vial MOMO penuh ($cap Dust). Sisanya terbuang jadi kilau.', 'momo');
        }
        _sfx('sweep');
        _haptic(res.erased.isNotEmpty ? 20 : 10);
        if (res.mites > 0) {
          toast('Tungau Kosong tersapu! +${res.dust} Memory Dust', 2, 'momo');
        } else if (res.dust > 0 && res.flowed.isEmpty) {
          toast('+${res.dust} Memory Dust', 1.4, 'momo');
        }
        break;
      case 'echo':
        final found = applyReveal(b, ch, tw('echoRadius').round(), tw('echoSeconds'));
        _spawnFx('echo_ring', ch.x, ch.y, ch.z, tw('echoRadius') * 1.6 + 1, true);
        _sfx('echo');
        _haptic(20);
        if (found.isNotEmpty) {
          _sfx('star');
          toast('Memory Fragment terlihat! Ambil sebelum pergi.', 2.6, 'momo');
        } else if (b.cells.any((c) => c.floor == 'memory' && c.revealed)) {
          _tipOnce('echo', 'Kenangan terbuka sebentar. NERO, lukis dan kunci sekarang!', 'momo');
        }
        break;
      case 'recycle':
        final c = cellAt(b, act.target!.x, act.target!.y)!;
        applyRecycle(b, c);
        _spawnFx('recycle_stream', c.x, c.y, c.z, 1.3, false, 0.5);
        _sfx('recycle');
        _haptic(const [20, 30, 20]);
        if (c.obj!.type == 'core' && state.blank != null) {
          state.blank!.phase = 'sealed';
          state.blank!.t = 0;
          toast('Si Kosong tersegel! Portal terbuka.', 3, 'momo');
        }
        break;
      case 'rewind':
        final cells = applyRewind(b, tw('rewindSeconds'));
        for (final c in cells.take(8)) {
          _spawnFx('rewind_echo', c.x, c.y, c.z, 0.9, false, 0.2);
        }
        _sfx('rewind');
        _haptic(20);
        break;
      default:
        break;
    }
  }

  void jump() {
    final ch = leader();
    if (state.win != null || state.screen != null || (busy(ch) && ch.mode != 'land')) return;
    final dir = input.stickDir ?? (input.keys.isNotEmpty ? input.keys.last : null) ?? ch.dir;
    input.buffer = null;
    tryJump(state.board!, state.chars, ch, dir);
    _sfx('jump');
    _haptic(10);
  }

  void _handleTap(Offset tap) {
    final b = state.board!;
    final v = renderer?.view;
    if (v == null) return;
    final lead = leader();
    final c = screenToCell(v, b, tap.dx, tap.dy, (cell) => surfaceZ(b, cell), lead.z);
    if (c == null) return;
    if (c.x == lead.x && c.y == lead.y) {
      state.aim = null;
      return;
    }
    state.aim = Pt(c.x, c.y);
    _sfx('tap', 0.08);
  }

  bool _evalObjective(Objective o, bool atWin) {
    final b = state.board!;
    switch (o.type) {
      case 'flag':
        return b.flag(o.key ?? '');
      case 'ink':
        return atWin ? state.ink >= o.goal : false;
      case 'dust':
        return state.dustGot >= o.goal;
      case 'nofall':
        return atWin ? state.falls == 0 : false;
      case 'nobite':
        return atWin ? !b.flag('bitten') : false;
      case 'par':
        return atWin ? state.skillsUsed <= o.goal : false;
      case 'together':
        if (!atWin) return false;
        final p = b.cells.cast<Cell?>().firstWhere((c) => c!.obj?.type == 'portal', orElse: () => null);
        return p != null && chebyshev(follower(), p) <= 1;
      default:
        return false;
    }
  }

  bool _portalAt(Char ch) {
    final c = cellAt(state.board!, ch.x, ch.y);
    return c?.obj?.type == 'portal' && (c!.obj!.link == null || state.board!.link(c.obj!.link));
  }

  void _winLevel() {
    final stars = state.objectives.map((o) => _evalObjective(o, true)).toList();
    final frag = state.board!.cells.any((c) => c.frag?.found ?? false);
    final p = state.board!.cells.cast<Cell?>().firstWhere((c) => c!.obj?.type == 'portal', orElse: () => null);
    // The follower steps into the portal with the leader.
    final f = follower();
    if (p != null && chebyshev(f, p) <= 1 && !busy(f)) {
      f.px = p.x.toDouble();
      f.py = p.y.toDouble();
    }
    state.win = Win(stars, frag);
    state.objectiveDone = stars;
    final rec = state.progress.stages[state.levelId] ?? StageRecord();
    rec.stars = [for (var i = 0; i < 3; i++) (i < rec.stars.length && rec.stars[i]) || stars[i]];
    rec.frag = rec.frag || frag;
    rec.cleared = true;
    final crown = state.par != null && state.skillsUsed <= state.par!;
    rec.crown = rec.crown || crown;
    state.win!.crown = crown;
    state.progress.stages[state.levelId] = rec;
    final boss = state.blank != null;
    var restored = false;
    if (boss && !state.progress.restored) {
      state.progress.restored = true;
      state.spread = 0;
      restored = true;
      _sfx('pigment');
    } else if (state.blank?.kind == 'gir' && !state.progress.bosses.contains(state.levelId)) {
      // The warden's defeat floods the whole garden with violet again.
      state.spread = 0;
      restored = true;
      _sfx('pigment');
    }
    if (state.blank?.kind == 'gir') state.progress.bosses.add(state.levelId);
    state.win!.restored = restored || (boss && state.progress.restored);
    _sfx('clear');
    _haptic(const [30, 50, 30]);
    state.resultData = null;
    _writeSave();
  }

  ResultData resultData() {
    final list = levels();
    final win = state.win;
    return ResultData(
      key: '${state.levelId}:${state.time.toStringAsFixed(2)}',
      stageLabel: state.stageLabel,
      levelName: state.levelName,
      stars: win != null ? win.stars : state.objectiveDone,
      objectives: state.objectives.map((o) => o.label).toList(),
      fragment: win?.frag ?? false,
      restored: win?.restored ?? false,
      hasNext: currentIndex < list.length - 1,
      crown: win?.crown ?? false,
      par: state.par,
      skillsUsed: state.skillsUsed,
    );
  }

  MapData mapData() {
    final list = levels();
    final open = unlockedUpTo();
    final stages = <MapStage>[];
    final areas = <MapArea>[];
    for (var i = 0; i < list.length; i++) {
      final rec = state.progress.stages[list[i]['id']];
      final area = areaOf(list[i]);
      stages.add(MapStage(labelOf(i), rec?.stars ?? const [false, false, false], rec?.frag ?? false, rec?.cleared ?? false, i > open, i == currentIndex,
          index: i, area: area?.id, crown: rec?.crown ?? false, boss: (list[i]['payload'] as Map?)?['boss'] == true));
      if (area != null && (areas.isEmpty || areas.last.id != area.id)) areas.add(MapArea(area.id, area.name, area.image));
    }
    final worlds = <MapWorld>[];
    for (final g in groups) {
      final has = list.any((l) => l['group'] == g['id']);
      worlds.add(MapWorld(g['id'] as String, g['name'] as String? ?? '', g['pigment'] as String? ?? '', has,
          ((g['areas'] as List?) ?? const []).map((a) => Map<String, dynamic>.from(a as Map)).map((a) => MapArea(a['id'] as String, a['name'] as String? ?? '', a['image'] as String?)).toList()));
    }
    return MapData(
      stages,
      stages.fold(0, (n, s) => n + s.stars.where((x) => x).length),
      stages.length * 3,
      stages.where((s) => s.frag).length,
      state.progress.restored,
      areas: areas,
      worlds: worlds,
      crowns: stages.where((s) => s.crown).length,
    );
  }

  void handleCmd(String cmd) {
    if (cmd.startsWith('select:')) {
      if (state.screen == null) switchTo(cmd.substring(7));
      return;
    }
    if (cmd.startsWith('maparea:')) {
      state.mapArea = cmd.substring(8);
      _sfx('tap');
      return;
    }
    if (cmd == 'cheat:unlock') {
      state.progress.unlockAll = !state.progress.unlockAll;
      _writeSave();
      _sfx('tap');
      return;
    }
    if (cmd == 'back') {
      // Android back: step out of the innermost panel.
      if (state.screen == 'screen:hub') {
        handleCmd(state.hubPlace != null ? 'hubplace:' : 'map');
      } else if (state.screen == 'screen:result') {
        handleCmd('map');
      } else if (state.screen != null) {
        handleCmd('resume');
      } else if (state.win == null) {
        handleCmd('pause');
      }
      return;
    }
    if (cmd.startsWith('hubplace:')) {
      final p = cmd.substring(9);
      state.hubPlace = p.isEmpty ? null : p;
      _sfx('tap');
      return;
    }
    if (cmd.startsWith('play:')) {
      final i = int.tryParse(cmd.substring(5)) ?? 0;
      if (i <= unlockedUpTo()) loadLevel(i);
      return;
    }
    switch (cmd) {
      case 'primary':
      case 'a':
      case 'b':
        useSkill(cmd);
        break;
      case 'jump':
        jump();
        break;
      case 'swap':
        if (state.screen == null) swapCharacter();
        break;
      case 'pause':
        if (state.screen == 'screen:pause' || state.screen == 'screen:map' || state.screen == 'screen:hub') {
          showScreen(null);
        } else if (state.screen == null && state.win == null) {
          showScreen('screen:pause');
        }
        break;
      case 'resume':
        showScreen(state.win != null && state.win!.t > 1 ? 'screen:result' : null);
        break;
      case 'restart':
        restartLevel();
        break;
      case 'map':
        state.mapArea = state.area?.id;
        showScreen('screen:map');
        break;
      case 'hub':
        state.hubPlace = null;
        showScreen('screen:hub');
        break;
      case 'next':
        loadLevel(currentIndex + 1);
        break;
      case 'confirm':
        if (state.screen == 'screen:result') {
          handleCmd(resultData().hasNext ? 'next' : 'map');
        } else if (state.screen != null) {
          showScreen(null);
        }
        break;
      case 'eye':
        state.showMemory = !state.showMemory;
        _sfx('tap');
        break;
      case 'objectives':
        state.objectivesOpen = !state.objectivesOpen;
        state.objectivesT = 0;
        break;
      case 'toggle-music':
        state.progress.music = !state.progress.music;
        audio?.setPrefs(music: state.progress.music);
        _writeSave();
        break;
      case 'toggle-sfx':
        state.progress.sfx = !state.progress.sfx;
        audio?.setPrefs(sfx: state.progress.sfx);
        _writeSave();
        break;
      default:
        break;
    }
  }

  // ---------- per-frame simulation ----------
  void _updateGame(double dt) {
    final s = state;
    final b = s.board!;
    final lead = leader();
    final fol = follower();

    if (input.tap != null) {
      _handleTap(input.tap!);
      input.tap = null;
    }

    if (s.win == null) {
      // Leader movement
      if (input.buffer != null) {
        input.buffer!.t -= dt;
        if (input.buffer!.t <= 0) input.buffer = null;
      }
      final dir = input.stickDir ?? (input.keys.isNotEmpty ? input.keys.last : null) ?? input.buffer?.dir;
      if (dir != null && lead.mode == 'idle') {
        input.buffer = null;
        final moved = tryStep(b, s.chars, lead, dir, tw('stepTime'), true);
        if (moved) {
          s.aim = null;
          lead.waiting = false;
        } else {
          final d = dirs[dir]!;
          final n = cellAt(b, lead.x + d[0], lead.y + d[1]);
          final here = cellAt(b, lead.x, lead.y);
          if (n != null && walkable(b, n) && here != null && n.z - here.z == 1) {
            _tipOnce('jumpUp', 'Terlalu tinggi! Tekan Lompat untuk naik.');
          } else if (n == null || !walkable(b, n)) {
            final n2 = cellAt(b, lead.x + d[0] * 2, lead.y + d[1] * 2);
            if (n2 != null && walkable(b, n2)) _tipOnce('jumpGap', 'Ada celah. Tekan Lompat untuk menyeberang!');
          }
        }
      }
      if (!_dodgeBand(fol)) followStep(b, s.chars, fol, lead, tw('stepTime'));
    }

    for (final ch in s.chars.values) {
      final ev = tickChar(b, ch, dt, s.chars);
      if (ev == 'landed') _sfx('land');
      if (ev == 'stepped' && ch == lead) _sfx('step', 0.1);
      if (ev == 'landed' || ev == 'stepped') {
        final c = cellAt(b, ch.x, ch.y);
        if (c != null && ch == lead) c.visits++;
        final fr = c?.frag;
        if (c != null && fr != null && fr.seen && !fr.found) {
          fr.found = true;
          _spawnFx('star_collect', c.x, c.y, c.z, 1, false, 0.6);
          _sfx('star');
          _haptic(20);
          toast('Memory Fragment didapat!', 2.2, ch.id);
        }
        if (ch == lead && s.win == null && _portalAt(ch)) _winLevel();
      }
      if (ev == 'respawned') _sfx('swap');
      if (ch.mode == 'act' && !ch.act!.fired && ch.modeT >= ch.act!.fireAt) _fireAction(ch);
    }

    final bev = tickBoard(b, dt);
    if (bev.closed) _tipOnce('closed', 'Jendela Kenangan menutup.', 'momo');
    if (bev.bitten.isNotEmpty) {
      _sfx('erase', 0.3);
      for (final c in bev.bitten) {
        _spawnFx('memory_dust', c.x, c.y, c.z, 0.5, false, 0.2, 0.6);
      }
      _tipOnce('mite', 'Tungau Kosong memakan tinta! Kunci tintanya atau sapu tungaunya.', 'momo');
    }
    if (bev.cycled) {
      _sfx(b.memoryPhase ? 'echo' : 'tap', 0.3);
      _tipOnce('cycle', b.memoryPhase ? 'Taman berganti ke Kenangan! Ubin pucat menghilang.' : 'Kembali ke Sekarang. Kenangan memudar.', 'momo');
    }

    final before = Map<String, bool>.from(b.links);
    if (updateLinks(b, s.chars.values)) {
      final turnedOn = b.links.keys.any((k) => (b.links[k] ?? false) && !(before[k] ?? false));
      if (turnedOn) {
        _sfx('machine', 0.3);
        _haptic(25);
      }
    }
    for (final c in b.cells) {
      final o = c.obj;
      if (o != null && (o.type == 'gear' || o.type == 'seal') && o.on && o.t < dt * 1.5) {
        _spawnFx(o.type == 'gear' ? 'memory_dust' : 'lock_crystal', c.x, c.y, c.z, 0.9, false, 0.3);
        if (o.type == 'seal') {
          _sfx('lock');
          final left = b.cells.where((k) => k.obj?.type == 'seal' && !k.obj!.on).length;
          toast(left > 0 ? 'Segel terkunci! $left lagi.' : 'Ketiga segel terkunci! MOMO, segel Si Kosong dengan Dust.', 3);
        }
      }
    }

    // Anyone left standing on nothing falls, and comes back to their last safe tile.
    for (final ch in s.chars.values) {
      if (ch.mode == 'idle' || ch.mode == 'land' || ch.mode == 'act' || ch.mode == 'respawn') {
        final c = cellAt(b, ch.x, ch.y);
        if (!walkable(b, c) && !(c != null && c.obj != null && c.obj!.type == 'gate' && b.link(c.obj!.link))) {
          startFall(ch);
          s.falls++;
          _sfx('fall');
          _haptic(const [20, 40]);
        }
      }
    }

    // Standing beside a full ink well refills NERO.
    final nero = s.chars['nero']!;
    s.refilling = false;
    if (nero.mode == 'idle' && s.ink < 100) {
      final near = b.cells.any((c) =>
          c.obj != null && (c.obj!.type == 'well' || (c.obj!.type == 'well-dry' && b.link(c.obj!.link))) && chebyshev(c, nero) <= 1);
      if (near) {
        s.ink = math.min(100, s.ink + tw('refillRate') * dt);
        s.refilling = true;
      }
    }

    if (s.blank != null) {
      final evs = tickBlank(bl: s.blank!, b: b, lead: leader(), dt: dt, interval: tw('blankInterval'), rand: _rand);
      if (evs.contains('telegraph')) _sfx('warn');
      if (evs.contains('erase')) {
        _sfx('erase');
        _haptic(30);
      }
      if (evs.contains('weak')) _sfx('machine');
      if (evs.contains('flip')) _tipOnce('flip', 'Penjaga memutar gir! Lift berganti sisi.', 'momo');
      if (evs.contains('shift')) {
        _sfx('pigment', 0.5);
        toast('Segel fase ${b.sealPhase} terkunci! Penjaga berubah wujud...', 2.4);
      }
      if (evs.contains('phase')) {
        state.bossSplash = BossSplash('penjaga_gir_kosong', b.sealPhase);
        toast(b.sealPhase == 2 ? 'Fase 2: gir berbalik setiap sapuan. Kunci segel baru!' : 'Fase 3: Penjaga membaca jalur favoritmu!', 3.4);
      }
    }
    if (state.bossSplash != null) {
      state.bossSplash!.t += dt;
      if (state.bossSplash!.t > 2.2) state.bossSplash = null;
    }

    // HUD-facing derived values
    s.recycleHere = null;
    if (s.active == 'momo') {
      final m = dustMachineNear(b, lead);
      if (m != null) s.recycleHere = RecycleHere(m.cell.obj!.cost, m.locked, m.cell.obj!.greedy);
    }
    if (s.areaIntro != null) {
      s.areaIntro!.t += dt;
      if (s.areaIntro!.t > 3.2) s.areaIntro = null;
    }
    s.disabled = _computeDisabled();
    s.aimView = _computeAimView();
    s.objectiveDone = s.win != null ? s.win!.stars : s.objectives.map((o) => _evalObjective(o, false)).toList();
  }

  // The follower steps out of a row The Blank has marked.
  bool _inBand(Cell? c) {
    final band = state.blank?.phase == 'telegraph' ? state.blank!.band : null;
    if (band == null || c == null) return false;
    return band.axis == 'row' ? c.y == band.i : c.x == band.i;
  }

  bool _inBandChar(Char ch) {
    final band = state.blank?.phase == 'telegraph' ? state.blank!.band : null;
    if (band == null) return false;
    return band.axis == 'row' ? ch.y == band.i : ch.x == band.i;
  }

  bool _dodgeBand(Char ch) {
    if (busy(ch) || !_inBandChar(ch)) return false;
    for (final k in dirs.keys) {
      final n = cellAt(state.board!, ch.x + dirs[k]![0], ch.y + dirs[k]![1]);
      if (n != null && !_inBand(n) && walkable(state.board!, n) && (n.z - ch.z).abs() <= 1) {
        if (tryStep(state.board!, state.chars, ch, k, tw('stepTime'), false)) return true;
      }
    }
    return false;
  }

  Map<String, bool> _computeDisabled() {
    final d = <String, bool>{};
    if (state.active == 'nero') {
      d['primary'] = state.ink < tw('threadCost');
      d['a'] = state.ink < tw('pulseCost');
      d['b'] = state.ink < tw('lockCost');
    } else {
      d['a'] = state.dust < 1;
      final r = state.recycleHere;
      d['b'] = r != null ? r.locked || state.dust < r.cost : state.dust < 2 || state.board!.echo.isEmpty;
    }
    return d;
  }

  AimView? _computeAimView() {
    final ch = leader();
    if (state.win != null || busy(ch)) return null;
    final b = state.board!;
    final aim = _currentAim();
    if (aim == null) return null;
    if (state.active == 'nero') {
      final z = surfaceZ(b, aim.cell!) ?? ch.z;
      return AimView('thread', [AimCell(aim.cell!.x, aim.cell!.y, z)]);
    }
    final cells = aim.cells!.where((c) => c.plug || c.ink > 0).map((c) => AimCell(c.x, c.y, c.z)).toList();
    return cells.isNotEmpty ? AimView('sweep', cells) : null;
  }

  // ---------- hooks ----------
  void init() {
    _buildLevel(currentIndex);
    state.screen = null;
    input.queue.clear();
    input.tap = null;
  }

  void update(double dt) {
    final s = state;
    s.time += dt;
    if (!s.ready) return;
    if (input.gesture) {
      input.gesture = false;
      audio?.unlock();
      audio?.startMusic();
    }
    final hold = input.hold;
    if (hold != null) {
      hold.t += dt;
      if (hold.t >= 0.5 && !hold.done) {
        hold.done = true;
        toggleWait(hold.char);
      }
    }
    final cmds = List<String>.from(input.queue);
    input.queue.clear();
    for (final cmd in cmds) {
      handleCmd(cmd);
    }

    if (s.toast != null) {
      s.toast!.t += dt;
      if (s.toast!.t > s.toast!.dur) s.toast = null;
    }
    if (s.objectivesOpen) {
      s.objectivesT += dt;
      if (s.objectivesT > 6) s.objectivesOpen = false;
    }

    if (s.screen == null) {
      _updateGame(dt);
      final win = s.win;
      if (win != null) {
        win.t += dt;
        if (s.spread != null) s.spread = s.spread! + dt;
        final wait = s.spread != null ? 3.2 : 1.6;
        if (win.t > wait && s.screen == null && !win.shown) {
          win.shown = true;
          showScreen('screen:result');
        }
      }
    }

    // effects and animation clocks
    for (final fx in s.fx) {
      fx.t += dt;
    }
    s.fx = s.fx.where((fx) => fx.t < fx.dur).toList();
    for (final r in s.ribbons) {
      r.t += dt;
    }
    s.ribbons = s.ribbons.where((r) => r.t < 0.7).toList();
    for (final ch in s.chars.values) {
      final name = pickAnim(ch, win: s.win != null, refilling: ch.id == 'nero' && s.refilling);
      if (name != ch.anim) {
        ch.anim = name;
        ch.animT = 0;
      }
      ch.animT += dt;
    }
    final bl = s.blank;
    if (bl != null) {
      if (bl.anim != bl.lastAnim) {
        bl.lastAnim = bl.anim;
        bl.animT = 0;
      }
      bl.animT += dt;
    }
  }

  // ---------- extras ----------
  void refillInk() => state.ink = 100;

  void addDust([int n = 3]) {
    state.dust += n;
    state.dustGot += n;
  }

  void destroy() {
    for (final u in _unsubs) {
      u();
    }
    audio?.destroy();
  }
}
