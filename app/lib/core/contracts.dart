/// Interfaces between layers. Implementations live in source/, data/ and audio/.
library;

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Finds songs on YouTube. Throws [AppFailure] only.
abstract interface class MusicSource {
  Future<List<Track>> search(String query, {int limit = 25});

  /// Like [search], but among the songs of artists and their labels only: neither videos nor what others made of them.
  Future<List<Track>> recordings(String query, {int limit = 15});

  /// Whether a pasted link belongs to this source. Asks nobody.
  bool ownsLink(Uri uri);

  /// Accepts a song or playlist link; badLink otherwise.
  Future<({String title, List<Track> tracks})> openLink(String link);

  /// One video by its id, without its length.
  Future<Track> video(String id);

  /// Songs that go well after [seed], some of them by the same artist, without [seed] itself.
  Future<List<Track>> related(Track seed);

  void close();
}

/// On-device library. Notifies on every change; getters are synchronous.
abstract interface class Library implements Listenable {
  List<Track> get liked; // newest first
  bool isLiked(String trackId);
  Future<void> toggleLike(Track t);

  List<Track> get recent; // newest first, unique, at most 200
  Future<void> addRecent(Track t);

  List<Mixtape> get mixtapes; // newest first
  Mixtape? mixtape(String id);

  /// With [songs], they go over both sides, see [Mixtape.halves].
  Future<Mixtape> createMixtape({required String title, int labelColor = 0, String note = '', List<Track> sideA = const [], List<Track> sideB = const []});

  /// Adds the tape or replaces the one with the same id. The same song twice on a side is refused with [FailureKind.storage].
  Future<void> saveMixtape(Mixtape m);
  Future<void> deleteMixtape(String id);

  /// Adds to the end of that side. Returns false and changes nothing when the song is already there.
  Future<bool> addToMixtape(String id, TapeSide side, Track t);

  /// Compact text code holding the whole tape, and its reverse (saves as a new tape).
  String shareCode(Mixtape m);
  Future<Mixtape> importShareCode(String code);

  /// The user's own audio files, referenced in place and never modified or deleted.
  List<Track> get files;
  Future<int> addFiles(List<String> paths); // returns how many were added
  Future<void> removeFile(String trackId); // forgets the entry only

  /// The path of one of [files], when it is still there.
  String? localPath(String trackId);

  /// Settings: 'searches' (String), 'skin' (int), 'pixelArt' (bool), 'volume' (double), the names of the LevelParts
  /// (int), 'haptics' (bool, only read: the switch for the vibration up to 2.9.0), 'updateLook' (bool), 'updateTold' (String).
  T setting<T extends Object>(String key, T fallback);
  Future<void> setSetting(String key, Object value);

  /// A playlist whose songs are still being looked for, so that this can go on another day. On this device only.
  Map<String, Object?>? get bringing;
  Future<void> keepBringing(Map<String, Object?>? list);

  /// Likes, recent, mixtapes and settings as JSON. Audio files are not included.
  String exportBackup();

  /// Merges; never deletes existing items. Validates everything before writing anything. Returns how
  /// many songs were left out because they come from a service this app no longer has.
  Future<int> importBackup(String json);
}

enum PlayerStatus { idle, loading, playing, paused, failed }

enum LoopMode { off, all, one }

@immutable
class PlayerSnapshot {
  const PlayerSnapshot({
    this.queue = const [],
    this.index = -1,
    this.status = PlayerStatus.idle,
    this.loop = LoopMode.off,
    this.shuffle = false,
    this.volume = 1,
    this.sourceLabel,
    this.failure,
    this.ended = false,
    this.onDevice = false,
    this.standIn,
  });
  final List<Track> queue;
  final int index;
  final PlayerStatus status;
  final LoopMode loop;
  final bool shuffle;
  final double volume;

  /// Where the queue came from, for example a tape name and side.
  final String? sourceLabel;
  final AppFailure? failure;

  /// Stopped by itself after the last song.
  final bool ended;

  /// The current song plays from a file here, which a downloaded YouTube song does as well.
  final bool onDevice;

  /// The upload that is heard instead of the current song's own, which YouTube does not play here.
  final Track? standIn;
  Track? get current => index >= 0 && index < queue.length ? queue[index] : null;

  /// The current song needs YouTube's own player, with its picture in view.
  bool get inYouTube => !onDevice && (current?.isYouTube ?? false);
}

/// What plays after the queue: these songs instead of it, once [wait] is over. Repeat and shuffle stay as they are.
typedef Onward = ({List<Track> tracks, String? label, Future<void>? wait});

/// Playback: YouTube songs in YouTube's own player, downloaded ones and the user's files directly.
/// A failed track sets status failed with a message; it must never skip in an endless loop.
abstract interface class Player {
  ValueListenable<PlayerSnapshot> get state;
  ValueListenable<Duration> get position;
  ValueListenable<Duration> get duration;

  Future<void> playAll(List<Track> tracks, {int start = 0, String? label});
  /// Comes after the songs the user has already added, and before the rest of the queue.
  Future<void> addToQueue(Track t);
  Future<void> playNext(Track t);

  /// More of what the queue is made of, after everything else.
  Future<void> addToEnd(List<Track> tracks);
  Future<void> removeAt(int index);
  Future<void> jumpTo(int index);
  Future<void> toggle();
  Future<void> next();

  /// Restarts the track when more than 3 seconds in, otherwise goes back one.
  Future<void> previous();
  Future<void> seek(Duration to);
  Future<void> setVolume(double v);
  Future<void> setLoop(LoopMode m);
  Future<void> setShuffle(bool on);

  /// Asked when the last song of the queue is over, and when [next] is used on it. [around] is set when the queue
  /// would start again from the first song. Null leaves it to the player: around again, or an end.
  set onward(Onward? Function({required bool around})? ask);

  /// Stops playback after the given time; null cancels.
  void setSleepTimer(Duration? d);
  ValueListenable<Duration?> get sleepRemaining;

  Future<void> retry();
  Future<void> dispose();
}
