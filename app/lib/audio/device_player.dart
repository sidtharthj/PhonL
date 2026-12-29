library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;

import '../bring/other_uploads.dart' show AnotherUpload;
import '../core/contracts.dart';
import '../core/models.dart';
import '../data/songs_ahead.dart' show Ahead;
import 'engine.dart';

/// Told when the engine finds the length of one of the user's own files.
typedef DurationFound = void Function(Track track, Duration duration);

/// One place in the queue. Compared by identity, so the same song may appear twice.
class _Entry {
  _Entry(this.track);
  Track track;

  /// Another upload of the same song, once its own turned out not to play.
  Track? standIn;

  /// The user put it in the queue, so it goes before what was there.
  bool added = false;

  /// Uploads that did not play.
  final tried = <String>{};

  /// Whether it was opened once more after some trouble.
  bool again = false;

  /// Its sound alone was not to be had, so YouTube's own player plays it.
  bool byYouTube = false;

  void forget() {
    standIn = null;
    tried.clear();
    again = byYouTube = false;
  }
}

/// The app's [Player]. Every request to play something takes a new ticket number;
/// anything that finishes with an old ticket is thrown away, so the last request always wins.
class DevicePlayer implements Player {
  DevicePlayer({
    required Library library,
    required AudioEngine engine,
    SoundFocus focus = const NoFocus(),
    DurationFound? onDuration,
    String? Function(String trackId)? downloaded,
    AnotherUpload? another,
    Ahead? ahead,
    bool Function()? wantsPicture,
    Random? random,
  })  : _library = library,
        _engine = engine,
        _focus = focus,
        _onDuration = onDuration,
        _downloaded = downloaded,
        _another = another,
        _ahead = ahead,
        _wantsPicture = wantsPicture ?? (() => false),
        _random = random ?? Random() {
    _subs = [
      _engine.phases.listen(_onPhase),
      _engine.durations.listen(_onEngineDuration),
      _engine.errors.listen(_onEngineError),
      _focus.events.listen(_onFocus),
    ];
    _onLifecycle(WidgetsBinding.instance.lifecycleState);
    _life = AppLifecycleListener(onStateChange: _onLifecycle);
    if (_ahead != null) _library.addListener(_onPicture);
    _volume = _cleanVolume(_library.setting<double>('volume', 1));
    unawaited(_quietly(_engine.setVolume(_volume)));
    _restore();
    _emit();
  }

  static const queueKey = 'playerQueue';
  static const spotKey = 'playerSpot';
  static const _tickSeen = Duration(milliseconds: 250);

  /// Enough for history, saving and noticing a stall when nobody sees the progress bar.
  static const _tickUnseen = Duration(seconds: 1);
  static const _stallLimit = Duration(seconds: 15);
  static const _openLimit = Duration(seconds: 30);

  /// For the sound of a whole song to come. After that YouTube's player, which begins at once, is the better choice.
  static const _soundLimit = Duration(seconds: 45);

  /// Longer than any wait that [onward] may ask for.
  static const _waitLimit = Duration(seconds: 10);
  /// Before a song that had trouble is opened once more.
  static const _breath = Duration(seconds: 3);

  /// How many uploads of a song are tried before it counts as missing.
  static const _uploads = 3;
  static const _moment = Duration(milliseconds: 1500);

  /// The system's own stop comes within this time of leaving. A phone that is busy takes a few seconds for it.
  static const _leaving = Duration(seconds: 5);
  static const _recentAfter = Duration(seconds: 10);
  static const _saveEvery = Duration(seconds: 10);
  static const _maxSaved = 500;

  static const _stalled =
      AppFailure(FailureKind.unknown, 'The song stopped by itself. Try again in a moment.');

  final Library _library;
  final AudioEngine _engine;
  final SoundFocus _focus;
  final DurationFound? _onDuration;

  /// The path of a YouTube song that is kept on this device.
  final String? Function(String trackId)? _downloaded;
  final AnotherUpload? _another;

  /// Brings the sound of YouTube's songs, without their video. Null where there is no way to do that: there YouTube's
  /// player plays them.
  final Ahead? _ahead;

  /// Whether YouTube's picture is to be seen, which a file does not have.
  final bool Function() _wantsPicture;
  final Random _random;
  late final List<StreamSubscription<Object?>> _subs;
  late final AppLifecycleListener _life;

  final _state = ValueNotifier(const PlayerSnapshot());
  final _position = ValueNotifier(Duration.zero);
  final _duration = ValueNotifier(Duration.zero);
  final _sleep = ValueNotifier<Duration?>(null);

