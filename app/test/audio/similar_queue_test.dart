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
  var own = <Track>[], here = <Track>{};

  void check(String name, void Function(FakeAsync time) body) => test(name, () => fakeAsync((time) {
        music = Radio();
        player = FakePlayer();
        own = [];
        here = {};
        similar = SimilarQueue(player, music, own: () => own, isHere: (t) => here.contains(t), now: () => DateTime(2026).add(time.elapsed));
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
    time.elapse(const Duration(seconds: 20));
    expect(music.asked, hasLength(2), reason: 'whichever song it is');
    expect(similar.troubleOf(player.state.value), contains('turning requests'), reason: 'the user is told why nothing follows');
    player.playAll([t(30)], label: 'My tape');
    expect(similar.troubleOf(player.state.value), isNull, reason: 'a tape has nothing to do with it');
    similar.play(t(20));
    music.answer = (_) async => [t(21)];
    time.elapse(const Duration(seconds: 15));
    expect((ids(), similar.trouble.value), ('20 21', null));
  });

  check('after each refusal in a row it waits longer, and an answer starts that over', (time) {
    music.answer = (_) => Future.error(const AppFailure(FailureKind.blocked, 'No.'));
    similar.play(t(1));
    time.flushMicrotasks();
    final at = <int>[];
    for (var s = 1; s <= 900; s++) {
      final before = music.asked.length;
      time.elapse(const Duration(seconds: 1));
      if (music.asked.length > before) at.add(s);
    }
    expect(at, [31, 92, 213, 514, 815], reason: '30 seconds, then 1, 2 and 5 minutes');
    music.answer = (_) async => [t(2)];
    time.elapse(const Duration(minutes: 6));
    expect(ids(), '1 2');
    music.answer = (_) => Future.error(const AppFailure(FailureKind.blocked, 'No.'));
    similar.play(t(50));
    time.elapse(const Duration(minutes: 1, seconds: 1));
    final asked = music.asked.length;
    time.elapse(const Duration(seconds: 31));
    expect(music.asked.length, asked + 1);
  });

  check('a song that ends while YouTube refuses is followed all the same, but it is not asked for ever', (time) {
    music.answer = (_) => Future.error(const AppFailure(FailureKind.blocked, 'No.'));
    similar.play(t(1));
    time.flushMicrotasks();
    player.finish();
    time.flushMicrotasks();
    expect(player.state.value.ended, isTrue);
    music.answer = (_) async => [t(2), t(3), t(4)];
    time.elapse(const Duration(seconds: 32));
    expect((player.state.value.current, player.state.value.status), (t(2), PlayerStatus.playing));

    music.answer = (_) => Future.error(const AppFailure(FailureKind.blocked, 'No.'));
    similar.play(t(20));
    player.finish();
    time.elapse(const Duration(hours: 1));
    final asked = music.asked.length;
    time.elapse(const Duration(hours: 1));
    expect(music.asked.length, asked);
  });

  Track by(int n, String title, String artist, [int seconds = 200]) => song(n, title, artist, seconds);
  final numb = by(1, 'Numb', 'Linkin Park'), faint = by(2, 'Faint', 'Linkin Park - Topic'), crawling = by(3, 'Linkin Park - Crawling', 'riot wav');
  final piano = by(4, 'Evening piano', 'Quiet Hands'), bring = by(5, 'Bring Me To Life', 'EvanescenceVEVO');

  check('two similar ones of the user\'s own, then new ones, and nothing that does not go with them', (time) {
    own = [piano, faint, numb, crawling];
    music.answer = (_) async => [by(10, 'New Divide', 'Linkin Park'), by(11, 'Faint (Official Video)', 'Linkin Park'), by(12, 'Duality', 'Slipknot')];
    similar.play(numb);
    time.flushMicrotasks();
    expect(ids(), '1 2 3 10 12', reason: 'not the piano, not the same song again, and not Faint twice');
  });

  check('never more than two of them in a row, and the closest first', (time) {
    own = [bring, for (var i = 20; i < 25; i++) by(i, 'Song $i', 'Linkin Park', 100 + i * 30)];
    music.answer = (_) async => [by(10, 'Going Under', 'Evanescence', 90), by(11, 'Duality', 'Slipknot'), by(12, 'Chop Suey', 'System')];
    similar.play(numb);
    time.flushMicrotasks();
    expect(ids(), '1 20 21 10 22 23 11 24 5 12');
  });

  check('while YouTube refuses, only those by the same artist go on, two at a time', (time) {
    own = [piano, bring, faint, crawling, by(6, 'Papercut', 'Linkin Park')];
    music.answer = (_) => Future.error(const AppFailure(FailureKind.blocked, 'No.'));
    similar.play(numb);
    time.flushMicrotasks();
    expect(ids(), '1 2 3');
    player.jumpTo(1);
    time.flushMicrotasks();
    expect(ids(), '1 2 3 6');
    music.answer = (_) async => [by(12, 'Duality', 'Slipknot'), by(13, 'Down', 'Slipknot', 100), by(14, 'Up', 'Slipknot', 400)];
    time.elapse(const Duration(seconds: 32));
    expect(ids(), '1 2 3 6 12 13 14', reason: 'new ones first, as the last two were the user\'s own');
  });

  check('without a connection only what is on this device follows', (time) {
    own = [faint, crawling];
    here = {crawling};
    music.answer = (_) => Future.error(const AppFailure(FailureKind.offline, 'No.'));
    similar.play(numb);
    time.flushMicrotasks();
    expect(ids(), '1 3');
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
