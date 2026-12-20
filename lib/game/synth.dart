// Offline port of the game's WebAudio sound design: celesta-and-glass effects
// and the music-box loop, rendered to PCM once. Same oscillators, envelopes
// (exponential ramps), biquad filters and the master limiter.
import 'dart:math' as math;
import 'dart:typed_data';

double _midi(num n) => 440 * math.pow(2, (n - 69) / 12).toDouble();

/// One piece of an AudioParam automation: setValueAtTime(v0, t0) then
/// exponentialRampToValueAtTime(v1, t1) ... evaluated per sample.
class _ExpEnv {
  final List<double> times;
  final List<double> values;
  _ExpEnv(this.times, this.values);

  double at(double t) {
    if (t <= times.first) return values.first;
    for (var i = 1; i < times.length; i++) {
      if (t <= times[i]) {
        final t0 = times[i - 1], t1 = times[i];
        final v0 = values[i - 1], v1 = values[i];
        if (t1 <= t0) return v1;
        return v0 * math.pow(v1 / v0, (t - t0) / (t1 - t0));
      }
    }
    return values.last;
  }
}

class _Biquad {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;

  // WebAudio BiquadFilterNode formulas (Audio EQ Cookbook). For lowpass /
  // highpass Q is a resonance in dB; for bandpass it is the plain Q.
  void set(String type, double f, double q, double sr) {
    final w0 = 2 * math.pi * (f.clamp(10, sr / 2 - 1)) / sr;
    final cosw = math.cos(w0);
    final sinw = math.sin(w0);
    double alpha;
    double nb0, nb1, nb2, na0, na1, na2;
    if (type == 'bandpass') {
      alpha = sinw / (2 * q);
      nb0 = alpha;
      nb1 = 0;
      nb2 = -alpha;
    } else {
      final qLin = math.pow(10, q / 20).toDouble();
      alpha = sinw / (2 * qLin);
      if (type == 'lowpass') {
        nb0 = (1 - cosw) / 2;
        nb1 = 1 - cosw;
        nb2 = (1 - cosw) / 2;
      } else {
        nb0 = (1 + cosw) / 2;
        nb1 = -(1 + cosw);
        nb2 = (1 + cosw) / 2;
      }
    }
    na0 = 1 + alpha;
    na1 = -2 * cosw;
    na2 = 1 - alpha;
    b0 = nb0 / na0;
    b1 = nb1 / na0;
    b2 = nb2 / na0;
    a1 = na1 / na0;
    a2 = na2 / na0;
  }

  double run(double x) {
    final y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = y;
    return y;
  }
}

/// A mono render target for one effect.
class _Voice {
  final int sr;
  final Float64List out;
  final math.Random rng;
  _Voice(this.sr, double seconds, this.rng) : out = Float64List((seconds * sr).ceil() + 1);

  double _osc(String type, double ph) {
    final s = math.sin(ph);
    switch (type) {
      case 'square':
        return s >= 0 ? 1 : -1;
      case 'triangle':
        return 2 / math.pi * math.asin(s);
      default:
        return s;
    }
  }

  void bell(double freq, double t0, {double vol = 0.25, double dur = 0.9, double bright = 1}) {
    final partials = [
      [1.0, 1.0],
      [2.0, 0.35 * bright],
      [3.0, 0.12 * bright],
      [4.2, 0.06 * bright],
    ];
    for (final p in partials) {
      final m = p[0], a = p[1];
      final env = _ExpEnv([t0, t0 + 0.006, t0 + dur / math.pow(m, 0.5)], [0.0001, vol * a, 0.0001]);
      final f = freq * m;
      final stop = t0 + dur + 0.05;
      final i0 = (t0 * sr).floor();
      final i1 = math.min(out.length, (stop * sr).ceil());
      for (var i = i0; i < i1; i++) {
        final t = i / sr;
        out[i] += math.sin(2 * math.pi * f * (t - t0)) * env.at(t);
      }
    }
  }

  void tone(double t0, {required double f0, double? f1, double dur = 0.2, double vol = 0.2, String type = 'sine'}) {
    final fEnd = math.max(20.0, f1 ?? f0);
    final freq = _ExpEnv([t0, t0 + dur], [f0, fEnd]);
    final env = _ExpEnv([t0, t0 + 0.01, t0 + dur], [0.0001, vol, 0.0001]);
    final i0 = (t0 * sr).floor();
    final i1 = math.min(out.length, ((t0 + dur + 0.05) * sr).ceil());
    var ph = 0.0;
    for (var i = i0; i < i1; i++) {
      final t = i / sr;
      out[i] += _osc(type, ph) * env.at(t);
      ph += 2 * math.pi * freq.at(t) / sr;
    }
  }

