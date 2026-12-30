/// The feel of the device: a buzz on phones, and the sounds of its wheel, knobs, keys and cassette deck.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'windows_voices.dart';

/// Made by assets/make_presses.py, three takes of each.
enum PressSound {
  wheel(SoundPart.wheel),
  press(SoundPart.press),
  back(SoundPart.press),
  volume(SoundPart.volume),
  scroll(SoundPart.scroll),
  key(SoundPart.key),
  release(SoundPart.key);

  const PressSound(this.part);
  final SoundPart part;
}

/// What has a level of its own in Settings, from 0 to [levels]. [normal] is the level at first.
sealed class LevelPart {
  static const levels = 10;
  String get label;
  int get normal;

  /// The name it is kept under. All of them start with 'level_', and are synced and backed up by that.
  String get setting;
}

/// How strongly the phone buzzes.
enum FeelPart implements LevelPart {
  wheel('Wheel', 4),
  press('Buttons', 6);

  const FeelPart(this.label, this.normal);
  @override
  final String label;
  @override
  final int normal;
  @override
  String get setting => 'level_feel_$name';
}

enum SoundPart implements LevelPart {
  wheel('Wheel', 6),
  press('Button presses', 6),
  volume('Volume knob', 6, stereo: true),
  scroll('Scroll knob', 6, stereo: true),
  key('Stereo keys', 6, stereo: true),
  tape('Tape deck', LevelPart.levels);

  const SoundPart(this.label, this.normal, {this.stereo = false});
  @override
  final String label;
  @override
  final int normal;

  /// Only the stereo has it.
  final bool stereo;

  /// How loud [level] is, from 0 to 1. Even the highest leaves the music in front.
  static double loudness(int level) => level.clamp(0, LevelPart.levels) / LevelPart.levels / 2;
  @override
  String get setting => 'level_$name';
}

/// Made by assets/make_tape.py.
enum TapeSound {
  load,
  turn,
  rewind,
  stop;

  String get asset => 'assets/tape_$name.wav';
}

abstract interface class WheelFeedback {
  /// One detent of the wheel or of a knob. Called often, must return at once.
  void tick({bool volume = false});
  void press({bool back = false});

  /// A key of the stereo going down and coming up. What it does may call [press] as well, which is then not heard.
  void keyDown();
  void keyUp();

  /// Takes the place of the one before. [volume] is that of the music.
  void tape(TapeSound sound, double volume);

  /// While a level is being set the wheel itself is silent, so that only [sample] is heard, or felt.
  LevelPart? setting;

  /// The sound or the buzz of [setting] at [level].
  void sample(int level);
  void dispose();
}

class NoFeedback implements WheelFeedback {
  @override
  LevelPart? setting;
  @override
  void sample(int level) {}
  @override
  void tick({bool volume = false}) {}
  @override
  void press({bool back = false}) {}
  @override
  void keyDown() {}
  @override
  void keyUp() {}
  @override
  void tape(TapeSound sound, double volume) {}
  @override
  void dispose() {}
}

/// Reads its settings through callbacks so changes apply at once.
class DeviceFeedback implements WheelFeedback {
  DeviceFeedback({required this.feel, required this.stereo, required this.level});

  /// From 0 to [LevelPart.levels]. Always 0 where nothing can buzz.
  final int Function(FeelPart part) feel;

  /// Whether it has knobs and heavy keys at the moment, rather than a wheel.
  final bool Function() stereo;

  /// From 0 to [LevelPart.levels].
  final int Function(SoundPart part) level;
  @override
  LevelPart? setting;
  final Stopwatch _since = Stopwatch()..start();
  int _lastTick = -1000, _lastKey = -1000, _lastSample = -1000, _lastBuzz = -1000, _take = 0;
  final Map<String, Future<_Sound>> _sounds = {};
  final Map<String, _Sound> _ready = {};
  _Sound? _onAir;
  int _asked = 0;

  @override
  void tick({bool volume = false}) {
    final now = _since.elapsedMilliseconds;
    // Closer together they would run into one long buzz.
    if (setting is! FeelPart && now - _lastBuzz >= 40) {
      _lastBuzz = now;
      _buzz(FeelPart.wheel, feel(FeelPart.wheel));
    }
    // Faster than this it would be a buzz.
    if (now - _lastTick < 24) return;
    _lastTick = now;
    if (setting != null) return;
    _sound(!stereo() ? PressSound.wheel : (volume ? PressSound.volume : PressSound.scroll));
  }

  @override
  void press({bool back = false}) {
    _buzz(FeelPart.press, feel(FeelPart.press));
    if (_since.elapsedMilliseconds - _lastKey < 80) return;
    _sound(stereo() ? PressSound.key : (back ? PressSound.back : PressSound.press));
  }

