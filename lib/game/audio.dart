// Sound playback. Effects are short mp3 files in assets/audio/sfx/, and the
// music is one of the mp3 tracks in assets/audio/bgm/, picked at random and
// reshuffled every time a track ends during gameplay.
// Nothing waits on audio; a missing or broken file is skipped silently.
import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'tweaks.dart';

abstract class GameAudio {
  void play(String name, [double gap = 0.05]);
  void unlock();
  void startMusic();
  void stopMusic();
  void setPrefs({bool? music, bool? sfx});
  void destroy();
}

/// Every sound effect name the game plays. Each maps to assets/audio/sfx/NAME.mp3.
const List<String> sfxNames = [
  'clear', 'deny', 'echo', 'erase', 'fall', 'jump', 'land', 'lock', 'machine',
  'pigment', 'pulse', 'recycle', 'rewind', 'star', 'step', 'sweep', 'swap',
  'tap', 'thread', 'warn',
];

/// Background tracks, assets/audio/bgm/bgm_1.mp3 to bgm_5.mp3.
const List<String> bgmTracks = [
  'bgm/bgm_1.mp3', 'bgm/bgm_2.mp3', 'bgm/bgm_3.mp3', 'bgm/bgm_4.mp3', 'bgm/bgm_5.mp3',
];

/// Audio context that never asks for audio focus, so music and effects (and
/// other apps) play together instead of one pausing the other.
AudioContext _mixContext() => AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: false,
        stayAwake: false,
        contentType: AndroidContentType.music,
        usageType: AndroidUsageType.media,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.playback,
        options: const <AVAudioSessionOptions>{AVAudioSessionOptions.mixWithOthers},
      ),
    );

class AssetAudio implements GameAudio {
  final Tweaks tweaks;
  final math.Random _rng = math.Random();
  bool _music = true;
  bool _sfx = true;
  bool _musicWanted = false;
  bool _musicPlaying = false;
  String? _lastTrack;
  final Map<String, List<AudioPlayer>> _pool = {};
  final Map<String, int> _next = {};
  final Map<String, int> _last = {};
  final Stopwatch _clock = Stopwatch()..start();
  AudioPlayer? _musicPlayer;
  StreamSubscription<void>? _musicDone;
  final List<void Function()> _unsubs = [];
  bool _disposed = false;

  AssetAudio(this.tweaks) {
    for (final k in ['muted', 'sfxVolume', 'musicVolume']) {
      _unsubs.add(tweaks.subscribe(k, (_) => _applyLevels()));
    }
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
      await AudioPlayer.global.setAudioContext(_mixContext());
    } catch (_) {}
    try {
      for (final name in sfxNames) {
        if (_disposed) return;
        // One bad file only drops that effect; the rest keep loading.
        try {
          final players = <AudioPlayer>[];
          for (var i = 0; i < 2; i++) {
            final p = AudioPlayer(playerId: 'sfx_${name}_$i');
            await p.setAudioContext(_mixContext());
            // Low latency on Android uses SoundPool, which never takes audio
            // focus, so effects can't cut the music.
            await p.setPlayerMode(PlayerMode.lowLatency);
            await p.setReleaseMode(ReleaseMode.stop);
            await p.setSource(AssetSource('audio/sfx/$name.mp3'));
            players.add(p);
          }
          _pool[name] = players;
        } catch (e) {
          debugPrint('[inkbound] sfx "$name" unavailable: $e');
        }
        // Let a frame through between players.
        await Future<void>.delayed(Duration.zero);
      }
      final mp = AudioPlayer(playerId: 'music');
      await mp.setAudioContext(_mixContext());
      await mp.setReleaseMode(ReleaseMode.stop);
      _musicDone = mp.onPlayerComplete.listen((_) {
        // Track ended: shuffle to another one while gameplay keeps going.
        if (_musicWanted && !_disposed) _playRandomTrack();
      });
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
    // A browser may have blocked the automatic start; retry on a real gesture.
    final mp = _musicPlayer;
    if (_musicWanted && mp != null && mp.state != PlayerState.playing) _playRandomTrack();
  }

  @override
  void play(String name, [double gap = 0.05]) {
    final players = _pool[name];
    if (players == null || _sfxGain <= 0) return;
    final now = _clock.elapsedMilliseconds;
    if (now - (_last[name] ?? -1000000) < gap * 1000) return;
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

  /// Picks a random track, never the one that just played when there is a choice.
  String _pickTrack() {
    final choices = bgmTracks.where((t) => t != _lastTrack).toList();
    final list = choices.isEmpty ? bgmTracks : choices;
    final t = list[_rng.nextInt(list.length)];
    _lastTrack = t;
    return t;
  }

  void _playRandomTrack() {
    final mp = _musicPlayer;
    if (mp == null) return;
    _musicPlaying = true;
    unawaited(() async {
      try {
        await mp.setVolume(_musicGain.clamp(0.0, 1.0));
        await mp.play(AssetSource('audio/${_pickTrack()}'));
      } catch (_) {
        _musicPlaying = false;
      }
    }());
  }

  @override
  void startMusic() {
    _musicWanted = true;
    if (_musicPlayer == null || _musicPlaying) return;
    _playRandomTrack();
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
    _musicDone?.cancel();
    for (final players in _pool.values) {
      for (final p in players) {
        unawaited(p.dispose());
      }
    }
    unawaited(_musicPlayer?.dispose());
  }
}
