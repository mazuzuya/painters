// The interface over the world: party portraits, objectives, hint bubble,
// joystick and skill buttons. Handlers only record intent; update() acts on it.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/game.dart';
import '../game/game_state.dart';
import '../game/sprites.dart';
import 'icons.dart';
import 'widgets.dart';

class _SkillDef {
  final String icon;
  final String label;
  final String? costKey;
  final String unit;
  final int? cost;
  const _SkillDef(this.icon, this.label, {this.costKey, this.unit = '', this.cost});
}

const Map<String, Map<String, _SkillDef>> _skills = {
  'nero': {
    'primary': _SkillDef('ink_thread', 'Ink Thread', costKey: 'threadCost', unit: '%'),
    'a': _SkillDef('ink_pulse', 'Ink Pulse', costKey: 'pulseCost', unit: '%'),
    'b': _SkillDef('ink_lock', 'Ink Lock', costKey: 'lockCost', unit: '%'),
  },
  'momo': {
    'primary': _SkillDef('clean_sweep', 'Clean Sweep'),
    'a': _SkillDef('echo_reveal', 'Echo Reveal', cost: 1),
    'b': _SkillDef('rewind_echo', 'Rewind', cost: 2),
  },
};

/// Pixel geometry of the HUD, shared with the renderer's play rect.
class HudMetrics {
  final Cq cq;
  final EdgeInsets safe;
  HudMetrics(this.cq, this.safe);

  double get pad => cq.m(6, 2, 12);
  double get cardS => cq.m(48, 14, 66);
  double get pillFont => cq.m(12, 3.3, 15);
  double get cardH => cardS - 9 + pillFont * 1.25 + 6;
  double get topbarH => pad * 2 + math.max(cardH, 44);
  double get controlsH => cq.m(160, 44, 206);
  double get stick => cq.m(100, 29, 136);
  double get p => cq.m(64, 18, 82);
  double get s => cq.m(46, 13, 56);

  /// The world draws between the top bar and the upper part of the controls.
  Rect playRect() {
    final w = cq.w, h = cq.h;
    final top = safe.top + topbarH + 6;
    final controlsTop = h - safe.bottom - controlsH;
    final bottom = math.min(h - 4, controlsTop + controlsH * 0.4);
    return Rect.fromLTWH(8, top, math.max(40, w - 16), math.max(60, bottom - top));
  }
}

class Hud extends StatelessWidget {
  final Game game;
  final HudMetrics m;
  const Hud({super.key, required this.game, required this.m});

