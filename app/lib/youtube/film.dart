/// The silent video of a downloaded song, as this system plays it.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'web_view.dart' show WebFilm;

abstract interface class Film {
  /// Completes when it can be shown.
  Future<void> open(String path);

  /// Tells it where the song is, several times a second. It catches up when it is not there.
  Future<void> follow(Duration at, {required bool plays});
  Widget build();
  Future<void> close();
}

/// Windows has a web view that plays such videos, but no player that Flutter's own package knows.
Film systemFilm() => Platform.isWindows ? WebFilm() : PlayerFilm();

class PlayerFilm implements Film {
  VideoPlayerController? _video;
  final _sinceMoved = Stopwatch();

  /// Less than this between lips and voice is hardly seen, and moving the picture would be.
  static const _apart = Duration(milliseconds: 250);

  @override
  Future<void> open(String path) async {
    // It must not take the sound away from the song.
    final video = _video = VideoPlayerController.file(File(path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    await video.setVolume(0);
    await video.initialize();
  }

  @override
  Future<void> follow(Duration at, {required bool plays}) async {
    final video = _video!, there = at < video.value.duration;
    final shown = await video.position ?? Duration.zero;
    // A jump takes a moment to settle, and is not made again before.
    if (there && (at - shown).abs() > _apart && (!_sinceMoved.isRunning || _sinceMoved.elapsed > const Duration(milliseconds: 1500))) {
      _sinceMoved
        ..reset()
        ..start();
      await video.seekTo(at);
    }
    final go = plays && there;
    if (go != video.value.isPlaying) await (go ? video.play() : video.pause());
  }

  @override
  Widget build() => Center(child: AspectRatio(aspectRatio: _video!.value.aspectRatio, child: VideoPlayer(_video!)));

  @override
  Future<void> close() async => _video?.dispose();
}
