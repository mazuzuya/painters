// The game frame: a frame-driven loop over Game, the world canvas, the HUD,
// the screens and the loading cover. Keyboard and pointer input only record
// intent on game.input; Game.update() acts on it.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../game/audio.dart';
import '../game/game.dart';
import 'hud.dart';
import 'screens.dart';
import 'widgets.dart';

class GameView extends StatefulWidget {
  /// Sound is loaded from assets/audio at start-up; tests turn it off.
  final bool audio;
  const GameView({super.key, this.audio = true});

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Game? _game;

  @visibleForTesting
  Game? get debugGame => _game;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final FocusNode _focus = FocusNode();
  // The world canvas repaints every frame through this notifier, without
  // rebuilding any widget. The HUD rebuilds only when what it shows changes.
  final ValueNotifier<int> _frame = ValueNotifier(0);
  String _hud = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick);
    _start();
  }

  Future<void> _start() async {
    final game = await Game.create();
    if (!mounted) return;
    if (widget.audio) game.attachAudio(AssetAudio(game.tweaks));
    setState(() => _game = game);
    await game.loadArt();
    if (!mounted) return;
    _last = Duration.zero;
    _ticker.start();
    setState(() {});
    _precachePanels(game);
  }

  /// Decode the paintings the map, hub and area cards show, at the sizes
  /// they are drawn, so opening a panel never stalls on image decoding.
  void _precachePanels(Game game) {
    const hub = 'assets/inkbound/areas/';
    final jobs = <ImageProvider>[
      ResizeImage(const AssetImage('${hub}kota_easel.webp'), width: 512),
      for (final p in const ['bengkel_tuan_gir', 'lapak_bibi_pantul', 'galeri', 'papan_tanda_tangan']) ...[
        ResizeImage(AssetImage('$hub$p.webp'), width: 256),
        ResizeImage(AssetImage('$hub$p.webp'), width: 512),
      ],
    ];
    for (var ph = 1; ph <= 3; ph++) {
      jobs.add(AssetImage('assets/inkbound/boss_phases/penjaga_gir_kosong_$ph.webp'));
    }
    for (final g in game.groups) {
      final areas = ((g['areas'] as List?) ?? const []).cast<Map>();
      for (var i = 0; i < areas.length; i++) {
        final img = areas[i]['image'] as String?;
        if (img == null) continue;
        if (i == 0) jobs.add(ResizeImage(AssetImage(img), width: 128));
        if (g['id'] == game.levelList.first['group']) {
          jobs.add(ResizeImage(AssetImage(img), width: 512));
          jobs.add(AssetImage(img));
        }
      }
    }
    // One at a time, after the first frames, so start-up stays smooth.
    Future<void>(() async {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      for (final p in jobs) {
        if (!mounted) return;
        await precacheImage(p, context);
      }
    });
  }

  void _tick(Duration elapsed) {
    final g = _game;
    if (g == null) return;
    // The loop owns the clock: game time arrives as dt seconds (capped so a
    // stall does not teleport anyone).
    final dt = _last == Duration.zero ? 1 / 60 : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    g.update(math.min(0.1, math.max(0, dt)));
    // Behind the map, hub and pause panels the world is dimmed and still:
    // stop repainting it so the panel costs nothing per frame.
    final scr = g.state.screen;
    if (scr == null || scr == 'screen:result') _frame.value++;
    final sig = hudSignature(g);
    if (sig != _hud) {
      _hud = sig;
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _onBlur();
  }

  void _onBlur() {
    final g = _game;
    if (g == null) return;
    g.input.keys = [];
    g.input.stickDir = null;
    g.input.hold = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _focus.dispose();
    _frame.dispose();
    _game?.destroy();
    super.dispose();
  }

  // ---- keyboard ----
  static final Map<LogicalKeyboardKey, String> _keyDir = {
    LogicalKeyboardKey.keyW: 'yn',
    LogicalKeyboardKey.arrowUp: 'yn',
    LogicalKeyboardKey.keyD: 'xp',
    LogicalKeyboardKey.arrowRight: 'xp',
    LogicalKeyboardKey.keyS: 'yp',
    LogicalKeyboardKey.arrowDown: 'yp',
    LogicalKeyboardKey.keyA: 'xn',
    LogicalKeyboardKey.arrowLeft: 'xn',
  };
  static final Map<LogicalKeyboardKey, String> _keyCmd = {
    LogicalKeyboardKey.keyE: 'primary',
    LogicalKeyboardKey.digit1: 'a',
    LogicalKeyboardKey.digit2: 'b',
    LogicalKeyboardKey.digit3: 'b',
    LogicalKeyboardKey.space: 'jump',
    LogicalKeyboardKey.keyQ: 'swap',
    LogicalKeyboardKey.keyR: 'restart',
    LogicalKeyboardKey.escape: 'pause',
    LogicalKeyboardKey.keyP: 'pause',
    LogicalKeyboardKey.enter: 'confirm',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final g = _game;
    if (g == null) return KeyEventResult.ignored;
    final input = g.input;
    final dir = _keyDir[e.logicalKey];
    if (e is KeyUpEvent) {
      if (dir != null) input.keys = input.keys.where((k) => k != dir).toList();
      return dir != null ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final repeat = e is KeyRepeatEvent;
    if (repeat && dir == null) return KeyEventResult.ignored;
    input.gesture = true;
    if (dir != null) {
      if (!input.keys.contains(dir)) input.keys.add(dir);
      // A quick tap still moves one tile, even if released before the next frame.
      if (!repeat) input.buffer = MoveBuffer(dir, 0.3);
      return KeyEventResult.handled;
    }
    final cmd = _keyCmd[e.logicalKey];
    if (cmd != null) {
      input.queue.add(cmd);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final g = _game;
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final cq = Cq(size.width, size.height);
    final ready = g != null && g.state.ready;
    final m = HudMetrics(cq, safe);
    if (ready) {
      g.renderer!.setPlayRect(m.playRect());
      g.renderer!.dpr = MediaQuery.devicePixelRatioOf(context);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && ready) g.input.queue.add('back');
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: ColoredBox(
          color: const Color(0xFFa9d2ec),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ready)
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    _focus.requestFocus();
                    g.input.gesture = true;
                    g.input.tap = e.localPosition;
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _WorldPainter(g, _frame),
                      size: Size.infinite,
                      // Behind a panel the world stands still: let the engine keep it as a raster.
                      isComplex: true,
                      willChange: g.state.screen == null || g.state.screen == 'screen:result',
                    ),
                  ),
                ),
              if (ready)
                Padding(
                  padding: safe,
                  child: Hud(game: g, m: m),
                ),
              if (ready && g.state.screen != null)
                RepaintBoundary(
                  child: ScreenOverlay(game: g, cq: cq, safe: safe),
                ),
              if (!ready) _Loading(cq: cq, error: g?.state.loadError),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything the HUD and the screens read. When it is unchanged, the frame
/// only repaints the world canvas.
String hudSignature(Game g) {
  final s = g.state;
  final b = StringBuffer()
    ..write(s.ready)
    ..write('|${s.levelId}|${s.stageLabel}|${s.screen}|${s.active}|${s.ink.round()}|${s.dust}|${s.dustGot}')
    ..write('|${s.disabled['primary']}${s.disabled['a']}${s.disabled['b']}')
    ..write('|${s.recycleHere?.cost},${s.recycleHere?.locked},${s.recycleHere?.greedy}')
    ..write('|${identityHashCode(s.toast)}|${s.objectivesOpen}|${s.objectiveDone}|${s.objectives.length}')
    ..write('|${s.win != null}|${s.showMemory}|${s.shakeNonce}|${s.shakeSlot}')
    ..write('|${s.chars['nero']?.waiting}${s.chars['momo']?.waiting}')
    ..write('|${s.progress.music}${s.progress.sfx}|${s.mapArea}|${s.hubPlace}|${s.progress.unlockAll}|${identityHashCode(s.resultData)}|${s.loadError}');
  final a = s.areaIntro;
  if (a != null) b.write('|A${identityHashCode(a)}:${a.t > 2.6 ? (a.t * 30).round() : 0}');
  final bs = s.bossSplash;
  if (bs != null) b.write('|B${identityHashCode(bs)}:${bs.t < 0.3 || bs.t > 1.7 ? (bs.t * 30).round() : 0}');
  return b.toString();
}

class _WorldPainter extends CustomPainter {
  final Game game;
  _WorldPainter(this.game, Listenable frame) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    game.renderer?.render(canvas, size, game.state);
  }

  @override
  bool shouldRepaint(_WorldPainter old) => true;
}