  @override
  ValueListenable<PlayerSnapshot> get state => _state;
  @override
  ValueListenable<Duration> get position => _position;
  @override
  ValueListenable<Duration> get duration => _duration;
  @override
  ValueListenable<Duration?> get sleepRemaining => _sleep;

  // Queue. [_queue] is the playing order, [_original] the order to return to after shuffle.
  List<_Entry> _queue = [];
  List<_Entry> _original = [];
  int _index = -1;
  String? _label;
  LoopMode _loop = LoopMode.off;
  bool _shuffle = false;

  // Playback. The public status is derived from these in [_status].
  int _ticket = 0;
  bool _want = false; // the user wants sound
  bool _pending = false; // a resolve or load for the current ticket is running
  bool _loaded = false; // the engine holds the current track
  bool _buffering = false;
  bool _ended = false; // stopped at the end of the current track
  AppFailure? _failure;
  EngineSource? _source;
  Duration? _engineDuration;

  // Per track.
  bool _counted = false;
  Duration _listened = Duration.zero;
  Duration _lastPosition = Duration.zero;

  /// How far this track has played. Some engines report zero at the very end.
  Duration _furthest = Duration.zero;
  Duration _stuckFor = Duration.zero;
  bool _skippedOne = false;

  /// The current song came up by itself or through next, so a missing one may be passed over.
  bool _maySkip = false;

  /// The app is not on the screen.
  bool _unseen = false;

  /// Run for a moment after the other player was paused over there, and after the user left. When both do, it was the
  /// system that paused it.
  Timer? _pausedThere, _left;

  List<Track> _wished = const [];

  /// What takes the place of the queue, while it is waited for, and the queue as it was then.
  ({Onward onward, Set<_Entry> queue})? _coming;
  Timer? _patience;

  int _seeks = 0;
  bool _resumeAfterPause = false;
  double _volume = 1;
  double _duck = 1;
  bool _disposed = false;
  Duration _tick = _tickSeen;
  Timer? _ticker;
  Timer? _sleepTimer;
  Timer? _volumeSave;
  Timer? _queueSave;
  Duration _sinceSave = Duration.zero;

  _Entry? get _current => _index >= 0 && _index < _queue.length ? _queue[_index] : null;

  PlayerStatus get _status {
    if (_current == null) return PlayerStatus.idle;
    if (_failure != null) return PlayerStatus.failed;
    if (!_want) return PlayerStatus.paused;
    return _pending || _buffering ? PlayerStatus.loading : PlayerStatus.playing;
  }

  void _emit() {
    if (_disposed) return;
    _state.value = PlayerSnapshot(
      queue: List.unmodifiable([for (final e in _queue) e.track]),
      index: _index,
      status: _status,
      loop: _loop,
      shuffle: _shuffle,
      volume: _volume,
      sourceLabel: _label,
      failure: _failure,
      ended: _ended,
      onDevice: _current != null && !_remote,
      standIn: _remote || _ahead != null ? _current?.standIn : null,
    );
    _runTicker();
    _wish();
  }

  /// Has the next song fetched once this one plays, so that it follows without a wait.
  void _wish() {
    final ahead = _ahead;
    if (ahead == null || _status != PlayerStatus.playing) return;
    final next = _picture || _loop == LoopMode.one
        ? null
        : _index + 1 < _queue.length
            ? _queue[_index + 1]
            : _loop == LoopMode.all
                ? _queue.first
                : null;
    final wishes = [if (next != null && next.track.isYouTube && _fileOf(next) == null) next.standIn ?? next.track];
    if (listEquals(wishes, _wished)) return;
    ahead.want(_wished = wishes);
  }

  /// Whether a video is to be seen now. Nobody watches one while the app is out of sight.
  bool get _picture => !_unseen && _wantsPicture();