  void noise(double t0, {double dur = 0.3, double vol = 0.3, String type = 'bandpass', double f0 = 800, double f1 = 3000, double q = 1.2}) {
    final freq = _ExpEnv([t0, t0 + dur], [f0, math.max(40.0, f1)]);
    final env = _ExpEnv([t0, t0 + math.min(0.04, dur * 0.3), t0 + dur], [0.0001, vol, 0.0001]);
    final bq = _Biquad();
    final i0 = (t0 * sr).floor();
    final i1 = math.min(out.length, ((t0 + dur + 0.05) * sr).ceil());
    for (var i = i0; i < i1; i++) {
      final t = i / sr;
      if ((i - i0) % 16 == 0) bq.set(type, freq.at(t), q, sr.toDouble());
      out[i] += bq.run(rng.nextDouble() * 2 - 1) * env.at(t);
    }
  }
}

typedef _Sfx = void Function(_Voice v, double t);

final Map<String, (double, _Sfx)> _sfx = {
  'thread': (0.9, (v, t) {
    v.noise(t, dur: 0.32, vol: 0.35, f0: 600, f1: 2600, q: 2);
    v.tone(t + 0.05, f0: 300, f1: 140, dur: 0.18, vol: 0.18);
    v.bell(_midi(84), t + 0.12, vol: 0.12, dur: 0.6);
  }),
  'pulse': (1.0, (v, t) {
    v.tone(t, f0: 160, f1: 50, dur: 0.4, vol: 0.45);
    v.noise(t + 0.02, dur: 0.5, vol: 0.25, type: 'lowpass', f0: 1800, f1: 200, q: 0.7);
    v.bell(_midi(72), t + 0.1, vol: 0.1, dur: 0.8);
  }),
  'lock': (1.4, (v, t) {
    for (var i = 0; i < 6; i++) {
      v.noise(t + i * 0.025, dur: 0.03, vol: 0.18, type: 'highpass', f0: 5000, f1: 6000);
    }
    v.bell(_midi(93), t + 0.16, vol: 0.2, dur: 1.1, bright: 1.4);
    v.bell(_midi(100), t + 0.2, vol: 0.1, dur: 0.9);
  }),
  'sweep': (0.8, (v, t) {
    v.noise(t, dur: 0.28, vol: 0.3, type: 'highpass', f0: 1500, f1: 6000, q: 0.8);
    final ns = [88, 91, 95, 98];
    for (var i = 0; i < ns.length; i++) {
      v.bell(_midi(ns[i]), t + 0.06 + i * 0.045, vol: 0.06, dur: 0.4);
    }
  }),
  'echo': (1.8, (v, t) {
    final ds = [0, 0.22, 0.44];
    for (var i = 0; i < ds.length; i++) {
      v.bell(_midi(81), t + ds[i], vol: 0.18 / (i + 1), dur: 1.2);
    }
    v.noise(t, dur: 0.2, vol: 0.08, f0: 2500, f1: 1200);
  }),
  'recycle': (0.9, (v, t) {
    final ns = [84, 88, 91, 96];
    for (var i = 0; i < ns.length; i++) {
      v.bell(_midi(ns[i]), t + i * 0.06, vol: 0.08, dur: 0.5);
    }
    v.tone(t + 0.3, f0: 110, f1: 90, dur: 0.15, vol: 0.3, type: 'triangle');
    v.tone(t + 0.42, f0: 130, f1: 100, dur: 0.15, vol: 0.25, type: 'triangle');
  }),
  'rewind': (1.2, (v, t) {
    v.tone(t, f0: 400, f1: 1600, dur: 0.5, vol: 0.12);
    v.tone(t, f0: 600, f1: 2400, dur: 0.5, vol: 0.06);
    v.bell(_midi(86), t + 0.5, vol: 0.15, dur: 0.6);
  }),
  'machine': (1.4, (v, t) {
    for (var i = 0; i < 5; i++) {
      v.tone(t + i * 0.07, f0: 180, f1: 120, dur: 0.05, vol: 0.18, type: 'square');
    }
    final ns = [77, 81, 84, 89];
    for (var i = 0; i < ns.length; i++) {
      v.bell(_midi(ns[i]), t + 0.35 + i * 0.08, vol: 0.14, dur: 0.9);
    }
  }),
  'clear': (2.6, (v, t) {
    final ns = [72, 76, 79, 84, 88, 91];
    for (var i = 0; i < ns.length; i++) {
      v.bell(_midi(ns[i]), t + i * 0.09, vol: 0.17, dur: 1.4);
    }
    v.bell(_midi(96), t + 0.62, vol: 0.15, dur: 1.8, bright: 1.3);
  }),
  'fall': (1.0, (v, t) {
    v.tone(t, f0: 1100, f1: 220, dur: 0.6, vol: 0.16);
    v.noise(t + 0.6, dur: 0.25, vol: 0.15, type: 'lowpass', f0: 900, f1: 200);
  }),
  'star': (1.0, (v, t) {
    v.bell(_midi(88), t, vol: 0.18, dur: 0.6);
    v.bell(_midi(95), t + 0.08, vol: 0.18, dur: 0.8);
  }),
  'jump': (0.3, (v, t) => v.tone(t, f0: 260, f1: 620, dur: 0.16, vol: 0.18)),
  'land': (0.2, (v, t) => v.tone(t, f0: 150, f1: 80, dur: 0.1, vol: 0.18)),
  'step': (0.15, (v, t) => v.noise(t, dur: 0.05, vol: 0.05, type: 'lowpass', f0: 900, f1: 500)),
  'erase': (0.8, (v, t) {
    v.noise(t, dur: 0.7, vol: 0.4, type: 'bandpass', f0: 400, f1: 3000, q: 0.6);
    v.noise(t + 0.15, dur: 0.5, vol: 0.25, type: 'highpass', f0: 2000, f1: 5000);
  }),
  'warn': (0.7, (v, t) {
    v.tone(t, f0: 330, f1: 320, dur: 0.25, vol: 0.12, type: 'triangle');
    v.tone(t + 0.3, f0: 330, f1: 320, dur: 0.25, vol: 0.12, type: 'triangle');
  }),
  'swap': (0.55, (v, t) {
    v.noise(t, dur: 0.08, vol: 0.18, type: 'highpass', f0: 2500, f1: 4000);
    v.bell(_midi(79), t + 0.04, vol: 0.1, dur: 0.4);
  }),
  'deny': (0.35, (v, t) {
    v.tone(t, f0: 220, f1: 180, dur: 0.12, vol: 0.15, type: 'triangle');
    v.tone(t + 0.1, f0: 180, f1: 150, dur: 0.14, vol: 0.13, type: 'triangle');
  }),
  'tap': (0.35, (v, t) => v.bell(_midi(91), t, vol: 0.05, dur: 0.25)),
  'pigment': (3.0, (v, t) {
    final ns = [65, 69, 72, 77, 81, 84, 89];
    for (var i = 0; i < ns.length; i++) {
      v.bell(_midi(ns[i]), t + i * 0.12, vol: 0.15, dur: 2);
    }
  }),
};