class _Loading extends StatefulWidget {
  final Cq cq;
  final String? error;
  const _Loading({required this.cq, this.error});

  @override
  State<_Loading> createState() => _LoadingState();
}

class _LoadingState extends State<_Loading> with SingleTickerProviderStateMixin {
  late final AnimationController _drip = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _drip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cq = widget.cq;
    final logo = math.min(math.min(cq.cqw * 70, cq.cqh * 40), 360.0);
    return Container(
      // Same purple and logo as the Android splash, so start-up is one picture.
      color: const Color(0xFF180221),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/images/logo.png', key: const ValueKey('loading-logo'), width: logo, height: logo, cacheWidth: 720, filterQuality: FilterQuality.medium),
          if (widget.error != null) ...[
            const SizedBox(height: 6),
            Text('Gagal memuat. Muat ulang halaman.', style: ui(cq.m(14, 4, 20), weight: FontWeight.w600, color: const Color(0xFFfecaca))),
          ],
          const SizedBox(height: 6 + 12),
          AnimatedBuilder(
            animation: _drip,
            builder: (context, _) {
              final v = Curves.easeInOut.transform(_drip.value < 0.5 ? _drip.value * 2 : (1 - _drip.value) * 2);
              return Transform.translate(
                offset: Offset(0, 10 * v),
                child: Opacity(
                  opacity: 1 - 0.4 * v,
                  child: Transform.rotate(
                    angle: -math.pi / 4,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: const BoxDecoration(
                        color: violet,
                        borderRadius: BorderRadius.only(topLeft: Radius.circular(11), topRight: Radius.circular(11), bottomRight: Radius.circular(11)),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
