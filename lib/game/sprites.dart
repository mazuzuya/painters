// Loads every image and its .frames.json sidecar, and draws animation frames
// anchored at a fixed foot point so cycles animate in place.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'canvas2d.dart';

/// Which sheet holds each animation. Frame order comes from its sidecar.
const Map<String, Map<String, String>> animSheets = {
  'nero': {
    'idle': 'NERO_SHEET', 'walk': 'NERO_SHEET',
    'jump': 'NERO_AIR', 'fall': 'NERO_AIR',
    'jump_back': 'NERO_AIR_BACK', 'fall_back': 'NERO_AIR_BACK', 'land_back': 'NERO_AIR_BACK',
    'land': 'NERO_THREAD', 'ink_thread': 'NERO_THREAD',
    'ink_pulse': 'NERO_SKILLS', 'ink_lock': 'NERO_SKILLS',
    'idle_back': 'NERO_BACK', 'walk_back': 'NERO_BACK',
    'refill': 'NERO_MISC_A', 'void_fall': 'NERO_MISC_A',
    'respawn': 'NERO_MISC_B', 'swap_in': 'NERO_MISC_B',
    'victory': 'NERO_MISC_C', 'wait': 'NERO_MISC_C',
  },
  'momo': {
    'idle': 'MOMO_SHEET', 'walk': 'MOMO_SHEET',
    'jump': 'MOMO_AIR', 'fall': 'MOMO_AIR',
    'jump_back': 'MOMO_AIR_BACK', 'fall_back': 'MOMO_AIR_BACK', 'land_back': 'MOMO_AIR_BACK',
    'land': 'MOMO_SWEEP', 'clean_sweep': 'MOMO_SWEEP',
    'echo_reveal': 'MOMO_SKILLS', 'recycle_dust': 'MOMO_SKILLS',
    'rewind_echo': 'MOMO_REWIND', 'swap_in': 'MOMO_REWIND',
    'idle_back': 'MOMO_BACK', 'walk_back': 'MOMO_BACK',
    'void_fall': 'MOMO_MISC_A', 'respawn': 'MOMO_MISC_A',
    'victory': 'MOMO_MISC_B', 'wait': 'MOMO_MISC_B',
  },
  'blank': {'hover': 'BLANK_SHEET', 'telegraph': 'BLANK_SHEET', 'erase': 'BLANK_ACT', 'sealed': 'BLANK_ACT'},
  'fx': {
    'ink_splash': 'FX_INK', 'ink_flow': 'FX_INK',
    'lock_crystal': 'FX_LOCK', 'pulse_wave': 'FX_LOCK',
    'sweep_trail': 'FX_SWEEP', 'echo_ring': 'FX_SWEEP',
    'memory_dust': 'FX_DUST', 'recycle_stream': 'FX_DUST',
    'rewind_echo': 'FX_PORTAL', 'portal_swirl': 'FX_PORTAL',
    'gear_spin': 'FX_MACHINE', 'valve_turn': 'FX_MACHINE',
    'color_spread': 'FX_REWARD', 'star_collect': 'FX_REWARD',
  },
  // GDD v0.2 art (assets/inkbound/sprites)
  'gir': {'phase_1': 'INK_PENJAGA_GIR_KOSONG', 'phase_2': 'INK_PENJAGA_GIR_KOSONG', 'phase_3': 'INK_PENJAGA_GIR_KOSONG'},
  'hazard': {
    'tungau_kosong': 'INK_HAZARDS_GARDEN_GALLERY_CATACOMB', 'patung_penjaga': 'INK_HAZARDS_GARDEN_GALLERY_CATACOMB',
    'angin_kering': 'INK_HAZARDS_GARDEN_GALLERY_CATACOMB', 'ngengat_lilin': 'INK_HAZARDS_GARDEN_GALLERY_CATACOMB',
    'balon_copet': 'INK_HAZARDS_BAZAAR_LIBRARY_SKETCH', 'kutu_buku': 'INK_HAZARDS_BAZAAR_LIBRARY_SKETCH',
    'garis_patah': 'INK_HAZARDS_BAZAAR_LIBRARY_SKETCH', 'bayangan_tanda_tangan': 'INK_HAZARDS_BAZAAR_LIBRARY_SKETCH',
  },
};