List<String> get sfxNames => _sfx.keys.toList();

/// The master DynamicsCompressor (threshold −8 dB, ratio 12, knee 30 dB,
/// attack 3 ms, release 250 ms) with WebAudio's automatic makeup gain.
void _limit(List<Float64List> chans, int sr) {
  const threshold = -8.0, knee = 30.0, ratio = 12.0;
  double curve(double x) {
    if (x <= threshold - knee / 2) return x;
    if (x >= threshold + knee / 2) return threshold + (x - threshold) / ratio;
    final d = x - threshold + knee / 2;
    return x + (1 / ratio - 1) * d * d / (2 * knee);
  }

  final fullRange = math.pow(10, curve(0) / 20).toDouble();
  final makeup = math.pow(1 / fullRange, 0.6).toDouble();
  final atk = math.exp(-1 / (0.003 * sr));
  final rel = math.exp(-1 / (0.25 * sr));
  var env = 0.0;
  final n = chans.first.length;
  for (var i = 0; i < n; i++) {
    var peak = 0.0;
    for (final c in chans) {
      final a = c[i].abs();
      if (a > peak) peak = a;
    }
    env = peak > env ? atk * env + (1 - atk) * peak : rel * env + (1 - rel) * peak;
    final db = env > 1e-6 ? 20 * math.log(env) / math.ln10 : -120.0;
    final gain = math.pow(10, (curve(db) - db) / 20) * makeup;
    for (final c in chans) {
      c[i] = (c[i] * gain).clamp(-1.0, 1.0);
    }
  }
}