  GameState get state => game.state;
  Sprites? get sprites => game.sprites;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: 0, right: 0, top: 0, child: _topbar()),
        if (s.objectivesOpen && s.screen == null && s.win == null)
          Positioned(top: m.cardS + m.cq.m(22, 5, 30), right: m.pad, child: _objectives(context)),
        if (s.toast != null && s.screen == null)
          Positioned(
            left: 0,
            right: 0,
            bottom: m.controlsH + 6,
            child: IgnorePointer(child: Center(child: _toast(context))),
          ),
        if (s.areaIntro != null && s.screen == null)
          Positioned(
            left: 0,
            right: 0,
            top: m.cardS + m.cq.m(30, 8, 44),
            child: IgnorePointer(child: Center(child: _areaCard(s.areaIntro!))),
          ),
        if (s.bossSplash != null && s.screen == null)
          Positioned.fill(child: IgnorePointer(child: _bossSplash(s.bossSplash!))),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: m.controlsH,
          child: AnimatedOpacity(
            opacity: s.win != null ? 0.35 : 1,
            duration: const Duration(milliseconds: 300),
            child: _Controls(game: game, m: m),
          ),
        ),
      ],
    );
  }

  // ---- top bar ----
  Widget _topbar() {
    return Padding(
      padding: EdgeInsets.all(m.pad),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PartyCard(game: game, id: 'nero', m: m),
              SizedBox(width: m.cq.m(8, 2.6, 14)),
              _PartyCard(game: game, id: 'momo', m: m),
            ],
          ),
          const SizedBox(width: 8),
          // On narrow phones the corner shrinks to fit instead of running off-screen.
          Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topRight, child: _corner())),
        ],
      ),
    );
  }

  Widget _corner() {
    final s = state;
    final gap = m.cq.m(6, 2, 12);
    final pip = m.cq.m(14, 4.2, 20);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _Tap(
          onTap: () => game.input.queue.add('objectives'),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: pillDeco(),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(s.stageLabel, style: ui(m.cq.m(14, 4, 18), weight: FontWeight.w700)),
              const SizedBox(width: 6),
              for (var i = 0; i < s.objectiveDone.length; i++) ...[
                if (i > 0) SizedBox(width: (m.cq.cqw * 0.8).clamp(2.0, 6.0)),
                AtlasIcon(sprites, s.objectiveDone[i] ? 'star' : 'star_empty', size: pip),
              ],
            ]),
          ),
        ),
        SizedBox(width: gap),
        _IconBtn(
          icon: Svg.eye,
          on: s.showMemory,
          onTap: () => game.input.queue.add('eye'),
        ),
        SizedBox(width: gap),
        _IconBtn(icon: Svg.pause, onTap: () => game.input.queue.add('pause')),
      ],
    );
  }

  // ---- objectives ----
  String _objectiveText(Objective o) {
    if (o.type == 'dust') return '${o.label} (${math.min(state.dustGot, o.goal.toInt())}/${o.goal.toInt()})';
    return o.label;
  }

  Widget _objectives(BuildContext context) {
    final s = state;
    final maxW = math.min(m.cq.w * 0.8, 340.0);
    final li = m.cq.m(12, 3.3, 15);
    return _Tap(
      onTap: () => game.input.queue.add('objectives'),
      child: PopIn(
        key: ValueKey('obj:${s.levelId}'),
        child: Container(
          constraints: BoxConstraints(maxWidth: maxW),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color.fromRGBO(15, 23, 42, 0.8),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color.fromRGBO(170, 190, 225, 0.35), width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.levelName, style: ui(m.cq.m(13, 3.6, 16), weight: FontWeight.w700, color: const Color(0xFFe9d5ff))),
              const SizedBox(height: 4),
              for (var i = 0; i < s.objectives.length; i++) ...[
                if (i > 0) const SizedBox(height: 3),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  AtlasIcon(sprites, s.objectiveDone[i] ? 'star' : 'star_empty', size: 18),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      _objectiveText(s.objectives[i]),
                      style: ui(li, height: 1.25, color: s.objectiveDone[i] ? const Color(0xFFfde68a) : textColor),
                    ),
                  ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---- area painting, shown once on entering a new area ----
  Widget _areaCard(AreaIntroCard c) {
    final a = c.area;
    final w = math.min(m.cq.w * 0.62, 260.0);
    final fade = c.t > 2.6 ? (1 - (c.t - 2.6) / 0.6).clamp(0.0, 1.0) : 1.0;
    return Opacity(
      opacity: fade,
      child: PopIn(
        key: ObjectKey(c),
        duration: const Duration(milliseconds: 350),
        child: Container(
          width: w,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFc4b5fd), width: 3),
            boxShadow: const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.45), offset: Offset(0, 6), blurRadius: 10)],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            if (a.image != null) AspectRatio(aspectRatio: 1.6, child: Image.asset(a.image!, fit: BoxFit.cover)),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color.fromRGBO(15, 23, 42, 0), Color.fromRGBO(15, 23, 42, 0.9)],
                  ),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(a.world, style: ui(m.cq.m(11, 3, 13), color: const Color(0xFFc4b5fd), weight: FontWeight.w600)),
                  Text('Wilayah: ${a.name}', style: ui(m.cq.m(16, 4.4, 20), weight: FontWeight.w700)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---- boss phase painting ----
  Widget _bossSplash(BossSplash b) {
    final k = b.t < 0.3 ? b.t / 0.3 : (b.t > 1.7 ? (1 - (b.t - 1.7) / 0.5).clamp(0.0, 1.0) : 1.0);
    const names = {1: 'Fase 1 · Sapuan Baris', 2: 'Fase 2 · Gir Berbalik', 3: 'Fase 3 · Membaca Jejakmu'};
    return Opacity(
      opacity: k,
      child: Container(
        color: const Color.fromRGBO(10, 8, 24, 0.6),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: math.min(m.cq.w * 0.8, 340.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gold, width: 3),
            ),
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(aspectRatio: 1, child: Image.asset('assets/inkbound/boss_phases/${b.boss}_${b.phase}.webp', fit: BoxFit.cover)),
          ),
          const SizedBox(height: 10),
          Text('Penjaga Gir Kosong', style: ui(m.cq.m(20, 5.5, 26), weight: FontWeight.w700)),
          Text(names[b.phase] ?? '', style: ui(m.cq.m(14, 3.8, 17), color: const Color(0xFFfde68a), weight: FontWeight.w600)),
        ]),
      ),
    );
  }

  // ---- hint bubble ----
  Widget _toast(BuildContext context) {
    final t = state.toast!;
    final maxW = math.min(m.cq.w * 0.92, 440.0);
    return PopIn(
      key: ObjectKey(t),
      duration: const Duration(milliseconds: 220),
      child: Container(
        constraints: BoxConstraints(maxWidth: maxW),
        padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(15, 23, 42, 0.88),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color.fromRGBO(167, 139, 250, 0.65), width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 38,
            height: 38,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: const Color(0xFF2a3658), borderRadius: BorderRadius.circular(10)),
            child: t.who == 'momo' || t.who == 'nero'
                ? AtlasIcon(sprites, t.who == 'momo' ? 'portrait_momo' : 'portrait_nero')
                : AtlasIcon(sprites, t.who, sheet: inkKey('npc_easel')),
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(t.text, style: ui(m.cq.m(13, 3.7, 16), weight: FontWeight.w600, height: 1.25))),
        ]),
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const _Tap({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child);
}

