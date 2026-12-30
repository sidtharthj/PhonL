// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/audio/similar_queue.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';

import '../ui/fakes.dart' show FakeMusic, FakePlayer, song;

Track t(int n) => song(n, 'Song $n', 'Band $n', 200);

class Radio extends FakeMusic {
  final asked = <Track>[];
  Future<List<Track>> Function(Track seed) answer = (seed) async => const [];
  @override
  Future<List<Track>> related(Track seed) {
    asked.add(seed);
    return answer(seed);
  }
}

void main() {
  late Radio music;
  late FakePlayer player;
  late SimilarQueue similar;

  void check(String name, void Function(FakeAsync time) body) => test(name, () => fakeAsync((time) {
        music = Radio();
        player = FakePlayer();
        similar = SimilarQueue(player, music, now: () => DateTime(2026).add(time.elapsed));
        body(time);
        similar.dispose();
        expect(time.pendingTimers, isEmpty);
      }));

  String ids() => [for (final x in player.state.value.queue) x.nativeId].join(' ');

  check('a song plays at once, others follow, and more come before they run out', (time) {
    final first = Completer<List<Track>>();
    music.answer = (_) => first.future;
    similar.play(t(1));
    time.flushMicrotasks();
    expect((ids(), player.state.value.status, similar.asking.value), ('1', PlayerStatus.playing, true));
    first.complete([t(2), t(1), t(3), t(4), t(5)]);
    time.flushMicrotasks();
    expect((ids(), similar.asking.value, music.asked.length), ('1 2 3 4 5', false, 1));

    music.answer = (seed) async => [t(3), t(6), t(7), t(8), t(9)];
    player.jumpTo(1);
    time.flushMicrotasks();
    expect(music.asked, hasLength(1));
    player.jumpTo(2);
    time.flushMicrotasks();
    expect((music.asked.last, ids()), (t(5), '1 2 3 4 5 6 7 8 9'));
  });

  check('an answer that comes after something else was chosen is dropped', (time) {
    final late = Completer<List<Track>>();
    music.answer = (seed) => seed == t(1) ? late.future : Future.value([t(21), t(22), t(23)]);
    similar.play(t(1));
    similar.play(t(20));
    time.flushMicrotasks();
    late.complete([t(2), t(3)]);
    time.flushMicrotasks();
    expect((ids(), similar.asking.value), ('20 21 22 23', false));
    player.playAll([t(30)], label: 'My tape');
    time.flushMicrotasks();
    expect((ids(), music.asked.length), ('30', 2));
  });

  check('when the song is over before the answer comes, the music goes on with it', (time) {
    final late = Completer<List<Track>>();
    music.answer = (_) => late.future;
    similar.play(t(1));
    player.finish();
    time.flushMicrotasks();
    expect(player.state.value.ended, isTrue);
    late.complete([t(2), t(3), t(4), t(5)]);
    time.flushMicrotasks();
    expect(player.state.value.current, t(2));
  });

  check('without a connection it is tried again by itself, and a refusal is given time', (time) {
    music.answer = (_) => Future.error(const AppFailure(FailureKind.offline, 'No.'));
    similar.play(t(1));
    time.elapse(const Duration(seconds: 5));
    player.put(volume: 0.3);
    time.flushMicrotasks();
    expect((music.asked.length, similar.asking.value), (1, false));
    expect(similar.troubleOf(player.state.value), contains('in a moment'));
    music.answer = (_) => Future.error(const AppFailure(FailureKind.rateLimited, 'Wait.'));
    time.elapse(const Duration(seconds: 30));
    expect(music.asked, hasLength(2));
    similar.play(t(20));
    time.elapse(const Duration(minutes: 4));
    expect(music.asked, hasLength(2), reason: 'whichever song it is');
    expect(similar.troubleOf(player.state.value), contains('turning requests'), reason: 'the user is told why nothing follows');
    player.playAll([t(30)], label: 'My tape');
    expect(similar.troubleOf(player.state.value), isNull, reason: 'a tape has nothing to do with it');
    similar.play(t(20));
    music.answer = (_) async => [t(21)];
    time.elapse(const Duration(minutes: 2));
    expect((ids(), similar.trouble.value), ('20 21', null));
  });

  check('files play alone, and on repeat the queue goes round', (time) {
    similar.play(song(9, 'Mine', 'Me', 100, source: 'file'));
    time.flushMicrotasks();
    expect((music.asked.length, player.state.value.sourceLabel), (0, null));
    player.put(loop: LoopMode.all);
    music.answer = (_) async => [t(2), t(3)];
    similar.play(t(1));
    time.flushMicrotasks();
    player.jumpTo(2);
    time.flushMicrotasks();
    expect((ids(), music.asked.length), ('1 2 3', 1));
  });

  test('another upload of a song is the same song', () {
    Track of(int n, String title, String artist, [int seconds = 219]) => song(n, title, artist, seconds);
    final end = of(1, 'In the End', 'Linkin Park');
    for (final same in [
      of(2, 'In The End [Official HD Music Video] - Linkin Park', 'Linkin Park'),
      of(3, 'Linkin Park - In The End (Lyrics)', 'riot wav', 217),
    ]) {
      expect((sameSong(end, same), sameSong(same, end)), (true, true), reason: same.title);
    }
    for (final other in [of(4, 'Numb', 'Linkin Park', 188), of(5, 'In the End', 'Somebody Else'), of(6, 'The End', 'The Doors', 700)]) {
      expect((sameSong(end, other), sameSong(other, end)), (false, false), reason: other.title);
    }
    expect(sameSong(of(7, '夜の電車', '青い窓'), of(8, '別の歌', '青い窓')), isFalse);
  });
}