/// The GDD v0.2 sheets in assets/inkbound/sprites, each with its own .frames.json.
const List<String> inkboundSheets = [
  'advanced_fx', 'badut_pantul', 'creatures', 'environment_tiles', 'hazards_bazaar_library_sketch',
  'hazards_garden_gallery_catacomb', 'kurator_beku', 'kutu_agung', 'momo_advanced', 'nero_advanced', 'npc_easel',
  'penjaga_gir_kosong', 'pigment_tiles', 'puzzle_props', 'sketsa_si_kosong', 'sumbu_hitam', 'the_blank',
];
const String inkboundDir = 'assets/inkbound/sprites/';

String inkKey(String sheet) => 'INK_${sheet.toUpperCase()}';

const String imageDir = 'assets/images/';
const String jsonDir = 'assets/json/';

class Frame {
  final String name;
  final ui.Rect source;
  final ui.Rect? content;
  final ui.Offset? anchor;
  const Frame(this.name, this.source, this.content, this.anchor);

  ui.Rect get crop => content ?? source;

  static ui.Rect? _rect(dynamic m) => m is Map
      ? ui.Rect.fromLTWH((m['x'] as num).toDouble(), (m['y'] as num).toDouble(), (m['w'] as num).toDouble(), (m['h'] as num).toDouble())
      : null;

  factory Frame.fromJson(Map<String, dynamic> j) {
    final a = j['anchor'];
    return Frame(
      j['name'] as String? ?? '',
      _rect(j['source'])!,
      _rect(j['content']),
      a is Map ? ui.Offset((a['x'] as num).toDouble(), (a['y'] as num).toDouble()) : null,
    );
  }
}

class Anim {
  final ui.Image img;
  final List<Frame> frames;
  final double fps;
  final bool loop;
  final double maxH;
  final double maxW;
  const Anim(this.img, this.frames, this.fps, this.loop, this.maxH, this.maxW);
}

class AtlasEntry {
  final ui.Image img;
  final Frame frame;
  const AtlasEntry(this.img, this.frame);
}

class _Sheet {
  final List<Frame> frames;
  final List<Map<String, dynamic>> animations;
  _Sheet(this.frames, this.animations);
}

/// Images whose longest side exceeds this are decoded at half size.
const int maxDecode = 2048;

/// Sheets that only some stages need. Everything else is loaded at start-up.
/// They are decoded when a stage that uses them is entered and dropped when
/// no stage nearby needs them, so memory only holds what is being played.
const Set<String> stageSheets = {
  'BLANK_SHEET', 'BLANK_ACT', // the shadow mini-boss (1-5)
  'INK_PENJAGA_GIR_KOSONG', // the World 1 boss
  'INK_HAZARDS_GARDEN_GALLERY_CATACOMB', // Tungau Kosong
  'INK_CREATURES', // Noda
  'INK_PUZZLE_PROPS', // rotor gears
};

/// GDD v0.2 sheets the game draws from today. The others in
/// assets/inkbound/sprites belong to worlds not built yet and are never loaded.
const Set<String> usedInkboundSheets = {
  'npc_easel', 'penjaga_gir_kosong', 'hazards_garden_gallery_catacomb', 'creatures', 'puzzle_props',
};

class Sprites {
  final Map<String, ui.Image> images;
  final Map<String, _Sheet> _sheets;
  final Map<String, Anim?> _animCache = {};
  final Map<String, AtlasEntry?> _atlasCache = {};
  /// key -> (image path, frames.json path or null) for every loadable image.
  final Map<String, (String, String?)> _sources;
  final Map<String, Future<void>> _pending = {};

  Sprites._(this.images, this._sheets, this._sources);

  Iterable<String> get allKeys => _sources.keys;