Uint8List _wav(List<Float64List> chans, int sr) {
  final n = chans.first.length;
  final ch = chans.length;
  final dataLen = n * ch * 2;
  final b = ByteData(44 + dataLen);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, ch, Endian.little);
  b.setUint32(24, sr, Endian.little);
  b.setUint32(28, sr * ch * 2, Endian.little);
  b.setUint16(32, ch * 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, dataLen, Endian.little);
  var o = 44;
  for (var i = 0; i < n; i++) {
    for (final c in chans) {
      b.setInt16(o, (c[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
      o += 2;
    }
  }
  return b.buffer.asUint8List();
}

/// Render one effect at the effects-bus level, through the limiter, as WAV.
Uint8List renderSfx(String name, double sfxVolume, [int sr = 44100]) {
  final def = _sfx[name]!;
  final v = _Voice(sr, def.$1, math.Random(name.hashCode));
  def.$2(v, 0.005);
  for (var i = 0; i < v.out.length; i++) {
    v.out[i] *= sfxVolume;
  }
  _limit([v.out], sr);
  return _wav([v.out], sr);
}

/// Music: F major, 92 bpm, 24 bars rendered once (stereo, 22.05 kHz).
Uint8List renderMusic(double musicVolume) {
  const sr = 22050;
  const bpm = 92;
  const beat = 60 / bpm;
  const bars = 24;
  final len = (bars * 4 * beat * sr).round();
  final L = Float64List(len);
  final R = Float64List(len);
  const chords = [
    [53, 57, 60, 64], [50, 57, 62, 65], [46, 53, 58, 62], [48, 55, 60, 64],
    [53, 57, 60, 65], [45, 52, 57, 60], [46, 50, 58, 62], [48, 52, 55, 60],
  ];
  final notes = <({num n, double t, double d, double v, String voice, double pan})>[];
  for (var bar = 0; bar < bars; bar++) {
    final ch = chords[bar % 8];
    final t0 = bar * 4 * beat;
    notes.add((n: ch[0] - 12, t: t0, d: 4 * beat, v: 0.16, voice: 'bass', pan: 0));
    for (var i = 0; i < 3; i++) {
      notes.add((n: ch[i + 1], t: t0 + i * 0.18, d: 4 * beat, v: 0.035, voice: 'pad', pan: (i - 1) * 0.5));
    }
    // A sparse celesta line: rests are part of it.
    final phrase = bar % 8;
    if (bar >= 2 && phrase != 3 && phrase != 7) {
      final top = ch[3] + 12;
      final pattern = <List<num>>[
        [0, top, 1], [1.5, ch[2] + 12, 0.5], [2, ch[1] + 24, 1], [3, top + (bar > 15 ? 2 : 0), 1],
        [0, ch[2] + 12, 1.5], [2, top, 0.5], [2.5, ch[1] + 24, 1.5],
        [0.5, top + 3, 1], [2, ch[2] + 12, 2],
      ];
      final pick = bar % 3 == 0 ? pattern.sublist(0, 4) : (bar % 3 == 1 ? pattern.sublist(4, 7) : pattern.sublist(7));
      for (final p in pick) {
        notes.add((n: p[1], t: t0 + p[0] * beat, d: p[2] * beat, v: 0.09 * (0.8 + 0.2 * ((bar * 7) % 3)), voice: 'lead', pan: 0.15));
      }
    }
  }
  for (final nt in notes) {
    final f = _midi(nt.n);
    final start = (nt.t * sr).floor();
    final rel = nt.voice == 'pad' ? 0.9 : (nt.voice == 'bass' ? 0.6 : 0.5);
    final att = nt.voice == 'pad' ? 0.25 : (nt.voice == 'bass' ? 0.06 : 0.008);
    final total = ((nt.d + rel) * sr).floor();
    final gl = math.cos(((nt.pan + 1) * math.pi) / 4);
    final gr = math.sin(((nt.pan + 1) * math.pi) / 4);
    final lead = nt.voice == 'lead';
    final sustainEnd = lead ? math.exp(-(nt.d - att) * 2.4) : 1.0;
    for (var i = 0; i < total; i++) {
      final t = i / sr;
      double env;
      if (t < att) {
        env = math.pow(math.sin((t / att) * (math.pi / 2)), 2).toDouble();
      } else if (t < nt.d) {
        env = lead ? math.exp(-(t - att) * 2.4) : 1;
      } else {
        final k = 1 - (t - nt.d) / rel;
        env = sustainEnd * math.pow(math.max(0.0, math.sin(k * (math.pi / 2))), 2);
      }
      final ph = 2 * math.pi * f * t;
      var s = math.sin(ph);
      if (lead) {
        s += 0.25 * math.sin(ph * 2) * math.exp(-t * 6) + 0.08 * math.sin(ph * 3);
      } else {
        s += 0.03 * math.sin(ph * 2);
      }
      final v = s * env * nt.v;
      final idx = (start + i) % len;
      L[idx] += v * gl;
      R[idx] += v * gr;
    }
  }
  for (var i = 0; i < len; i++) {
    L[i] *= musicVolume;
    R[i] *= musicVolume;
  }
  _limit([L, R], sr);
  return _wav([L, R], sr);
}
