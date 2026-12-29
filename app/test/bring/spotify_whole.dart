/// The whole way of a playlist from Spotify, over real connections to a Spotify of our own: the browser, the way back,
/// the pages of a list, and the mixtape at the end. Run by spotify_lists_test.dart, as only one of the two can have Spotify's port at a time.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/bring/doorway.dart';
import 'package:phonl/bring/finder.dart';
import 'package:phonl/bring/spotify_lists.dart';
import 'package:phonl/bring/wanted.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';

import 'fake_spotify.dart';

/// Has every song but one.
class _Music implements MusicSource {
  @override
  Future<List<Track>> search(String query, {int limit = 25}) async => [
        for (final (i, (title, artist)) in const [
          ('Song number 0', 'Marlo Finch'),
          ('Song number 1', 'Marlo Finch'),
          ('Two of us', 'Marlo Finch, Oona Vale'),
        ].indexed)
          if (query.contains(title)) Track(id: 'youtube:$i', title: title, artist: artist, duration: const Duration(seconds: 200)),
      ];

  @override
  Future<List<Track>> recordings(String query, {int limit = 15}) async => const [];

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

void wholeWay() {
  late FakeSpotify spotify;
  late List<Duration> waits;
  late DateTime now;
  late List<SpotifyLists> made;

  setUp(() async {
    spotify = await FakeSpotify.open();
    waits = [];
    made = [];
    now = DateTime(2026, 12, 27);
  });
  tearDown(() async {
    for (final s in made) {
      s.close();
    }
    await spotify.close();
  });

  SpotifyLists make({String clientId = FakeSpotify.clientId, Duration patience = const Duration(seconds: 20), Doorway Function()? doorway, Future<bool> Function(Uri)? browser}) {
    final s = SpotifyLists(
      clientId: clientId,
      accounts: spotify.accounts,
      api: spotify.api,
      doorway: doorway ?? LoopbackDoorway.new,
      openBrowser: browser ?? pretendBrowser,
      patience: patience,
      now: () => now,
      wait: (d) async => waits.add(d),
    );
    made.add(s);
    return s;
  }

  Matcher fails(FailureKind kind, String words) => throwsA(isA<AppFailure>()
      .having((f) => f.kind, 'kind', kind)
      .having((f) => f.message, 'message', contains(words))
      .having((f) => '$f ${f.cause}', 'text', isNot(contains('pass'))));

  Map<String, Object?> numbered(int i) => spotifySong('Song number $i', 'Marlo Finch', 200);

  test('from the browser to a mixtape', () async {
    spotify
      ..liked.addAll([spotifySong('Low tide', 'Sable Coast', 200, isrc: 'GBAYE9200070')])
      ..playlists.addAll([
        SpotifyList('road', 'Road trip', [
          numbered(0),
          spotifySong('Two of us', 'Marlo Finch & Oona Vale', 200),
          spotifySong('A talk', 'Somebody', 1800, type: 'episode'),
          spotifySong('From my own disk', 'Me', 200, local: true),
          null,
          spotifySong('Nowhere', 'Nobody', 200),
          numbered(1),
        ]),
        SpotifyList('ours', 'Ours', [numbered(5)], owner: 'jo', shared: ['mina']),
        SpotifyList('theirs', 'Followed', [numbered(6)], owner: 'jo'),
        SpotifyList('closed', 'Shared by others', [numbered(7)], owner: 'jo', shared: ['kim']),
      ]);
    final s = make(), shown = <SignInTask>[];
    expect(await s.signIn(shown.add), isTrue);
    expect(shown.single.page.port, spotify.accounts.port);

    final lists = await s.lists();
    expect([for (final l in lists) (l.title, l.count)], [('Liked on Spotify', null), ('Road trip', 7), ('Ours', 1)]);
    final liked = (await s.songs(lists[0])).songs.single;
    expect((liked.title, liked.isrc), ('Low tide', 'GBAYE9200070'));
    expect((await s.songs(lists[2])).songs.single.title, 'Song number 5');
    final wanted = await s.songs(lists[1]);
    expect((wanted.title, wanted.songs.length, wanted.leftOut), ('Road trip', 4, 3));
    expect(wanted.songs[1].artist, 'Marlo Finch, Oona Vale');

    const quick = Duration(milliseconds: 1);
    final music = _Music(), finder = SongFinder(wanted, music, paces: (search: quick, video: quick, official: quick)), over = Completer<void>();
    finder
      ..addListener(() => finder.finished && !over.isCompleted ? over.complete() : null)
      ..start();
    await over.future.timeout(const Duration(seconds: 10));
    expect(finder.trouble, isNull);
    expect(finder.where(SongState.missing), [2]);
    expect(finder.songs, hasLength(3));
    expect(finder.songs.first.title, contains('Song number 0'));
    expect(finder.songs.last.title, contains('Song number 1'));
    finder.dispose();
    expect(spotify.faults, isEmpty);
  });

  test('a long playlist arrives whole and in order', () async {
    spotify.playlists.add(SpotifyList('long', 'Long', [for (var i = 0; i < 437; i++) numbered(i)]));
    for (var i = 0; i < 120; i++) {
      spotify.playlists.add(SpotifyList('p$i', 'List $i', const []));
    }
    final s = make();
    await s.signIn((_) {});
    final lists = await s.lists(), heard = <int>[];
    expect(lists, hasLength(122));
    final got = await s.songs(lists[1], progress: heard.add);
    expect([for (final x in got.songs) x.title], [for (var i = 0; i < 437; i++) 'Song number $i']);
    expect(heard.last, 437);
    expect((await s.songs(lists.last)).songs, isEmpty);
    expect(spotify.faults, isEmpty);
  });

  test('the way back works on another port, and for the address of the phone', () async {
    final taken = await HttpServer.bind(InternetAddress.loopbackIPv4, 8934).then<HttpServer?>((s) => s, onError: (Object _) => null);
    expect(await make().signIn((_) {}), isTrue);
    await taken?.close(force: true);
    final phone = _Phone();
    expect(await make(doorway: () => phone, browser: (p) => pretendBrowser(p, follow: phone.opened)).signIn((_) {}), isTrue);
    expect(spotify.faults, isEmpty);
  });

  test('a refusal, and a second try that works', () async {
    spotify.agrees = false;
    final s = make();
    expect(await s.signIn((_) {}), isFalse);
    expect(s.signedIn, isFalse);
    spotify.agrees = true;
    expect(await s.signIn((_) {}), isTrue);
    expect(spotify.faults, isEmpty);
  });

  test('a wrong key or address stays on Spotify\'s page, and the app does not wait for ever', () async {
    const soon = Duration(milliseconds: 300);
    await expectLater(make(clientId: 'other', patience: soon).signIn((_) {}), fails(FailureKind.needsVerification, 'not finished in time'));
    spotify.registered.clear();
    await expectLater(make(patience: soon).signIn((_) {}), fails(FailureKind.needsVerification, 'not finished in time'));
    expect(spotify.faults, ['INVALID_CLIENT: Invalid client', 'INVALID_CLIENT: Invalid redirect URI']);
  });

  test('accounts Spotify does not let in are told why', () async {
    spotify.user = 'kim';
    final s = make();
    await s.signIn((_) {});
    await expectLater(s.lists(), fails(FailureKind.blocked, 'added by hand'));
    spotify
      ..user = 'mina'
      ..ownerHasPremium = false;
    await s.signIn((_) {});
    await expectLater(s.lists(), fails(FailureKind.blocked, 'Premium'));
  });

  test('a break in the middle of a list is waited out, a used up allowance is not', () async {
    spotify.playlists.add(SpotifyList('long', 'Long', [for (var i = 0; i < 120; i++) numbered(i)]));
    final s = make();
    await s.signIn((_) {});
    final list = (await s.lists()).last;
    final got = await s.songs(list, progress: (n) => n == 50 ? spotify.busy = 2 : null);
    expect(got.songs, hasLength(120));
    expect(waits, [const Duration(seconds: 1), const Duration(seconds: 1)]);
    spotify
      ..usedUp = true
      ..restFor = 5
      ..asked.clear();
    await expectLater(s.songs(list), fails(FailureKind.rateLimited, 'try again'));
    expect(spotify.asked, hasLength(1), reason: 'Spotify says not to ask again by itself');
  });

  test('a sign-in that ends in the middle asks for another one', () async {
    spotify.playlists.add(SpotifyList('long', 'Long', [for (var i = 0; i < 120; i++) numbered(i)]));
    final s = make();
    await s.signIn((_) {});
    final list = (await s.lists()).last;
    await expectLater(s.songs(list, progress: (n) => n == 50 ? spotify.endPasses() : null), fails(FailureKind.needsVerification, 'sign in again'));
    expect(s.signedIn, isFalse);
    await s.signIn((_) {});
    expect((await s.songs(list)).songs, hasLength(120));
    now = now.add(const Duration(hours: 1));
    await expectLater(s.lists(), fails(FailureKind.needsVerification, 'sign in again'));
  });
}

/// The system of a phone, which opens the app again.
class _Phone implements Doorway {
  final _in = StreamController<Uri>();
  Future<bool> opened(Uri uri) async {
    _in.add(uri);
    return true;
  }

  @override
  Future<Uri> open() async => Uri.parse(spotifyAndroidAddress);
  @override
  Future<Uri> arrival(bool Function(Uri uri) expected) => _in.stream.firstWhere(expected);
  @override
  Future<void> close() async => unawaited(_in.close());
}