  void _runTicker() {
    if (_want && _loaded) {
      _ticker ??= Timer.periodic(_tick, (_) => _onTick());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  /// Hidden also means minimised. An inactive window is only without the keyboard, still in view.
  void _onLifecycle(AppLifecycleState? s) {
    final seen = s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
    _onSeen(s != AppLifecycleState.hidden && s != AppLifecycleState.paused);
    final tick = seen ? _tickSeen : _tickUnseen;
    if (tick == _tick) return;
    _tick = tick;
    _ticker?.cancel();
    _ticker = null;
    _runTicker();
  }

  void _onSeen(bool seen) {
    if (_ahead == null || seen != _unseen) return;
    _unseen = !seen;
    _left?.cancel();
    _left = null;
    if (seen) return _onPicture();
    if (_pausedThere != null) return _goOnAlone();
    _left = Timer(_leaving, () => _left = null);
  }

  /// The system stopped YouTube's player because the user left. The sound alone does not need it.
  void _goOnAlone() {
    if (!_remote || _failure != null || _ended || _coming != null) return;
    _current!.byYouTube = false;
    _want = true;
    unawaited(_reopen(_maySkip));
  }

  /// The video was asked for while only the sound plays.
  void _onPicture() {
    if (!_want || !_loaded || _remote || !(_current?.track.isYouTube ?? false) || !_picture) return;
    if (_fileOf(_current!) == null) unawaited(_reopen(_maySkip));
  }

  // ---- Queue ----------------------------------------------------------------

  @override
  Future<void> playAll(List<Track> tracks, {int start = 0, String? label}) async {
    if (tracks.isEmpty) return;
    _fill([for (final t in tracks) _Entry(t)], start.clamp(0, tracks.length - 1), label);
    _skippedOne = false;
    await _start(_index);
  }

  void _fill(List<_Entry> entries, int start, String? label) {
    _original = entries;
    _queue = [...entries];
    _index = start;
    _label = label;
    if (_shuffle) _shuffleAroundCurrent();
    _saveQueueSoon();
  }

  @override
  Future<void> addToQueue(Track t) async => _insert(t, _index + 1 + _added.length);

  @override
  Future<void> playNext(Track t) async => _insert(t, _index + 1);

  @override
  Future<void> addToEnd(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    final entries = [for (final t in tracks) _Entry(t)];
    _queue.addAll(entries);
    _original.addAll(entries);
    if (_index < 0) _park(0);
    _saveQueueSoon();
    _emit();
  }

  /// The songs the user added, right after the current one.
  List<_Entry> get _added => _queue.skip(_index + 1).takeWhile((e) => e.added).toList();

  void _insert(Track t, int at) {
    final entry = _Entry(t)..added = true;
    // Without shuffle it stays behind the same song.
    _original.insert(at == 0 ? 0 : _original.indexOf(_queue[at - 1]) + 1, entry);
    _queue.insert(at, entry);
    if (_index < 0) _park(0);
    _saveQueueSoon();
    _emit();
  }

  @override
  Future<void> removeAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final wasPlaying = _want;
    _original.remove(_queue.removeAt(index));
    _saveQueueSoon();
    if (index != _index) {
      if (index < _index) _index--;
      _emit();
    } else if (_queue.isEmpty) {
      _label = null;
      _park(-1);
      _emit();
    } else if (index < _queue.length) {
      if (wasPlaying) return _start(index);
      _park(index);
      _emit();
    } else if (wasPlaying && _loop == LoopMode.all) {
      return _start(0);
    } else {
      _park(_queue.length - 1);
      _emit();
    }
  }

  @override
  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _skippedOne = false;
    await _start(index);
  }

  @override
  Future<void> next() async {
    if (_current == null) return;
    _skippedOne = false;
    if (_coming != null) {
      _want = true;
      return _change();
    }
    if (_index + 1 < _queue.length) return _start(_index + 1, maySkip: true);
    // The button always acts, whatever the loop mode.
    _want = true;
    await (_goOnward(around: true) ?? _start(0, maySkip: true));
  }

  @override
  Future<void> previous() async {
    if (_current == null) return;
    _skippedOne = false;
    if (_coming != null) return _start(_index);
    if (_failure == null && _position.value > const Duration(seconds: 3)) return seek(Duration.zero);
    if (_index > 0) return _start(_index - 1);
    if (_loop == LoopMode.all && _queue.length > 1) return _start(_queue.length - 1);
    if (_failure != null) return retry();
    await seek(Duration.zero);
  }

  @override
  Future<void> setLoop(LoopMode m) async {
    _loop = m;
    _saveQueueSoon();
    _emit();
  }

  Onward? Function({required bool around})? _onward;
  @override
  set onward(Onward? Function({required bool around})? ask) => _onward = ask;

  @override
  Future<void> setShuffle(bool on) async {
    if (on == _shuffle) return;
    _shuffle = on;
    final current = _current;
    if (on) {
      _shuffleAroundCurrent();
    } else {
      _queue = [..._original];
      _index = current == null ? -1 : _queue.indexOf(current);
    }
    _saveQueueSoon();
    _emit();
  }

