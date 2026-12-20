// Sound playback. Every effect and the music loop are synthesized in Dart
// (synth.dart, a port of the original WebAudio design) and played from WAV.
// Nothing waits on audio; it joins once rendered.
import 'dart:async';
import 'dart:io' show File, Directory;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'synth.dart';
import 'tweaks.dart';

abstract class GameAudio {
  void play(String name, [double gap = 0.05]);
  void unlock();
  void startMusic();
  void stopMusic();
  void setPrefs({bool? music, bool? sfx});
  void destroy();
}

Uint8List _renderMusicIsolate(double vol) => renderMusic(vol);

class SynthAudio implements GameAudio {
  final Tweaks tweaks;
  bool _music = true;
  bool _sfx = true;
  bool _musicWanted = false;
  bool _musicPlaying = false;
  final Map<String, Source> _sources = {};
  final Map<String, List<AudioPlayer>> _pool = {};
  final Map<String, int> _next = {};
  final Map<String, double> _last = {};
  AudioPlayer? _musicPlayer;
  Source? _musicSource;
  final Stopwatch _clock = Stopwatch()..start();
  final List<void Function()> _unsubs = [];
  bool _disposed = false;

  SynthAudio(this.tweaks) {
    for (final k in ['muted', 'sfxVolume', 'musicVolume']) {
      _unsubs.add(tweaks.subscribe(k, (_) => _applyLevels()));
    }
    unawaited(_init());
  }

  Future<Source> _toSource(String name, Uint8List wav) async {
    if (kIsWeb) return BytesSource(wav, mimeType: 'audio/wav');
    final dir = Directory('${(await getTemporaryDirectory()).path}/inkbound_audio');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}/$name.wav');
    await f.writeAsBytes(wav, flush: true);
    return DeviceFileSource(f.path, mimeType: 'audio/wav');
  }

  Future<void> _init() async {
    try {
      await AudioPlayer.global.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    } catch (_) {}
    try {
      for (final name in sfxNames) {
        if (_disposed) return;
        final wav = renderSfx(name, 1.0);
        _sources[name] = await _toSource(name, wav);
        final players = <AudioPlayer>[];
        for (var i = 0; i < 2; i++) {
          final p = AudioPlayer(playerId: 'sfx_${name}_$i');
          await p.setReleaseMode(ReleaseMode.stop);
          await p.setSource(_sources[name]!);
          players.add(p);
        }
        _pool[name] = players;
        // Let a frame through between renders.
        await Future<void>.delayed(Duration.zero);
      }
      _applyLevels();
      final music = await compute(_renderMusicIsolate, 1.0);
      if (_disposed) return;
      _musicSource = await _toSource('music', music);
      final mp = AudioPlayer(playerId: 'music');
      await mp.setReleaseMode(ReleaseMode.loop);
      _musicPlayer = mp;
      _applyLevels();
      if (_musicWanted) startMusic();
    } catch (e) {
      debugPrint('[inkbound] audio unavailable: $e');
    }
  }

  double get _muteGain => tweaks.b('muted') ? 0 : 1;
  double get _sfxGain => _muteGain * tweaks.n('sfxVolume') * (_sfx ? 1 : 0);
  double get _musicGain => _muteGain * tweaks.n('musicVolume') * (_music ? 1 : 0);

  void _applyLevels() {
    for (final players in _pool.values) {
      for (final p in players) {
        unawaited(p.setVolume(_sfxGain.clamp(0.0, 1.0)).catchError((_) {}));
      }
    }
    unawaited(_musicPlayer?.setVolume(_musicGain.clamp(0.0, 1.0)).catchError((_) {}));
  }

  @override
  void unlock() {
    if (_musicWanted) startMusic();
  }

  @override
  void play(String name, [double gap = 0.05]) {
    final players = _pool[name];
    if (players == null || _sfxGain <= 0) return;
    final now = _clock.elapsedMicroseconds / 1e6;
    if (now - (_last[name] ?? -1) < gap) return;
    _last[name] = now;
    final i = _next[name] ?? 0;
    _next[name] = (i + 1) % players.length;
    final p = players[i];
    unawaited(() async {
      try {
        await p.stop();
        await p.setVolume(_sfxGain.clamp(0.0, 1.0));
        await p.resume();
      } catch (_) {}
    }());
  }

  @override
  void startMusic() {
    _musicWanted = true;
    final mp = _musicPlayer;
    final src = _musicSource;
    if (mp == null || src == null || _musicPlaying) return;
    _musicPlaying = true;
    unawaited(() async {
      try {
        await mp.setVolume(_musicGain.clamp(0.0, 1.0));
        await mp.play(src);
      } catch (_) {
        _musicPlaying = false;
      }
    }());
  }

  @override
  void stopMusic() {
    _musicWanted = false;
    if (_musicPlaying) {
      _musicPlaying = false;
      unawaited(_musicPlayer?.stop().catchError((_) {}));
    }
  }

  @override
  void setPrefs({bool? music, bool? sfx}) {
    if (music != null) _music = music;
    if (sfx != null) _sfx = sfx;
    _applyLevels();
  }

  @override
  void destroy() {
    _disposed = true;
    for (final u in _unsubs) {
      u();
    }
    stopMusic();
    for (final players in _pool.values) {
      for (final p in players) {
        unawaited(p.dispose());
      }
    }
    unawaited(_musicPlayer?.dispose());
  }
}