class _IconBtn extends StatelessWidget {
  final Svg icon;
  final bool on;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.onTap, this.on = false});

  @override
  Widget build(BuildContext context) => _Tap(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? const Color(0xFF0e7490) : navy,
            border: Border.all(color: on ? const Color(0xFFbae6fd) : ring, width: 2),
          ),
          child: SvgIcon(icon),
        ),
      );
}

// ---- party portraits: tap switches, hold (0.5 s) tells that character to wait here ----
class _PartyCard extends StatelessWidget {
  final Game game;
  final String id;
  final HudMetrics m;
  const _PartyCard({required this.game, required this.id, required this.m});

  @override
  Widget build(BuildContext context) {
    final s = game.state;
    final active = s.active == id;
    final waiting = s.chars[id]?.waiting ?? false;
    final size = m.cardS;
    final activeColor = id == 'momo' ? cyan : gold;
    final low = s.ink < game.tweaks.n('threadCost');
    final pf = m.pillFont;
    final input = game.input;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        input.gesture = true;
        input.hold = Hold(id);
      },
      onPointerUp: (_) {
        final h = input.hold;
        if (h != null && h.char == id) {
          if (!h.done) input.queue.add('select:$id');
          input.hold = null;
        }
      },
      onPointerCancel: (_) => input.hold = null,
      child: SizedBox(
        width: size + 14,
        height: m.cardH,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: active ? -1 : 0,
              child: Container(
                width: size,
                height: size,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * 0.24),
                  gradient: const RadialGradient(
                    center: Alignment(0, -0.3),
                    radius: 0.7,
                    colors: [Color(0xFF3b4a72), Color(0xFF1b2540)],
                  ),
                  border: Border.all(color: active ? activeColor : ring, width: 3),
                  boxShadow: [
                    if (active) BoxShadow(color: activeColor.withValues(alpha: 0.35), spreadRadius: 3),
                    const BoxShadow(color: Color.fromRGBO(10, 14, 30, 0.45), offset: Offset(0, 3)),
                  ],
                ),
                child: AtlasIcon(game.sprites, 'portrait_$id'),
              ),
            ),
            Positioned(
              top: size - 9,
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 1, 8, 1),
                decoration: pillDeco(bg: navySolid),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AtlasIcon(game.sprites, id == 'nero' ? 'ink_vial' : 'dust', size: pf * 1.25),
                  const SizedBox(width: 3),
                  Text(
                    id == 'nero' ? '${s.ink.round()}%' : '${s.dust}',
                    style: ui(pf, weight: FontWeight.w700, height: 1.15, color: id == 'nero' && low ? const Color(0xFFfca5a5) : textColor)
                        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ]),
              ),
            ),
            if (waiting)
              Positioned(
                top: -6,
                right: -2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: pillDeco(bg: const Color(0xFF0e7490), border: const Color(0xFFe0f2fe)),
                  child: Text('Zz', style: ui(12, weight: FontWeight.w700, height: 1.3)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---- controls ----
class _Controls extends StatelessWidget {
  final Game game;
  final HudMetrics m;
  const _Controls({required this.game, required this.m});

  @override
  Widget build(BuildContext context) {
    final s = game.state;
    final cq = m.cq;
    final p = m.p, sz = m.s, stick = m.stick;
    final set = _skills[s.active]!;

    Widget skill(String slot, double size, {bool primary = false}) {
      var def = set[slot]!;
      num? cost = def.cost;
      if (def.costKey != null) cost = game.tweaks.n(def.costKey!).round();
      if (s.active == 'momo' && slot == 'b' && s.recycleHere != null) {
        def = const _SkillDef('recycle_dust', 'Recycle');
        cost = s.recycleHere!.cost;
        if (s.recycleHere!.greedy) {
          return _SkillButton(
            game: game,
            act: slot,
            size: size,
            primary: primary,
            icon: def.icon,
            label: 'Pompa Rakus',
            cost: 'SEMUA',
            disabled: s.disabled[slot] ?? false,
          );
        }
      }
      return _SkillButton(
        game: game,
        act: slot,
        size: size,
        primary: primary,
        icon: def.icon,
        label: def.label,
        cost: cost != null ? '$cost${def.unit}' : null,
        disabled: s.disabled[slot] ?? false,
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: cq.m(8, 3, 18),
          bottom: cq.m(10, 3, 18),
          width: stick,
          height: stick,
          child: _Stick(input: game.input, size: stick),
        ),
        Positioned(
          left: stick + cq.m(14, 5, 30),
          bottom: cq.m(22, 5, 30),
          child: _SkillButton(game: game, act: 'swap', size: sz, icon: 'swap', label: 'Tukar'),
        ),
        Positioned(
          right: cq.m(4, 2, 14),
          bottom: cq.m(12, 3, 18),
          width: p + sz + 24,
          height: p + sz + 40,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(right: 0, bottom: 14, child: skill('primary', p, primary: true)),
            Positioned(
              right: p + 16,
              bottom: 6,
              child: _SkillButton(game: game, act: 'jump', size: sz, icon: 'jump', label: 'Lompat'),
            ),
            Positioned(right: p + 16, bottom: sz + 30, child: skill('a', sz)),
            Positioned(right: (p - sz) / 2, bottom: p + 36, child: skill('b', sz)),
          ]),
        ),
      ],
    );
  }
}