  /// The current track moves to the front so that everything else is still to come. What the user added stays next.
  void _shuffleAroundCurrent() {
    final current = _current;
    if (current == null) return;
    final first = [current, ..._added];
    _queue = [...first, ..._original.where((e) => !first.contains(e)).toList()..shuffle(_random)];
    _index = 0;
  }

  // ---- Playing --------------------------------------------------------------

  /// Moves to [index] without loading anything.
  void _park(int index, {Duration at = Duration.zero}) {
    _ticket++;
    _coming = null;
    _patience?.cancel();
    _pausedThere?.cancel();
    _pausedThere = null;
    _want = _pending = _loaded = _buffering = _ended = false;
    _failure = null;
    _source = null;
    _index = index;
    _current
      ?..again = false
      ..byYouTube = false;
    _resetTrack(at);
    unawaited(_quietly(_engine.pause()));
  }

  void _resetTrack(Duration at) {
    _counted = false;
    _listened = Duration.zero;
    _engineDuration = null;
    _duration.value = _current?.track.duration ?? Duration.zero;
    _setPosition(at);
  }

  void _setPosition(Duration at) {
    _position.value = _lastPosition = _furthest = at;
    _stuckFor = Duration.zero;
  }

  Future<void> _start(int index, {Duration at = Duration.zero, bool maySkip = false}) {
    _park(index, at: at);
    _want = true;
    return _open(maySkip: maySkip);
  }

  /// Opens the current track at the current position. Never throws.
  Future<void> _open({EngineSource? reuse, bool maySkip = false}) async {
    final ticket = ++_ticket;
    _maySkip = maySkip;
    final entry = _current!;
    final at = _position.value;
    _pending = true;
    _loaded = _buffering = _ended = false;
    _failure = null;
    _emit();
    _saveSpot();
    // The old track must not be heard while the new one is on its way.
    unawaited(_quietly(_engine.pause()));
    try {
      final source = _source = reuse ?? _find(entry);
      if (reuse == null && source is RemoteSource && _ahead != null && !_picture && !entry.byYouTube) {
        return await _awaitSound(entry, source.track);
      }
      final length = await _engine.load(source, at: at).timeout(_openLimit);
      if (ticket != _ticket) return;
      _pending = false;
      _loaded = true;
      // YouTube says only later that a song is not available. See [_onTick].
      if (!_remote) _skippedOne = false;
      if (length != null) _onEngineDuration(length);
      final wanted = _position.value;
      if (wanted != at) await _seekEngine(wanted);
      if (ticket != _ticket) return;
      _emit();
      await _playLoaded();
    } catch (e) {
      if (ticket != _ticket) return;
      return _overcome(_asFailure(e));
    }
  }

  /// Shows the song as loading until its sound is here, which also keeps the system from putting the app to sleep.
  Future<void> _awaitSound(_Entry entry, Track upload) async {
    final ticket = _waitOn(), maySkip = _maySkip;
    _source = null;
    // What was wished for makes room.
    _wished = const [];
    try {
      await _ahead!.get(upload).timeout(_soundLimit);
      if (_ahead.pathOf(upload.id) == null) throw StateError('The file has gone again');
    } catch (e) {
      if (ticket != _ticket || _disposed) return;
      debugPrint('Sound: $e');
      final f = _asFailure(e);
      // YouTube's player would not get through either.
      if (_want && f.kind == FailureKind.offline && f.cause is! TimeoutException) return _overcome(f);
      entry.byYouTube = true;
    }
    if (ticket != _ticket || _disposed) return;
    return _reopen(maySkip);
  }

  /// Looks for a way to go on with the song before giving up on it. Each is tried a few times at most.
  Future<void> _overcome(AppFailure f) {
    final entry = _current!;
    if (_remote && _want) {
      if (f.kind == FailureKind.unavailable && _another != null && entry.tried.length < _uploads - 1) return _playAnother(entry, f);
      // An answer that took too long would take as long again, and a refusal is not asked about twice.
      final passes = f.kind == FailureKind.unknown || f.kind == FailureKind.offline && f.cause is! TimeoutException;
      if (passes && !entry.again) return _onceMore(entry);
    } else if (_want && entry.track.isYouTube && !entry.byYouTube && _fileOf(entry) != _downloaded?.call(entry.track.id)) {
      // The sound that was fetched does not play.
      entry.byYouTube = true;
      return _reopen(_maySkip);
    }
    if (_passOver(f) case final going?) return going;
    _fail(f);
    return Future.value();
  }

