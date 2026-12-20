// Plain data the game loop changes and the renderer / HUD read.
import 'blank.dart';
import 'board.dart';
import 'chars.dart';

class Fx {
  final int id;
  final String name;
  final double x;
  final double y;
  final int z;
  final double size;
  double t = 0;
  final double dur;
  final bool ground;
  final double lift;
  final double? alpha;
  Fx({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    required this.z,
    required this.size,
    required this.dur,
    required this.ground,
    required this.lift,
    this.alpha,
  });
}

class Ribbon {
  final int fx;
  final int fy;
  final int fz;
  final int tx;
  final int ty;
  final int tz;
  double t = 0;
  Ribbon(this.fx, this.fy, this.fz, this.tx, this.ty, this.tz);
}

class Toast {
  final String text;
  double t = 0;
  final double dur;
  final String who;
  Toast(this.text, this.dur, this.who);
}

class Win {
  double t = 0;
  final List<bool> stars;
  final bool frag;
  bool restored = false;
  bool shown = false;
  bool crown = false;
  Win(this.stars, this.frag);
}

class Objective {
  final String type;
  final String? key;
  final num goal;
  final String label;
  const Objective({required this.type, this.key, this.goal = 0, required this.label});

  factory Objective.fromJson(Map<String, dynamic> j) => Objective(
        type: j['type'] as String? ?? 'together',
        key: j['key'] as String?,
        goal: (j['goal'] as num?) ?? 0,
        label: j['label'] as String? ?? '',
      );
}

class AimCell {
  final int x;
  final int y;
  final int z;
  const AimCell(this.x, this.y, this.z);
}

class AimView {
  final String kind; // thread | sweep
  final List<AimCell> cells;
  const AimView(this.kind, this.cells);
}

class RecycleHere {
  final int cost;
  final bool locked;
  final bool greedy;
  const RecycleHere(this.cost, this.locked, [this.greedy = false]);
}

/// Where a stage sits: its world and the area inside it (GDD §9).
class AreaInfo {
  final String id;
  final String name;
  final String? image;
  final String world;
  const AreaInfo(this.id, this.name, this.image, this.world);
}

/// The painting shown once when the party walks into a new area.
class AreaIntroCard {
  final AreaInfo area;
  double t = 0;
  AreaIntroCard(this.area);
}

/// The full-screen boss phase painting.
class BossSplash {
  final String boss;
  final int phase;
  double t = 0;
  BossSplash(this.boss, this.phase);
}

class StageRecord {
  List<bool> stars;
  bool frag;
  bool cleared;
  bool crown;
  StageRecord({List<bool>? stars, this.frag = false, this.cleared = false, this.crown = false}) : stars = stars ?? [false, false, false];

  Map<String, dynamic> toJson() => {'stars': stars, 'frag': frag, 'cleared': cleared, if (crown) 'crown': true};

  factory StageRecord.fromJson(Map<String, dynamic> j) => StageRecord(
        stars: ((j['stars'] as List?) ?? const [false, false, false]).map((e) => e == true).toList(),
        frag: j['frag'] == true,
        cleared: j['cleared'] == true,
        crown: j['crown'] == true,
      );
}

const int saveVersion = 1;

class Progress {
  int version = saveVersion;
  Map<String, StageRecord> stages = {};
  bool restored = false;
  bool music = true;
  bool sfx = true;
  Set<String> bosses = {};
  bool unlockAll = false; // cheat: every stage open

  Map<String, dynamic> toJson() => {
        'version': version,
        'stages': stages.map((k, v) => MapEntry(k, v.toJson())),
        'restored': restored,
        if (bosses.isNotEmpty) 'bosses': bosses.toList(),
        if (unlockAll) 'unlockAll': true,
        'music': music,
        'sfx': sfx,
      };

  static Progress read(Object? data) {
    final base = Progress();
    if (data is! Map || data['version'] != saveVersion || data['stages'] is! Map) return base;
    final stages = data['stages'] as Map;
    base.stages = {
      for (final e in stages.entries)
        if (e.value is Map) e.key as String: StageRecord.fromJson(Map<String, dynamic>.from(e.value as Map)),
    };
    base.restored = data['restored'] == true;
    base.bosses = {for (final b in (data['bosses'] as List? ?? const [])) '$b'};
    base.unlockAll = data['unlockAll'] == true;
    base.music = data['music'] != false;
    base.sfx = data['sfx'] != false;
    return base;
  }
}

class ResultData {
  final String key;
  final String stageLabel;
  final String levelName;
  final List<bool> stars;
  final List<String> objectives;
  final bool fragment;
  final bool restored;
  final bool hasNext;
  final bool crown;
  final int? par;
  final int skillsUsed;
  const ResultData({
    this.crown = false,
    this.par,
    this.skillsUsed = 0,
    required this.key,
    required this.stageLabel,
    required this.levelName,
    required this.stars,
    required this.objectives,
    required this.fragment,
    required this.restored,
    required this.hasNext,
  });
}

class MapStage {
  final String label;
  final List<bool> stars;
  final bool frag;
  final bool cleared;
  final bool locked;
  final bool current;
  final int index;
  final String? area;
  final bool crown;
  final bool boss;
  const MapStage(this.label, this.stars, this.frag, this.cleared, this.locked, this.current,
      {this.index = 0, this.area, this.crown = false, this.boss = false});
}

class MapArea {
  final String id;
  final String name;
  final String? image;
  const MapArea(this.id, this.name, this.image);
}

class MapWorld {
  final String id;
  final String name;
  final String pigment;
  final bool playable;
  final List<MapArea> areas;
  const MapWorld(this.id, this.name, this.pigment, this.playable, this.areas);
}

class MapData {
  final List<MapStage> stages;
  final int totalStars;
  final int maxStars;
  final int frags;
  final bool restored;
  final List<MapArea> areas;
  final List<MapWorld> worlds;
  final int crowns;
  const MapData(this.stages, this.totalStars, this.maxStars, this.frags, this.restored,
      {this.areas = const [], this.worlds = const [], this.crowns = 0});
}

class GameState {
  bool ready = false;
  String? loadError;
  String? screen;
  double time = 0;
  int levelIndex = 0;
  String levelId = 'lv_1';
  String levelName = '';
  String stageLabel = '1-1';
  Board? board;
  Map<String, Char> chars = {};
  String active = 'nero';
  double ink = 100;
  int dust = 0;
  int dustGot = 0;
  int falls = 0;
  Pt? aim;
  AimView? aimView;
  List<Fx> fx = [];
  List<Ribbon> ribbons = [];
  Toast? toast;
  Blank? blank;
  Win? win;
  double? spread; // the colour-spread clock after the boss
  double desat = 0.7;
  bool showMemory = false;
  List<Objective> objectives = [];
  List<bool> objectiveDone = [false, false, false];
  bool objectivesOpen = true;
  double objectivesT = 0;
  Map<String, bool> disabled = {};
  RecycleHere? recycleHere;
  ResultData? resultData;
  Map<String, bool> tips = {};
  int seed = 1;
  bool refilling = false;
  Progress progress;
  AreaInfo? area;
  String? mapArea; // which area the map screen is showing
  String? hubPlace; // which Kota Easel place is open (null: the town square)
  AreaIntroCard? areaIntro;
  BossSplash? bossSplash;
  int? par;
  int skillsUsed = 0;

  // HUD feedback: which button to shake / pulse, bumped on each event.
  String? shakeSlot;
  int shakeNonce = 0;

  GameState(this.progress);
}