  /// Reads assets/json/assets.json for the image list, then the start-up
  /// images and the .frames.json sidecar of each sheet. Stage-only sheets
  /// ([stageSheets]) wait for [ensure].
  static Future<Sprites> load() async {
    final manifest = jsonDecode(await rootBundle.loadString('${jsonDir}assets.json')) as Map<String, dynamic>;
    final imageKeys = manifest.keys.where((k) => (manifest[k] as Map)['kind'] == 'image').toList();
    final sheetKeys = <String>{
      for (final m in animSheets.values) ...m.values,
      'PROPS_ATLAS',
      'UI_ICONS',
    };
    final sources = <String, (String, String?)>{};
    for (final key in imageKeys) {
      final file = ((manifest[key] as Map)['src'] as String).split('/').last;
      // The sidecar sits beside the generated file; it describes the shipped layout.
      final jsonName = file.replaceAll(RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false), '.frames.json');
      sources[key] = ('$imageDir$file', sheetKeys.contains(key) ? '$jsonDir$jsonName' : null);
    }
    for (final name in inkboundSheets) {
      sources[inkKey(name)] = ('$inkboundDir$name.webp', '$inkboundDir$name.frames.json');
    }
    final sp = Sprites._({}, {}, sources);
    final start = [
      for (final k in sources.keys)
        if (!stageSheets.contains(k) && (!k.startsWith('INK_') || usedInkboundSheets.any((n) => inkKey(n) == k))) k,
    ];
    await sp.ensure(start);
    return sp;
  }

  bool has(String key) => images.containsKey(key);

  /// Decode [keys] that are not in memory yet.
  Future<void> ensure(Iterable<String> keys) async {
    final jobs = <Future<void>>[];
    for (final key in keys) {
      if (images.containsKey(key)) continue;
      final src = _sources[key];
      if (src == null) continue;
      jobs.add(_pending[key] ??= () async {
        final img = await _loadImage(src.$1);
        _Sheet? sheet;
        if (src.$2 != null) {
          final j = jsonDecode(await rootBundle.loadString(src.$2!)) as Map<String, dynamic>;
          sheet = _Sheet(
            (j['frames'] as List).map((f) => Frame.fromJson(f as Map<String, dynamic>)).toList(),
            ((j['animations'] as List?) ?? const []).cast<Map<String, dynamic>>(),
          );
        }
        images[key] = img;
        if (sheet != null) _sheets[key] = sheet;
        _pending.remove(key);
        _animCache.clear();
        _atlasCache.clear();
      }());
    }
    await Future.wait(jobs);
  }

  /// Free [keys] from memory (GPU textures included).
  void release(Iterable<String> keys) {
    var any = false;
    for (final key in keys) {
      final img = images.remove(key);
      if (img == null) continue;
      _sheets.remove(key);
      img.dispose();
      any = true;
    }
    if (any) {
      _animCache.clear();
      _atlasCache.clear();
    }
  }

  static Future<ui.Image> _loadImage(String path) async {
    final data = await rootBundle.load(path);
    final bytes = data.buffer.asUint8List();
    // Big sheets (4088 px wide) cost ~14 MB each when decoded; on screen a
    // frame never needs more than half that, so decode them at half size.
    final desc = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(bytes));
    final longest = math.max(desc.width, desc.height);
    final k = longest > maxDecode ? 0.5 : 1.0;
    final codec = await desc.instantiateCodec(targetWidth: (desc.width * k).round(), targetHeight: (desc.height * k).round());
    final img = (await codec.getNextFrame()).image;
    desc.dispose();
    if (k != 1.0) imageScale[img] = img.width / desc.width;
    return img;
  }

  Anim? anim(String group, String name) {
    final id = '$group:$name';
    if (_animCache.containsKey(id)) return _animCache[id];
    final key = animSheets[group]?[name];
    if (key == null) return null;
    final sheet = _sheets[key];
    Map<String, dynamic>? entry;
    for (final a in sheet?.animations ?? const <Map<String, dynamic>>[]) {
      if (a['name'] == name) {
        entry = a;
        break;
      }
    }
    if (entry == null) return null;
    final frames = (entry['frames'] as List).map((f) => Frame.fromJson(f as Map<String, dynamic>)).toList();
    var maxH = 0.0;
    var maxW = 0.0;
    for (final f in frames) {
      final c = f.content;
      if (c != null) {
        if (c.height > maxH) maxH = c.height;
        if (c.width > maxW) maxW = c.width;
      }
    }
    final fps = (entry['fps'] as num?)?.toDouble() ?? 10;
    final res = Anim(images[key]!, frames, fps == 0 ? 10 : fps, entry['loop'] != false, maxH, maxW);
    _animCache[id] = res;
    return res;
  }

  int frameIndex(Anim a, double t) {
    final n = a.frames.length;
    var i = (t * a.fps).floor();
    i = a.loop ? ((i % n) + n) % n : (i < 0 ? 0 : (i > n - 1 ? n - 1 : i));
    // Skip cells the model left empty: show the nearest drawn frame instead.
    for (var k = 0; k < n; k++) {
      final f = a.frames[(i - k + n) % n];
      if (f.content != null) return (i - k + n) % n;
    }
    return i;
  }

  double duration(Anim a) => a.frames.length / a.fps;

  AtlasEntry? atlas(String key, String name) {
    final id = '$key:$name';
    if (_atlasCache.containsKey(id)) return _atlasCache[id];
    Frame? f;
    for (final fr in _sheets[key]?.frames ?? const <Frame>[]) {
      if (fr.name == name) {
        f = fr;
        break;
      }
    }
    final res = f != null ? AtlasEntry(images[key]!, f) : null;
    _atlasCache[id] = res;
    return res;
  }
}