  /// Shows the song as loading, and answers the ticket for what comes next.
  int _waitOn() {
    _pending = true;
    _loaded = _buffering = false;
    _failure = null;
    unawaited(_quietly(_engine.pause()));
    _emit();
    return ++_ticket;
  }

  Future<void> _playAnother(_Entry entry, AppFailure f) async {
    entry.tried.add((entry.standIn ?? entry.track).id);
    final ticket = _waitOn(), maySkip = _maySkip;
    Track? other;
    try {
      other = await _another!(entry.track, entry.tried).timeout(_openLimit);
    } catch (e) {
      debugPrint('Another upload: $e');
    }
    if (ticket != _ticket || _disposed) return;
    entry.standIn = other;
    entry.byYouTube = false;
    if (other == null) {
      _pending = false;
      if (_passOver(f) case final going?) return going;
      return _fail(f);
    }
    return _reopen(maySkip);
  }

  Future<void> _onceMore(_Entry entry) {
    entry.again = true;
    final ticket = _waitOn(), maySkip = _maySkip;
    _patience?.cancel();
    _patience = Timer(_breath, () {
      if (ticket == _ticket && !_disposed) unawaited(_reopen(maySkip));
    });
    return Future.value();
  }

  Future<void> _reopen(bool maySkip) async {
    _source = null;
    if (_want) return _open(maySkip: maySkip);
    // Paused meanwhile: it opens when play is pressed.
    _pending = false;
    _emit();
  }

  /// Goes on when the current song is not available. One is passed over, never two in a row, also when the queue
  /// changed in between.
  Future<void>? _passOver(AppFailure f) {
    if (!_maySkip || f.kind != FailureKind.unavailable || !_want || _skippedOne) return null;
    // Before going on: the next song may turn out to be missing at once.
    _skippedOne = true;
    final going = _goOn(passing: true);
    if (going == null) _skippedOne = false;
    return going;
  }

  /// YouTube's own player plays the current song. True as soon as it is chosen, before it loads.
  bool get _remote {
    final t = _current?.track;
    if (t == null || !t.isYouTube) return false;
    return _source == null ? _fileOf(_current!) == null : _source is RemoteSource;
  }

  String? _fileOf(_Entry entry) {
    final t = entry.track;
    if (!t.isYouTube) return _library.localPath(t.id);
    final kept = _downloaded?.call(t.id);
    return kept != null || _picture || entry.byYouTube ? kept : _ahead?.pathOf((entry.standIn ?? t).id);
  }

  /// Only downloads and files listed in the library are opened, never a path that came with a backup.
  EngineSource _find(_Entry entry) {
    final t = entry.track;
    final path = _fileOf(entry);
    if (path != null) return FileSource(path);
    if (t.isYouTube) return RemoteSource(entry.standIn ?? t);
    // Without a path it came from another device or a backup.
    throw AppFailure(FailureKind.unavailable,
        t.link == null ? 'This song is a file on another device. Add it here under My files.' : 'This file has been moved or deleted.');
  }

  Future<void> _playLoaded() async {
    final ticket = _ticket;
    if (!_want) return;
    final bool granted;
    try {
      if (_remote) {
        // Holding the sound ourselves would silence the other player. News about it is ignored from
        // here on, so what the last news changed is put back.
        _resumeAfterPause = false;
        _endDuck();
        await _quietly(_focus.release());
        granted = true;
      } else {
        granted = await _focus.activate();
      }
    } catch (e) {
      if (ticket == _ticket && _want) _fail(_asFailure(e));
      return;
    }
    if (ticket != _ticket || !_want || !_loaded) return;
    if (!granted) {
      _fail(const AppFailure(
          FailureKind.unknown, 'Another app is using the sound right now. Try again in a moment.'));
      return;
    }
    try {
      await _engine.play();
    } catch (e) {
      if (ticket == _ticket) _onEngineError(e);
    }
  }

  void _fail(AppFailure f) {
    _ticket++;
    _want = _pending = _loaded = _buffering = false;
    _failure = f;
    unawaited(_quietly(_engine.pause()));
    _saveSpot();
    _emit();
  }

  void _onEngineError(Object e) {
    if (!_loaded || _disposed) return;
    final failure = _asFailure(e);
    if (!_want) {
      // Nobody is listening: open it again when play is pressed.
      _loaded = false;
      _source = null;
    } else {
      unawaited(_overcome(failure));
    }
  }

