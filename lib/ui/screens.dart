// The map, result and pause screens, shown over the world.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/game.dart';
import '../game/game_state.dart';
import '../game/sprites.dart';
import 'icons.dart';
import 'widgets.dart';

class ScreenOverlay extends StatelessWidget {
  final Game game;
  final Cq cq;
  final EdgeInsets safe;
  const ScreenOverlay({super.key, required this.game, required this.cq, required this.safe});

  Sprites? get sprites => game.sprites;
  void _cmd(String c) {
    game.input.gesture = true;
    game.input.queue.add(c);
  }

  @override
  Widget build(BuildContext context) {
    final s = game.state;
    final screen = s.screen!;
    Widget panel;
    String key;
    if (screen == 'screen:result') {
      final d = s.resultData ??= game.resultData();
      key = d.key;
      panel = _result(d);
    } else if (screen == 'screen:pause') {
      key = 'p';
      panel = _pause();
    } else if (screen == 'screen:hub') {
      key = 'hub:${s.hubPlace}';
      panel = _hub(game.mapData());
    } else {
      final d = game.mapData();
      key = d.stages.map((x) => '${x.cleared}${x.stars.join()}').join('|');
      panel = _map(d);
    }
    return Container(
      color: const Color.fromRGBO(10, 14, 30, 0.55),
      padding: EdgeInsets.fromLTRB(safe.left + 10, safe.top + 26, safe.right + 10, safe.bottom + 12),
      alignment: Alignment.center,
      child: PopIn(
        key: ValueKey('$screen:$key'),
        duration: const Duration(milliseconds: 300),
        fade: false,
        child: _panelFrame(panel),
      ),
    );
  }