/// Draw one animation frame with its anchor pinned to (sx, sy).
void drawAnchored(Ctx ctx, ui.Image img, Frame frame, double sx, double sy, double scale, [bool flip = false, double alpha = 1]) {
  final crop = frame.crop;
  final anchor = frame.anchor ?? ui.Offset(crop.left + crop.width / 2, crop.top + crop.height);
  final w = crop.width * scale;
  final h = crop.height * scale;
  final dx = (anchor.dx - crop.left) * scale;
  final dy = (anchor.dy - crop.top) * scale;
  ctx.save();
  if (alpha < 1) ctx.globalAlpha *= alpha;
  ctx.translate(sx, sy);
  if (flip) ctx.scale(-1, 1);
  ctx.drawImage(img, crop.left, crop.top, crop.width, crop.height, -dx, -dy, w, h);
  ctx.restore();
}

/// Draw a frame centred on (cx, cy) at a given width.
void drawCentered(Ctx ctx, ui.Image img, Frame frame, double cx, double cy, double width, [double alpha = 1]) {
  final crop = frame.crop;
  final s = width / crop.width;
  ctx.save();
  if (alpha < 1) ctx.globalAlpha *= alpha;
  ctx.drawImage(img, crop.left, crop.top, crop.width, crop.height, cx - (crop.width * s) / 2, cy - (crop.height * s) / 2, crop.width * s, crop.height * s);
  ctx.restore();
}

/// A desaturated, slightly sepia version of an image: the world before its pigment
/// returns. The per-pixel formula of the original is affine, so it is exactly a
/// colour matrix:  l = .3r + .59g + .11b;  r' = r + (1.06l + 6 − r)·a, etc.
ui.ColorFilter? desatFilter(double amount) {
  if (amount <= 0.001) return null;
  final a = amount;
  final k = 1 - a;
  // Rows: r', g', b', a'. Offsets are in 0..255 space.
  return ui.ColorFilter.matrix(<double>[
    k + a * 1.06 * 0.3, a * 1.06 * 0.59, a * 1.06 * 0.11, 0, 6 * a,
    a * 0.3, k + a * 0.59, a * 0.11, 0, 2 * a,
    a * 0.9 * 0.3, a * 0.9 * 0.59, k + a * 0.9 * 0.11, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}