  AppFailure _asFailure(Object e) {
    if (e is AppFailure) return e;
    if (e is TimeoutException) {
      return AppFailure(
          FailureKind.offline, 'The song is taking too long to load. Check your connection and try again.', e);
    }
    if (_source is FileSource) {
      return AppFailure(
          FailureKind.unknown, 'This file could not be played. It may be damaged or in an unsupported format.', e);
    }
    return AppFailure(FailureKind.unknown, 'This song could not be played. Try again in a moment.', e);
  }

  @override
  Future<void> toggle() => _want ? pause() : play();

  Future<void> play() async {
    _resumeAfterPause = false;
    if (_current == null || _want) return;
    if (_failure != null) return retry();
    if (_ended) return next();
    _want = true;
    _stuckFor = Duration.zero;
    if (!_loaded && !_pending) return _open(reuse: _source);
    _emit();
    if (_loaded) await _playLoaded();
  }

  Future<void> pause() async {
    _resumeAfterPause = false;
    if (!_want) return;
    _want = false;
    _saveSpot();
    _emit();
    await _quietly(_engine.pause());
  }

  @override
  Future<void> retry() async {
    if (_failure == null || _current == null) return;
    _want = true;
    _source = null;
    _current!.forget();
    await _open();
  }

  @override
  Future<void> seek(Duration to) async {
    if (_current == null) return;
    final end = _duration.value;
    if (to < Duration.zero) to = Duration.zero;
    if (end > Duration.zero && to > end) to = end;
    _ended = false;
    _setPosition(to);
    _saveSpot();
    if (_loaded) await _seekEngine(to);
  }

  Future<void> _seekEngine(Duration to) async {
    _seeks++;
    await _quietly(_engine.seek(to).timeout(const Duration(seconds: 10)));
    _seeks--;
  }

  // ---- Engine events --------------------------------------------------------

  void _onPhase(EnginePhase phase) {
    if (!_loaded || _disposed) return;
    if (phase == EnginePhase.completed) return _onCompleted();
    if (_remote && phase == (_want ? EnginePhase.idle : EnginePhase.ready)) return _onRemoteToggle();
    final buffering = phase == EnginePhase.buffering;
    if (buffering == _buffering) return;
    _buffering = buffering;
    _emit();
  }

  /// Paused or resumed with the other player's own buttons. It has already happened, so the engine
  /// is not told.
  void _onRemoteToggle() {
    _want = !_want;
    if (_want) {
      _pausedThere?.cancel();
      _pausedThere = null;
    } else if (_left != null) {
      return _goOnAlone();
    } else if (_ahead != null) {
      _pausedThere = Timer(_moment, () => _pausedThere = null);
    }
    _buffering = false;
    _stuckFor = Duration.zero;
    if (!_want) _saveSpot();
    _emit();
  }

  void _onEngineDuration(Duration d) {
    final entry = _current;
    if (!_loaded || _disposed || entry == null || d <= Duration.zero || d == _engineDuration) return;
    _engineDuration = _duration.value = d;
    final t = entry.track;
    if (t.duration == Duration.zero) {
      entry.track = Track.fromJson({...t.toJson(), 'ms': d.inMilliseconds});
      _onDuration?.call(t, d);
      _saveQueueSoon();
      _emit();
    }
  }

  void _onTick() {
    if (_seeks > 0) return;
    final now = _engine.position;
    final step = now - _lastPosition;
    _lastPosition = now;
    _position.value = now;
    if (now > _furthest) _furthest = now;

    if (step == Duration.zero) {
      // Another player reports trouble and the end itself. An advert, for one, does not move the song along.
      if (_remote) return;
      _stuckFor += _tick;
      if (_stuckFor >= _stallLimit) {
        _stuckFor = Duration.zero;
        final end = _engineDuration;
        // Some files never report their end.
        if (end != null && end - now < const Duration(milliseconds: 1500)) return _onCompleted();
        _onEngineError(_stalled);
      }
      return;
    }
    _stuckFor = Duration.zero;
    _skippedOne = _maySkip = false; // it plays
    // Larger steps are seeks settling, not listening.
    if (step > Duration.zero && step <= const Duration(seconds: 5)) _listened += step;
    if (_listened >= _recentAfter) _countRecent();
    _sinceSave += _tick;
    if (_sinceSave >= _saveEvery) _saveSpot();
  }