  @override
  void keyDown() => _sound(PressSound.key);

  @override
  void keyUp() {
    _lastKey = _since.elapsedMilliseconds;
    _sound(PressSound.release);
  }

  @override
  void sample(int level) {
    switch (setting) {
      case null:
        return;
      case SoundPart.tape:
        _tape(TapeSound.stop, SoundPart.loudness(level));
      case final part:
        final now = _since.elapsedMilliseconds;
        if (now - _lastSample < 60) return;
        _lastSample = now;
        if (part is FeelPart) return _buzz(part, level);
        _play(PressSound.values.firstWhere((s) => s.part == part), level);
    }
  }

  void _buzz(FeelPart what, int level) {
    if (level > 0) AndroidFeel.buzz(what, level.clamp(0, LevelPart.levels) / LevelPart.levels);
  }

  void _sound(PressSound what) => _play(what, level(what.part));

  void _play(PressSound what, int level) {
    if (level <= 0) return;
    final volume = SoundPart.loudness(level);
    if (Platform.isAndroid && what == PressSound.wheel) return AndroidFeel.wheel(_take = (_take + 1) % 3, volume);
    // On Android each take needs a player of its own, so there are fewer.
    final takes = Platform.isAndroid ? 1 : 3;
    final asset = 'assets/${what.name}_${(_take = (_take + 1) % 3) % takes + 1}.wav';
    final ready = _ready[asset];
    if (ready != null) return ready.play(volume);
    if (_sounds.containsKey(asset)) return;
    // Too late for this one, but not for the next.
    (_sounds[asset] = _Sound.load(asset)).then((s) => _ready[asset] = s, onError: (Object e) {
      debugPrint('The sound of a press is unavailable: $e');
    });
  }

  @override
  void tape(TapeSound sound, double volume) => _tape(sound, volume * SoundPart.loudness(level(SoundPart.tape)));

  Future<void> _tape(TapeSound sound, double volume) async {
    final asked = ++_asked;
    if (volume <= 0) return _onAir?.stop();
    try {
      final next = await (_sounds[sound.asset] ??= _Sound.load(sound.asset));
      if (asked != _asked) return;
      _onAir?.stop();
      (_onAir = next).play(volume);
    } catch (e) {
      debugPrint('The tape sound is unavailable: $e');
    }
  }

  @override
  void dispose() {
    _asked++;
    for (final s in _sounds.values) {
      s.then((s) => s.dispose()).ignore();
    }
  }
}

/// Android's own way to both, in MainActivity.kt. Flutter's buzz is faint, and absent on phones that do not vibrate for
/// touches, while PhonL has a setting for it. And a music player is too slow for a sound as short as the wheel's.
abstract final class AndroidFeel {
  @visibleForTesting
  static const channel = MethodChannel('phonl/feel');

  /// [strength] is from 0 to 1.
  static void buzz(FeelPart what, double strength) => _tell('buzz', {'what': what.name, 'strength': strength});
  static void wheel(int take, double volume) => _tell('wheel', {'take': take, 'volume': volume});

  static void _tell(String method, Object about) => channel.invokeMethod<void>(method, about).catchError((Object e) {
        debugPrint('The phone gives no $method: $e');
      });
}

abstract interface class _Sound {
  void play(double volume);
  void stop();
  void dispose();

  static Future<_Sound> load(String asset) async {
    if (!Platform.isWindows) return _PlayerSound.load(asset);
    final data = await rootBundle.load(asset);
    return _WindowsSound(WindowsWav(Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))));
  }
}

class _WindowsSound implements _Sound {
  _WindowsSound(this._wav);
  final WindowsWav _wav;
  double _volume = 1;

  @override
  void play(double volume) {
    if (volume != _volume) {
      stop();
      _wav.scale(_volume = volume);
    }
    WindowsVoices.instance.play(_wav);
  }

  @override
  void stop() => WindowsVoices.instance.stop(_wav);
  @override
  void dispose() => WindowsVoices.instance.close();
}

class _PlayerSound implements _Sound {
  _PlayerSound(this._player);
  final AudioPlayer _player;

  static Future<_PlayerSound> load(String asset) async {
    final p = AudioPlayer(handleInterruptions: false, androidApplyAudioAttributes: false, handleAudioSessionActivation: false);
    await p.setAsset(asset);
    return _PlayerSound(p);
  }

  @override
  void play(double volume) {
    _player.setVolume(volume).ignore();
    _player.seek(Duration.zero).then((_) => _player.play()).ignore();
  }

  @override
  void stop() => _player.pause().ignore();
  @override
  void dispose() => _player.dispose().ignore();
}