/// Skill buttons act on press; they bounce when pressed and wobble when refused.
class _SkillButton extends StatefulWidget {
  final Game game;
  final String act;
  final double size;
  final bool primary;
  final String icon;
  final String label;
  final String? cost;
  final bool disabled;
  const _SkillButton({
    required this.game,
    required this.act,
    required this.size,
    required this.icon,
    required this.label,
    this.primary = false,
    this.cost,
    this.disabled = false,
  });

  @override
  State<_SkillButton> createState() => _SkillButtonState();
}

class _SkillButtonState extends State<_SkillButton> with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
  int _seenShake = 0;

  @override
  void initState() {
    super.initState();
    _seenShake = widget.game.state.shakeNonce;
  }

  @override
  void didUpdateWidget(covariant _SkillButton old) {
    super.didUpdateWidget(old);
    final s = widget.game.state;
    if (s.shakeNonce != _seenShake) {
      _seenShake = s.shakeNonce;
      if (s.shakeSlot == widget.act) _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _press.dispose();
    _shake.dispose();
    super.dispose();
  }

  double _pressScale(double v) {
    final e = Curves.easeOut.transform(v);
    return e < 0.4 ? 1 - 0.18 * (e / 0.4) : 0.82 + 0.18 * ((e - 0.4) / 0.6);
  }

  double _wobble(double v) {
    const keys = [0.0, 10.0, -7.0, 4.0, -2.0, 0.0];
    final e = Curves.easeOut.transform(v) * 5;
    final i = e.floor().clamp(0, 4);
    final f = e - i;
    return (keys[i] + (keys[i + 1] - keys[i]) * f) * math.pi / 180;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    Widget btn = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: widget.primary ? const Color.fromRGBO(196, 181, 253, 0.85) : ring, width: 2),
        gradient: RadialGradient(
          center: const Alignment(0, -0.4),
          radius: widget.primary ? 0.78 : 0.75,
          colors: widget.primary ? const [Color(0xFF4c3a86), Color(0xFF1e1640)] : const [Color(0xFF34436b), Color(0xFF1b2540)],
        ),
        boxShadow: const [BoxShadow(color: Color.fromRGBO(10, 14, 30, 0.5), offset: Offset(0, 3))],
      ),
      child: AnimatedBuilder(
        animation: Listenable.merge([_press, _shake]),
        builder: (context, child) => Transform.rotate(
          angle: _shake.isAnimating ? _wobble(_shake.value) : 0,
          child: Transform.scale(scale: _press.isAnimating ? _pressScale(_press.value) : 1, child: child),
        ),
        child: SizedBox(
          width: size * 0.72,
          height: size * 0.72,
          child: AtlasIcon(widget.game.sprites, widget.icon),
        ),
      ),
    );
    if (widget.disabled) {
      btn = Opacity(opacity: 0.55, child: ColorFiltered(colorFilter: grayscale(0.7), child: btn));
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        final input = widget.game.input;
        input.gesture = true;
        input.queue.add(widget.act);
        _press.forward(from: 0);
      },
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          btn,
          if (widget.cost != null)
            Positioned(
              top: -5,
              right: -7,
              child: Container(
                constraints: const BoxConstraints(minWidth: 22),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: pillDeco(bg: const Color(0xFF6d28d9), border: const Color(0xFFede9fe)),
                child: Text(widget.cost!, textAlign: TextAlign.center, style: ui(11, weight: FontWeight.w700, height: 1.35)),
              ),
            ),
          Positioned(
            top: size + 2,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: const Color.fromRGBO(15, 23, 42, 0.62), borderRadius: BorderRadius.circular(8)),
                child: Text(widget.label, softWrap: false, style: ui(_lblSize(context), weight: FontWeight.w600, height: 1.3)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  double _lblSize(BuildContext context) {
    final mq = MediaQuery.sizeOf(context);
    return Cq(mq.width, mq.height).m(10, 2.8, 12);
  }
}