  void _countRecent() {
    if (_counted) return;
    _counted = true;
    unawaited(_quietly(_library.addRecent(_current!.track)));
  }

  void _onCompleted() {
    final end = _engineDuration;
    final at = _furthest;
    final length = end ?? at;
    if (_want && length < _recentAfter) _countRecent();

    if (_want && _loop == LoopMode.one) {
      final source = _source;
      _resetTrack(Duration.zero);
      unawaited(_open(reuse: source));
      return;
    }
    if (_want) {
      // Whoever is asked what comes next sees it at its end.
      _setPosition(length);
      if (_goOn() case final going?) return unawaited(going);
    }
    _ticket++;
    _want = _loaded = _buffering = false;
    _ended = true;
    _setPosition(length);
    unawaited(_quietly(_engine.pause()));
    _saveSpot();
    _emit();
  }

  /// On to what follows this song when nobody presses anything; null when nothing does. [passing] is set when the
  /// song itself cannot play, so that it does not follow itself.
  Future<void>? _goOn({bool passing = false}) {
    if (_index + 1 < _queue.length) return _start(_index + 1, maySkip: true);
    if (_loop == LoopMode.one) return null;
    final around = _loop == LoopMode.all;
    return _goOnward(around: around) ?? (around && !(passing && _queue.length == 1) ? _start(0, maySkip: true) : null);
  }

  /// On to the songs that take the place of this queue, or null when there are none.
  Future<void>? _goOnward({required bool around}) {
    final on = _onward?.call(around: around);
    if (on == null || on.tracks.isEmpty) return null;
    _coming = (onward: on, queue: {..._queue});
    return on.wait == null ? _change() : _changeAfter(on.wait!);
  }

  /// Pausing or choosing something else meanwhile counts.
  Future<void> _changeAfter(Future<void> wait) async {
    final ticket = ++_ticket;
    void go() {
      if (ticket == _ticket && !_disposed) unawaited(_change());
    }

    _pending = true;
    _loaded = _buffering = _ended = false;
    _failure = null;
    _patience?.cancel();
    _patience = Timer(_waitLimit, go);
    unawaited(_quietly(_engine.pause()));
    _emit();
    await _quietly(wait);
    go();
  }

  Future<void> _change() async {
    final (:onward, :queue) = _coming!;
    // Songs queued during the wait are not lost.
    final entries = [for (final t in onward.tracks) _Entry(t), ..._original.where((e) => !queue.contains(e))];
    _fill(entries, _shuffle ? _random.nextInt(onward.tracks.length) : 0, onward.label);
    if (_want) return _start(_index, maySkip: true);
    _park(_index);
    _saveSpot();
    _emit();
  }

  void _onFocus(FocusEvent e) {
    if (_remote) return;
    switch (e) {
      case FocusEvent.duckBegin:
        _duck = 0.3;
        unawaited(_quietly(_engine.setVolume(_volume * _duck)));
      case FocusEvent.duckEnd:
        _endDuck();
      case FocusEvent.pauseBegin:
        _endDuck(); // no duckEnd follows once the interruption grows into a pause
        if (_want) {
          unawaited(pause());
          _resumeAfterPause = true;
        }
      case FocusEvent.pauseEnd:
        if (_resumeAfterPause) unawaited(play());
      case FocusEvent.lost:
        _endDuck();
        unawaited(pause());
    }
  }

  void _endDuck() {
    if (_duck == 1) return;
    _duck = 1;
    unawaited(_quietly(_engine.setVolume(_volume)));
  }

  // ---- Volume and sleep -----------------------------------------------------

  static double _cleanVolume(double v) => v.isNaN ? 1 : v.clamp(0, 1).toDouble();

  @override
  Future<void> setVolume(double v) async {
    _volume = _cleanVolume(v);
    _emit();
    _volumeSave?.cancel();
    _volumeSave = Timer(const Duration(milliseconds: 400), _saveVolume);
    await _quietly(_engine.setVolume(_volume * _duck));
  }

  void _saveVolume() {
    _volumeSave?.cancel();
    _volumeSave = null;
    unawaited(_quietly(_library.setSetting('volume', _volume)));
  }