  Widget _panelFrame(Widget child) {
    return LayoutBuilder(builder: (context, box) {
      final w = math.min(box.maxWidth * 0.9, 420.0);
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: box.maxHeight),
        child: SizedBox(
          width: w,
          child: Container(
            padding: EdgeInsets.fromLTRB(cq.m(14, 4, 24), 0, cq.m(14, 4, 24), cq.m(14, 4, 22)),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF26345c), Color(0xFF18213d)]),
              border: Border.all(color: const Color.fromRGBO(196, 181, 253, 0.7), width: 3),
              boxShadow: const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.35), offset: Offset(0, 10), blurRadius: 30)],
            ),
            child: child,
          ),
        ),
      );
    });
  }

  // ---- pieces ----
  Widget _withRibbon(String text, Widget body, {bool close = false, String closeCmd = 'resume'}) {
    final pad = cq.m(28, 8, 40);
    return Stack(clipBehavior: Clip.none, children: [
      Padding(padding: EdgeInsets.only(top: pad + (close ? 16 : 0)), child: body),
      Positioned(
        top: -20,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFa78bfa), Color(0xFF7c3aed)]),
              border: Border.all(color: const Color(0xFFede9fe), width: 3),
              boxShadow: const [BoxShadow(color: Color(0xFF4c1d95), offset: Offset(0, 4))],
            ),
            child: Text(text, textAlign: TextAlign.center, style: ui(cq.m(17, 5, 24), weight: FontWeight.w700, height: 1.15)),
          ),
        ),
      ),
      if (close)
        Positioned(
          top: 5,
          right: -cq.m(14, 4, 24) + 8 - 3,
          child: _press(
            closeCmd,
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFfecaca), width: 2),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFf87171), Color(0xFFdc2626)]),
              ),
              child: const SvgIcon(Svg.close),
            ),
          ),
        ),
    ]);
  }

  Widget _press(String cmd, Widget child) =>
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _cmd(cmd), child: child);

  Widget _name(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, textAlign: TextAlign.center, style: ui(cq.m(14, 3.8, 17), color: const Color(0xFFe9d5ff))),
      );

  Widget _btn(String cmd, {String? label, Svg? icon, bool primary = false, bool ghost = false, double? width}) {
    final deco = BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.5), width: 2),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: primary ? const [Color(0xFF4ade80), Color(0xFF16a34a)] : const [Color(0xFF3d4c78), Color(0xFF26345c)],
      ),
      boxShadow: [BoxShadow(color: primary ? const Color(0xFF14532d) : const Color(0xFF111830), offset: const Offset(0, 4))],
    );
    return _press(
      cmd,
      Container(
        width: ghost ? 52 : width,
        constraints: BoxConstraints(minHeight: 48, minWidth: primary ? 140 : 48),
        padding: ghost ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: deco,
        child: icon != null
            ? SvgIcon(icon)
            : Text(label ?? '', softWrap: false, style: ui(cq.m(16, 4.4, 20), weight: FontWeight.w700)),
      ),
    );
  }

  Widget _starRow(List<bool> stars) {
    final w = cq.m(52, 17, 84);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Transform.translate(
            offset: Offset(0, i == 1 ? -w * 0.1 : 0),
            child: PopIn(
              star: true,
              duration: const Duration(milliseconds: 400),
              delay: Duration(milliseconds: 150 + 200 * i),
              child: AtlasIcon(sprites, i < stars.length && stars[i] ? 'star' : 'star_empty', size: w),
            ),
          ),
        ],
      ]),
    );
  }

  // ---- result ----
  Widget _result(ResultData d) {
    final fs = cq.m(13, 3.6, 16);
    return _withRibbon(
      d.restored ? 'Pigmen Ungu Pulih!' : 'Stage Selesai!',
      Column(mainAxisSize: MainAxisSize.min, children: [
        _name('${d.stageLabel} · ${d.levelName}'),
        _starRow(d.stars),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < d.objectives.length; i++) ...[
              if (i > 0) const SizedBox(height: 4),
              Row(children: [
                AtlasIcon(sprites, d.stars[i] ? 'star' : 'star_empty', size: 22),
                const SizedBox(width: 8),
                Expanded(child: Text(d.objectives[i], style: ui(fs, color: d.stars[i] ? const Color(0xFFfde68a) : const Color(0xFFcbd5e1)))),
              ]),
            ],
          ]),
        ),
        if (d.par != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.emoji_events, color: d.crown ? gold : const Color(0xFF64748b), size: 22),
              const SizedBox(width: 6),
              Text(d.crown ? 'Mahkota! ${d.skillsUsed}/${d.par} skill' : 'Mahkota: pakai ≤${d.par} skill (kamu ${d.skillsUsed})',
                  style: ui(fs, color: d.crown ? const Color(0xFFfde68a) : const Color(0xFFcbd5e1))),
            ]),
          ),
        if (d.fragment)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              AtlasIcon(sprites, 'fragment_icon', size: 22),
              const SizedBox(width: 8),
              Text('Memory Fragment ditemukan', style: ui(fs, color: const Color(0xFFbae6fd))),
            ]),
          ),
        PopIn(
          delay: const Duration(milliseconds: 600),
          duration: const Duration(milliseconds: 300),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _btn('restart', icon: Svg.restart, ghost: true),
            const SizedBox(width: 12),
            _btn('map', icon: Svg.map, ghost: true),
            const SizedBox(width: 12),
            _btn(d.hasNext ? 'next' : 'map', label: d.hasNext ? 'Lanjut' : 'Peta', primary: true),
          ]),
        ),
      ]),
    );
  }

  // ---- pause ----
  Widget _toggle(String cmd, Svg icon, bool on) {
    return _press(
      cmd,
      Container(
        width: 64,
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? const Color(0xFFbbf7d0) : const Color(0xFFcbd5e1), width: 2),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: on ? const [Color(0xFF4ade80), Color(0xFF16a34a)] : const [Color(0xFF64748b), Color(0xFF475569)],
          ),
        ),
        child: Stack(alignment: Alignment.center, children: [
          SvgIcon(icon, size: 30),
          if (!on)
            Transform.rotate(
              angle: -40 * math.pi / 180,
              child: Container(
                width: 60 * 0.7,
                height: 5,
                decoration: BoxDecoration(color: const Color(0xFFef4444), borderRadius: BorderRadius.circular(3)),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _pause() {
    final s = game.state;
    return LayoutBuilder(builder: (context, box) {
      final bw = math.min(box.maxWidth, 240.0);
      return _withRibbon(
        'Jeda',
        close: true,
        Column(mainAxisSize: MainAxisSize.min, children: [
          _name('${s.stageLabel} · ${s.levelName}'),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 14),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _toggle('toggle-music', Svg.music, s.progress.music),
              const SizedBox(width: 14),
              _toggle('toggle-sfx', Svg.sound, s.progress.sfx),
            ]),
          ),
          _btn('resume', label: 'Lanjut', primary: true, width: bw),
          const SizedBox(height: 10),
          _btn('restart', label: 'Ulangi', width: bw),
          const SizedBox(height: 10),
          _btn('map', label: 'Peta', width: bw),
        ]),
      );
    });
  }

  // ---- map ----
  static const _pts = [
    [18.0, 82.0], [62.0, 70.0], [30.0, 52.0], [70.0, 34.0], [38.0, 16.0],
  ];

  Widget _map(MapData d) {
    final mf = cq.m(15, 4, 18);
    final node = cq.m(50, 14, 62);
    final areaId = game.state.mapArea ?? (d.areas.isNotEmpty ? d.areas.first.id : null);
    final area = d.areas.cast<MapArea?>().firstWhere((a) => a!.id == areaId, orElse: () => d.areas.isNotEmpty ? d.areas.first : null);
    final shown = <MapStage>[for (final st in d.stages) if (area == null || st.area == area.id) st];
    return _withRibbon(
      game.groupName.isNotEmpty ? game.groupName : 'The Clockwork Garden',
      close: true,
      Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          AtlasIcon(sprites, 'star', size: 24),
          const SizedBox(width: 4),
          Text('${d.totalStars}/${d.maxStars}', style: ui(mf, weight: FontWeight.w700)),
          const SizedBox(width: 10),
          AtlasIcon(sprites, 'fragment_icon', size: 24),
          const SizedBox(width: 4),
          Text('${d.frags}/${d.stages.length}', style: ui(mf, weight: FontWeight.w700)),
          const SizedBox(width: 10),
          const Icon(Icons.emoji_events, color: gold, size: 22),
          const SizedBox(width: 4),
          Text('${d.crowns}', style: ui(mf, weight: FontWeight.w700)),
          const SizedBox(width: 10),
          _press(
            'hub',
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: const Color(0xFF7c3aed),
                border: Border.all(color: const Color(0xFFc4b5fd), width: 2),
              ),
              child: Text('Kota Easel', style: ui(cq.m(12, 3.3, 14), weight: FontWeight.w700)),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        if (d.areas.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              for (final a in d.areas) ...[
                if (a != d.areas.first) const SizedBox(width: 6),
                Expanded(child: _areaChip(a, a.id == area?.id)),
              ],
            ]),
          ),
        SizedBox(
          height: cq.hq(220, 52, 360),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth, h = box.maxHeight;
              return Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: area?.image != null
                      ? Image.asset(area!.image!, fit: BoxFit.cover, cacheWidth: 512)
                      : CoverImage(sprites?.images['SKY_BACKDROP']),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color.fromRGBO(24, 33, 61, 0.35), Color.fromRGBO(24, 33, 61, 0.5)],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(child: CustomPaint(painter: _TrailPainter(d.restored))),
                for (var i = 0; i < shown.length && i < _pts.length; i++)
                  Positioned(
                    left: w * _pts[i][0] / 100 - node / 2,
                    top: h * _pts[i][1] / 100 - node / 2,
                    child: _node(shown[i], shown[i].index, node),
                  ),
                if (shown.length > _pts.length)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: _node(shown[_pts.length], shown[_pts.length].index, node * 0.9),
                  ),
              ]);
            }),
          ),
        ),
        if (d.worlds.length > 1) ...[
          const SizedBox(height: 10),
          _worldStrip(d),
          const SizedBox(height: 8),
          _press(
            'cheat:unlock',
            Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: game.state.progress.unlockAll ? const Color(0xFFb45309) : const Color(0xFF2a3658),
                border: Border.all(color: const Color(0xFFfde68a), width: 2),
              ),
              child: Text(
                game.state.progress.unlockAll ? 'CHEAT AKTIF · Ketuk untuk kunci lagi' : 'CHEAT · Buka Semua Stage',
                style: ui(cq.m(13, 3.5, 15), weight: FontWeight.w700, color: const Color(0xFFfde68a)),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _areaChip(MapArea a, bool on) {
    return _press(
      'maparea:${a.id}',
      Container(
        height: 30,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: on ? const Color(0xFF7c3aed) : const Color(0xFF2a3658),
          border: Border.all(color: on ? const Color(0xFFc4b5fd) : const Color(0xFF475569), width: 2),
        ),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(a.name, style: ui(cq.m(12, 3.3, 14), weight: FontWeight.w700))),
      ),
    );
  }

  // The seven worlds of the GDD; those not built yet show as sealed paintings.
  Widget _worldStrip(MapData d) {
    const pig = {
      'ungu': Color(0xFF8b5cf6), 'biru': Color(0xFF38bdf8), 'merah': Color(0xFFef4444), 'kuning': Color(0xFFfacc15),
      'hijau': Color(0xFF4ade80), 'putih': Color(0xFFe2e8f0), 'kosong': Color(0xFFf8fafc),
    };
    // Cheat: tapping the strip opens (or closes again) every stage.
    return _press('cheat:unlock', SizedBox(
      height: 46,
      child: Row(children: [
        for (var i = 0; i < d.worlds.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pig[d.worlds[i].pigment] ?? Colors.white, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                if (d.worlds[i].areas.isNotEmpty && d.worlds[i].areas.first.image != null)
                  // Tint in the image draw itself (no saveLayer) instead of Opacity + ColorFiltered.
                  Image.asset(
                    d.worlds[i].areas.first.image!,
                    fit: BoxFit.cover,
                    cacheWidth: 128,
                    color: d.worlds[i].playable ? null : const Color(0xFF3a4156),
                    colorBlendMode: d.worlds[i].playable ? null : BlendMode.luminosity,
                  ),
                Center(
                  child: d.worlds[i].playable
                      ? Text(i == d.worlds.length - 1 ? 'F' : '${i + 1}', style: ui(16, weight: FontWeight.w700))
                      : const SvgIcon(Svg.lock, size: 16),
                ),
              ]),
            ),
          ),
        ],
      ]),
    ));
  }

  // ---- hub: Kota Easel ----
  static const _hubImg = 'assets/inkbound/areas/';
  static const _places = [
    ('bengkel', 'Bengkel Tuan Gir', 'bengkel_tuan_gir', 'tuan_gir', 'Latihan skill & ulang tutorial'),
    ('lapak', 'Lapak Bibi Pantul', 'lapak_bibi_pantul', 'bibi_pantul', 'Tukar Koin Pigmen dengan kosmetik'),
    ('galeri', 'Galeri', 'galeri', 'nona_kaca', 'Memory Fragment yang kau temukan'),
    ('papan', 'Papan Tanda Tangan', 'papan_tanda_tangan', 'sketsa_pelukis', 'Goresan terbaikmu di tiap world'),
  ];

  Widget _hub(MapData d) {
    final place = _places.cast<(String, String, String, String, String)?>()
        .firstWhere((p) => p!.$1 == game.state.hubPlace, orElse: () => null);
    if (place != null) return _hubPlace(place, d);
    final fs = cq.m(12, 3.3, 14);
    return _withRibbon(
      'Kota Easel',
      close: true,
      closeCmd: 'map',
      Column(mainAxisSize: MainAxisSize.min, children: [
        _name('Kota kecil di atas awan yang menghubungkan semua world'),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: cq.hq(120, 30, 200),
            width: double.infinity,
            child: Image.asset('${_hubImg}kota_easel.webp', fit: BoxFit.cover, cacheWidth: 512),
          ),
        ),
        const SizedBox(height: 10),
        for (var r = 0; r < 2; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(children: [
            for (var c = 0; c < 2; c++) ...[
              if (c > 0) const SizedBox(width: 8),
              Expanded(child: _placeCard(_places[r * 2 + c], fs)),
            ],
          ]),
        ],
        const SizedBox(height: 10),
        _btn('map', label: 'Kembali ke Peta'),
      ]),
    );
  }

  Widget _placeCard((String, String, String, String, String) p, double fs) {
    return _press(
      'hubplace:${p.$1}',
      Container(
        height: cq.hq(92, 22, 140),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFc4b5fd), width: 2),
        ),
        child: Stack(fit: StackFit.expand, children: [
          Image.asset('$_hubImg${p.$3}.webp', fit: BoxFit.cover, cacheWidth: 256),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.fromRGBO(24, 33, 61, 0), Color.fromRGBO(24, 33, 61, 0.85)],
              ),
            ),
          ),
          Positioned(
            left: 6,
            right: 6,
            bottom: 5,
            child: Row(children: [
              SizedBox(width: 26, height: 26, child: AtlasIcon(sprites, p.$4, sheet: inkKey('npc_easel'), size: 26)),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(p.$2, style: ui(fs, weight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _hubPlace((String, String, String, String, String) p, MapData d) {
    final fs = cq.m(13, 3.6, 16);
    Widget body;
    switch (p.$1) {
      case 'bengkel':
        body = Column(mainAxisSize: MainAxisSize.min, children: [
          Text('"Tanganmu kaku? Ayo latihan lagi dari awal, Nak!"', textAlign: TextAlign.center, style: ui(fs, color: const Color(0xFFfde68a))),
          const SizedBox(height: 10),
          for (final t in const [
            ('Ink Thread', 'Tembak tinta ke ukiran; tinta mengalir ke katup.'),
            ('Ink Pulse', 'Isi semua ukiran yang terhubung di sekitarmu.'),
            ('Ink Lock', 'Bekukan tinta agar tidak dimakan tungau atau terhapus.'),
            ('Clean Sweep', 'MOMO menyapu sumbatan & noda jadi Memory Dust.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 96, child: Text(t.$1, style: ui(fs, weight: FontWeight.w700, color: const Color(0xFFc4b5fd)))),
                Expanded(child: Text(t.$2, style: ui(fs, color: const Color(0xFFcbd5e1)))),
              ]),
            ),
          const SizedBox(height: 10),
          _btn('play:0', label: 'Ulang Tutorial 1-1', primary: true),
        ]);
      case 'lapak':
        body = Column(mainAxisSize: MainAxisSize.min, children: [
          Text('"Balon, baret, tinta berkilau! Lapakku buka begitu Koin Pigmen mulai beredar."',
              textAlign: TextAlign.center, style: ui(fs, color: const Color(0xFFfde68a))),
          const SizedBox(height: 10),
          Text('Kosmetik segera hadir.', style: ui(fs, color: const Color(0xFFcbd5e1))),
        ]);
      case 'galeri':
        final total = d.stages.length;
        body = Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Memory Fragment: ${d.frags}/$total', style: ui(fs, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
            for (final st in d.stages)
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: st.frag ? const Color(0xFF334a7a) : const Color(0xFF1e2742),
                  border: Border.all(color: st.frag ? const Color(0xFFbae6fd) : const Color(0xFF475569)),
                ),
                child: Column(children: [
                  Opacity(opacity: st.frag ? 1 : 0.25, child: AtlasIcon(sprites, 'fragment_icon', size: 22)),
                  Text(st.label, style: ui(11, color: const Color(0xFFcbd5e1))),
                ]),
              ),
          ]),
        ]);
      default:
        body = Column(mainAxisSize: MainAxisSize.min, children: [
          for (final w in d.worlds)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Expanded(child: Text(w.name, style: ui(fs, color: w.playable ? Colors.white : const Color(0xFF64748b)))),
                if (w.playable) ...[
                  AtlasIcon(sprites, 'star', size: 18),
                  Text(' ${d.totalStars}/${d.maxStars}  ', style: ui(fs, weight: FontWeight.w700)),
                  const Icon(Icons.emoji_events, color: gold, size: 18),
                  Text(' ${d.crowns}', style: ui(fs, weight: FontWeight.w700)),
                ] else
                  const SvgIcon(Svg.lock, size: 16),
              ]),
            ),
        ]);
    }
    return _withRibbon(
      p.$2,
      close: true,
      closeCmd: 'hubplace:',
      Column(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(height: cq.hq(110, 26, 180), width: double.infinity, child: Image.asset('$_hubImg${p.$3}.webp', fit: BoxFit.cover, cacheWidth: 512)),
        ),
        const SizedBox(height: 10),
        Flexible(child: SingleChildScrollView(child: body)),
        const SizedBox(height: 10),
        _btn('hubplace:', label: 'Kembali'),
      ]),
    );
  }

  Widget _node(MapStage s, int i, double size) {
    final colors = s.locked
        ? const [Color(0xFF64748b), Color(0xFF334155)]
        : s.cleared
            ? const [Color(0xFFc4b5fd), Color(0xFF7c3aed)]
            : const [Color(0xFFcbb498), Color(0xFF8a7258)];
    final border = s.current ? gold : (s.cleared ? const Color(0xFFede9fe) : const Color(0xFFe2e8f0));
    Widget circle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(center: const Alignment(0, -0.4), radius: 0.8, colors: colors),
        border: Border.all(color: border, width: 3),
        boxShadow: [
          if (s.current) const BoxShadow(color: Color.fromRGBO(250, 204, 21, 0.4), spreadRadius: 4),
          const BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.35), offset: Offset(0, 4)),
        ],
      ),
      child: s.locked
          ? const SvgIcon(Svg.lock)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(s.boss ? 'BOSS' : s.label, style: ui(cq.m(15, 4.2, 19), weight: FontWeight.w700, height: 1)),
            ),
    );
    if (s.locked) circle = Opacity(opacity: 0.8, child: circle);
    final body = SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        circle,
        Positioned(
          top: size + 2,
          left: -8,
          right: -8,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < 3; k++) ...[
              if (k > 0) const SizedBox(width: 1),
              AtlasIcon(sprites, s.stars[k] ? 'star' : 'star_empty', size: 16),
            ],
          ]),
        ),
        if (s.frag) Positioned(top: -8, right: -10, child: AtlasIcon(sprites, 'fragment_icon', size: 22)),
        if (s.crown) const Positioned(top: -10, left: -8, child: Icon(Icons.emoji_events, color: gold, size: 22)),
      ]),
    );
    return s.locked ? body : _press('play:$i', body);
  }
}

class _TrailPainter extends CustomPainter {
  final bool restored;
  _TrailPainter(this.restored);

  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) => v * size.width / 100;
    double y(double v) => v * size.height / 100;
    final path = Path()
      ..moveTo(x(18), y(82))
      ..cubicTo(x(40), y(82), x(50), y(74), x(62), y(70))
      ..cubicTo(x(74), y(66), x(30), y(58), x(30), y(52))
      ..cubicTo(x(30), y(46), x(66), y(40), x(70), y(34))
      ..cubicTo(x(74), y(28), x(44), y(20), x(38), y(16));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = restored ? const Color(0xFFa78bfa) : const Color.fromRGBO(250, 204, 21, 0.7);
    final dashed = Path();
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      var on = true;
      while (d < m.length) {
        final len = on ? 3.0 : 2.5;
        if (on) dashed.addPath(m.extractPath(d, math.min(m.length, d + len)), Offset.zero);
        d += len;
        on = !on;
      }
    }
    canvas.drawPath(dashed, paint);
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.restored != restored;
}