/// Joystick: the vector is rotated 45° into the isometric grid's four directions.
class _Stick extends StatefulWidget {
  final GameInput input;
  final double size;
  const _Stick({required this.input, required this.size});

  @override
  State<_Stick> createState() => _StickState();
}

class _StickState extends State<_Stick> {
  int? _pointer;
  Offset _knob = Offset.zero;

  void _move(Offset local) {
    final r = widget.size;
    var d = local - Offset(r / 2, r / 2);
    final max = r * 0.36;
    final len = d.distance;
    if (len > max) d = d / len * max;
    setState(() => _knob = d);
    if (len < r * 0.12) {
      widget.input.stickDir = null;
      return;
    }
    // Each screen quadrant is one isometric direction: down-right +x, up-right −y,
    // down-left +y, up-left −x.
    widget.input.stickDir = d.dx >= 0 ? (d.dy >= 0 ? 'xp' : 'yn') : (d.dy >= 0 ? 'yp' : 'xn');
  }

  void _end(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    widget.input.stickDir = null;
    setState(() => _knob = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final held = _pointer != null;
    final r = widget.size;
    final k = r * 0.42;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_pointer != null) return;
        _pointer = e.pointer;
        widget.input.gesture = true;
        _move(e.localPosition);
      },
      onPointerMove: (e) {
        if (e.pointer == _pointer) _move(e.localPosition);
      },
      onPointerUp: _end,
      onPointerCancel: _end,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(colors: [Color.fromRGBO(255, 255, 255, 0.1), Color.fromRGBO(30, 41, 70, 0.35)]),
            border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.5), width: 2),
          ),
        ),
        Positioned.fill(child: CustomPaint(painter: _ArrowsPainter())),
        Positioned(
          left: r / 2 - k / 2 + _knob.dx,
          top: r / 2 - k / 2 + _knob.dy,
          width: k,
          height: k,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.2, -0.3),
                colors: held
                    ? const [Colors.white, Color(0xFFc4b5fd)]
                    : const [Color.fromRGBO(255, 255, 255, 0.85), Color.fromRGBO(200, 210, 235, 0.55)],
              ),
              border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.8), width: 2),
              boxShadow: const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.2), offset: Offset(0, 3), blurRadius: 8)],
            ),
          ),
        ),
      ]),
    );
  }
}

// The four isometric directions sit on the diagonals.
class _ArrowsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final paint = Paint()..color = const Color.fromRGBO(255, 255, 255, 0.85);
    for (final deg in [45.0, 135.0, 225.0, 315.0]) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(deg * math.pi / 180);
      canvas.translate(0, -size.width * 0.4);
      // a 14×10 triangle pointing outward, its base 2px below the anchor
      final path = Path()
        ..moveTo(-7, 2)
        ..lineTo(7, 2)
        ..lineTo(0, -8)
        ..close();
      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ArrowsPainter old) => false;
}