  @override
  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (d == null || d <= Duration.zero) {
      _sleep.value = null;
      return;
    }
    _sleep.value = d;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // timer.tick also counts seconds missed while the device was busy.
      final left = d - Duration(seconds: timer.tick);
      if (left > Duration.zero) {
        _sleep.value = left;
        return;
      }
      setSleepTimer(null);
      unawaited(pause());
    });
  }

  // ---- Remembering ----------------------------------------------------------

  void _saveQueueSoon() {
    _queueSave ??= Timer(const Duration(milliseconds: 500), _saveQueue);
  }

  void _saveQueue() {
    _queueSave?.cancel();
    _queueSave = null;
    // Very long queues are saved as a window around the current track.
    final from = max(0, min(_index - 50, _queue.length - _maxSaved));
    final kept = _queue.skip(from).take(_maxSaved).toList();
    final places = {for (final (i, e) in kept.indexed) e: i};
    final json = jsonEncode({
      'tracks': [for (final e in kept) e.track.toJson()],
      if (_shuffle) 'order': [for (final e in _original) ?places[e]],
      'added': [for (final e in _added) ?places[e]],
      'loop': _loop.name,
      'shuffle': _shuffle,
      'label': ?_label,
      'index': _index - from,
    });
    unawaited(_quietly(_library.setSetting(queueKey, json)));
    // The spot refers to a place in the saved window, so both are written together.
    _saveSpot(from);
  }

  int _savedFrom = 0;

  void _saveSpot([int? from]) {
    _savedFrom = from ?? _savedFrom;
    if (_index < _savedFrom || _index >= _savedFrom + _maxSaved) _saveQueueSoon();
    _sinceSave = Duration.zero;
    final json = jsonEncode({
      'index': _index - _savedFrom,
      'id': _current?.track.id,
      'ms': _ended ? 0 : _position.value.inMilliseconds,
    });
    unawaited(_quietly(_library.setSetting(spotKey, json)));
  }

  void _restore() {
    try {
      final saved = _library.setting<String>(queueKey, '');
      if (saved.isEmpty) return;
      final j = jsonDecode(saved) as Map<String, Object?>;
      final tracks = [for (final t in j['tracks']! as List) Track.fromJson((t as Map).cast<String, Object?>())];
      // Earlier versions had more services. Without their songs the saved places no longer count.
      final queue = [for (final t in tracks) if (t.isKnown) _Entry(t)], whole = queue.length == tracks.length;
      final loop = LoopMode.values.byName(j['loop']! as String);
      final shuffle = j['shuffle']! as bool;
      final order = shuffle && whole ? (j['order']! as List).cast<int>() : [for (var i = 0; i < queue.length; i++) i];
      if (order.toSet().length != queue.length) return;
      final original = [for (final i in order) queue[i]];
      final label = j['label'] as String?;
      var index = whole ? (j['index']! as num).toInt() : 0;
      if (queue.isNotEmpty && (index < 0 || index >= queue.length)) index = 0;

      var at = Duration.zero;
      final savedSpot = _library.setting<String>(spotKey, '');
      if (savedSpot.isNotEmpty) {
        final spot = jsonDecode(savedSpot) as Map<String, Object?>;
        final i = (spot['index']! as num).toInt();
        if (i >= 0 && i < queue.length && queue[i].track.id == spot['id']) {
          index = i;
          at = Duration(milliseconds: max(0, (spot['ms']! as num).toInt()));
        }
      }
      if (j['added'] case final List<Object?> added when whole) {
        for (final i in added.whereType<int>()) {
          if (i >= 0 && i < queue.length) queue[i].added = true;
        }
      }
      _loop = loop;
      _shuffle = shuffle;
      if (queue.isEmpty) return;
      _queue = queue;
      _original = original;
      _label = label;
      _park(index, at: at);
    } catch (e) {
      // A damaged note about the last session is not worth stopping for.
      debugPrint('Last queue could not be restored: $e');
    }
  }

  static Future<void> _quietly(Future<Object?> work) async {
    try {
      await work;
    } catch (e) {
      debugPrint('Player: $e');
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    if (_volumeSave != null) _saveVolume();
    if (_queueSave != null) {
      _saveQueue();
    } else if (_current != null) {
      _saveSpot();
    }
    _disposed = true;
    _ticket++;
    _want = _loaded = _pending = false;
    for (final t in [_ticker, _sleepTimer, _volumeSave, _queueSave, _patience, _pausedThere, _left]) {
      t?.cancel();
    }
    _life.dispose();
    if (_ahead != null) _library.removeListener(_onPicture);
    _ahead?.close();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    await _quietly(_engine.dispose());
    await _quietly(_focus.dispose());
    _state.dispose();
    _position.dispose();
    _duration.dispose();
    _sleep.dispose();
  }
}
