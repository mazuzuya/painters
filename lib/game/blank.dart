// The Blank's shadow (stage 1-5): every few seconds it marks a row or column,
// then erases it. Wet ink there is lost and the tiles turn to blank paper for
// a moment. Locked ink survives. Once all three seals are locked it weakens;
// MOMO's Recycle Dust into the core seals it away.
import 'board.dart';
import 'chars.dart';

class Band {
  final String axis; // "row" | "col"
  final int i;
  const Band(this.axis, this.i);
}

class Blank {
  String phase = 'hover';
  double t = 0;
  double next = 6;
  Band? band;
  int count = 0;
  String anim = 'hover';
  double animT = 0;
  String? lastAnim;
  bool gone = false;
  // 'shadow' is the 1-5 mini-boss; 'gir' is the Penjaga Gir Kosong with three phases.
  String kind = 'shadow';
  int phaseNo = 1;
}

Blank makeBlank([String kind = 'shadow']) => Blank()..kind = kind;

/// The row or column the player has walked most: the boss learns your habits.
Band _habitBand(Board b, String axis) {
  final size = axis == 'row' ? b.rows : b.cols;
  var best = 0;
  var bestN = -1;
  for (var i = 0; i < size; i++) {
    var n = 0;
    for (final c in b.cells) {
      if ((axis == 'row' ? c.y : c.x) == i) n += c.visits;
    }
    if (n > bestN) {
      bestN = n;
      best = i;
    }
  }
  return Band(axis, best);
}

List<String> tickBlank({
  required Blank bl,
  required Board b,
  required Char lead,
  required double dt,
  required double interval,
  required double Function() rand,
}) {
  final events = <String>[];
  bl.t += dt;
  if (bl.phase == 'hover') {
    bl.anim = 'hover';
    if (b.sealPhase > 0 && b.flag('phase${b.sealPhase}')) {
      if (b.sealPhase >= 3) {
        b.flags['seals'] = true;
        bl.phase = 'weak';
        events.add('weak');
      } else {
        bl.phase = 'shift';
        bl.t = 0;
        events.add('shift');
      }
    } else if (b.flag('seals')) {
      bl.phase = 'weak';
      events.add('weak');
    } else {
      bl.next -= dt;
      if (bl.next <= 0) {
        // Aim at the row or column the active character stands on half the time.
        final axis = bl.count % 2 == 0 ? 'row' : 'col';
        final size = axis == 'row' ? b.rows : b.cols;
        // The first sweep is a warning shot that never targets the player.
        final chase = bl.count > 0 && rand() < 0.5;
        var i = chase ? (axis == 'row' ? lead.y : lead.x) : (rand() * size).floor();
        if (bl.count == 0 && i == (axis == 'row' ? lead.y : lead.x)) i = (i + 2) % size;
        // Phase 3 of the gear warden goes for the path you use most.
        if (bl.kind == 'gir' && bl.phaseNo >= 3 && bl.count > 0) i = _habitBand(b, axis).i;
        bl.band = Band(axis, i);
        bl.phase = 'telegraph';
        bl.t = 0;
        events.add('telegraph');
      }
    }
  } else if (bl.phase == 'telegraph') {
    bl.anim = 'telegraph';
    if (bl.t >= 1.7) {
      bl.phase = 'erase';
      bl.t = 0;
      bl.count++;
      final erased = <EchoEntry>[];
      final band = bl.band!;
      final n = band.axis == 'row' ? b.cols : b.rows;
      for (var k = 0; k < n; k++) {
        final c = band.axis == 'row' ? cellAt(b, k, band.i) : cellAt(b, band.i, k);
        if (c == null) continue;
        if (c.obj?.type == 'seal' && c.obj!.on) continue;
        if (c.ink == 1 || c.ghostT > 0) {
          erased.add(EchoEntry(x: c.x, y: c.y, ink: 1, bridge: c.bridge, z: c.z));
          c.ink = 0;
          c.ghostT = 0;
          if (c.bridge) c.bridge = false;
        }
        if (c.floor != null && !(c.obj != null && const ['portal', 'core', 'well', 'seal'].contains(c.obj!.type))) c.blankT = 2.2;
      }
      if (erased.isNotEmpty) b.echo = erased;
      events.add('erase');
      // From phase 2 the warden also turns every rotor with each sweep.
      if (bl.kind == 'gir' && bl.phaseNo >= 2) {
        for (final c in b.cells) {
          if (c.obj?.type == 'rotor') flipRotor(b, c.obj!);
        }
        events.add('flip');
      }
    }
  } else if (bl.phase == 'erase') {
    bl.anim = 'erase';
    if (bl.t >= 0.75) {
      bl.phase = 'hover';
      bl.t = 0;
      bl.band = null;
      bl.next = bl.kind == 'gir' ? interval * (1 - 0.15 * (bl.phaseNo - 1)) : interval;
    }
  } else if (bl.phase == 'shift') {
    // A short breather between phases: the next set of seals rises.
    bl.anim = 'hover';
    if (bl.t >= 2.4) {
      b.sealPhase++;
      bl.phaseNo = b.sealPhase;
      bl.phase = 'hover';
      bl.t = 0;
      bl.count = 0;
      bl.next = 3;
      events.add('phase');
    }
  } else if (bl.phase == 'weak') {
    bl.anim = 'hover';
  } else if (bl.phase == 'sealed') {
    bl.anim = 'sealed';
    if (bl.t > 1.0) bl.gone = true;
  }
  return events;
}
