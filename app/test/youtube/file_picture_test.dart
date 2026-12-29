// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/youtube/file_picture.dart';
import 'package:phonl/youtube/film.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A video of 60 seconds that stands still unless told otherwise.
class FakeVideos extends VideoPlayerPlatform {
  final calls = <String>[];
  final _events = <int, StreamController<VideoEvent>>{};
  Duration at = Duration.zero;
  bool broken = false;

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mix) async => calls.add('mix $mix');
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _events.length;
    _events[id] = StreamController()
      ..add(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(seconds: 60), size: const Size(16, 9)));
    if (broken) throw StateError('no such codec');
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox(key: ValueKey('film'));
  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> setVolume(int playerId, double volume) async => calls.add('volume $volume');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    at = position;
    calls.add('to ${position.inSeconds}');
  }

  @override
  Future<Duration> getPosition(int playerId) async => at;
  @override
  Future<void> dispose(int playerId) async => calls.add('gone');
}

class FakeSong implements Player {
  @override
  final ValueNotifier<PlayerSnapshot> state = ValueNotifier(const PlayerSnapshot(status: PlayerStatus.playing));
  @override
  final ValueNotifier<Duration> position = ValueNotifier(const Duration(seconds: 20));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late FakeVideos videos;
  late FakeSong song;
  setUp(() {
    VideoPlayerPlatform.instance = videos = FakeVideos();
    song = FakeSong();
  });

  Future<void> show(WidgetTester t, {String path = 'a.mp4'}) async {
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: FilePicture(path: path, player: song, film: PlayerFilm.new)));
    await t.pump();
    await t.pump();
    await t.pump();
  }

  testWidgets('silent, it joins the song where that is, and stops with it', (t) async {
    await show(t);
    expect(find.byKey(const ValueKey('film')), findsOneWidget);
    expect(videos.calls, containsAllInOrder(['mix true', 'to 20', 'play']));
    expect(videos.calls.where((c) => c.startsWith('volume')), everyElement('volume 0.0'));
    song.state.value = const PlayerSnapshot(status: PlayerStatus.paused);
    await t.pump();
    await t.pump();
    expect(videos.calls.last, 'pause');
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(videos.calls.last, 'gone');
  });

  testWidgets('it follows a jump, but not every small difference', (t) async {
    await show(t);
    videos.calls.clear();
    song.position.value = const Duration(milliseconds: 20200);
    await t.pump();
    expect(videos.calls, isEmpty);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1600)));
    song.position.value = const Duration(seconds: 40);
    await t.pump();
    await t.pump();
    expect(videos.calls, contains('to 40'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a video that does not open leaves the song alone', (t) async {
    videos.broken = true;
    await show(t);
    expect((find.byKey(const ValueKey('film')).evaluate().length, t.takeException()), (0, null));
    await t.pumpWidget(const SizedBox());
  });
}
