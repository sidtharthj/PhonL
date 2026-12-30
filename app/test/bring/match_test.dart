import 'package:flutter_test/flutter_test.dart';
import 'package:phonl/bring/match.dart';
import 'package:phonl/bring/other_uploads.dart';
import 'package:phonl/bring/wanted.dart';
import 'package:phonl/core/contracts.dart';
import 'package:phonl/core/models.dart';

int _n = 0;
Track t(String title, String artist, int seconds, {LabelCredits? credits}) =>
    Track(id: 'youtube:${++_n}', title: title, artist: artist, duration: Duration(seconds: seconds), credits: credits);
WantedSong w(String title, [String artist = '', int seconds = 0]) =>
    WantedSong(title: title, artist: artist, duration: Duration(seconds: seconds));

void main() {
  test('who a song is by, for comparing two of them', () {
    bool same(String title, String artist, String title2, String artist2) {
      Track t(String title, String artist) => Track(id: 'youtube:x', title: title, artist: artist, duration: Duration.zero);
      return performers(t(title, artist)).intersection(performers(t(title2, artist2))).isNotEmpty;
    }

    expect(same('Numb', 'Linkin Park', 'Faint', 'LinkinParkVEVO'), isTrue);
    expect(same('Numb', 'Linkin Park', 'Linkin Park - Crawling', 'riot wav'), isTrue);
    expect(same('Numb', 'Linkin Park', 'Numb / Encore', 'JAY-Z, Linkin Park'), isTrue);
    expect(same('Heavy', 'Linkin Park & Kiiara', 'Gold', 'Kiiara'), isTrue);
    expect(same('Bohemian Rhapsody', 'Queen', 'U.N.I.T.Y.', 'Queen Latifah'), isFalse);
    expect(same('A', 'Unknown artist', 'B', 'Unknown artist'), isFalse);
    expect(same('夜の電車', '青い窓', '別の歌', '青い窓'), isTrue);
    expect(same('Numb', 'Linkin Park', 'Evening piano', 'Quiet Hands'), isFalse);
  });

  test('the words for the search leave out what is only packaging', () {
    expect(searchWords(w('Last bus home (feat. Oona Vale) - Remastered 2011', 'Marlo Finch, Oona Vale, Dee')),
        'Marlo Finch Oona Vale Last bus home');
    expect(searchWords(w('Low tide [Official Video]')), 'Low tide');
    expect(searchWords(w('Paper kites - Live at the harbour', 'Oona Vale')), 'Oona Vale Paper kites - Live at the harbour');
    expect(searchWords(w('(feat. Nobody)')), '(feat. Nobody)');
    expect(searchWords(w('x' * 500, 'y')).length, 150);
  });

  test('the right length and version win over the order of the answers', () {
    final song = w('Last bus home', 'Marlo Finch', 222);
    final right = t('Marlo Finch - Last Bus Home (Official Audio)', 'Marlo Finch', 223);
    final m = bestMatch(song, [
      t('Last bus home (Live)', 'Marlo Finch', 224),
      t('Last bus home cover', 'Somebody', 222),
      t('Last bus home 1 hour loop', 'Loops', 3600),
      right,
    ]);
    expect(m.track, right);
    expect(m.sure, isTrue);
    expect(m.others.first, right);
    expect(m.others.length, 4);
  });

  test('a live version is right when it was asked for', () {
    final live = t('Last bus home (Live)', 'Marlo Finch', 260);
    final m = bestMatch(w('Last bus home - Live', 'Marlo Finch', 259), [t('Last bus home', 'Marlo Finch', 222), live]);
    expect(m.track, live);
    expect(m.sure, isTrue);
  });

  test('a tour is a live version too', () {
    final song = w('Last bus home', 'Marlo Finch', 222);
    for (final title in ['Last bus home (Dome Tour 2026)', 'Last bus home in concert', 'Last bus home ドームツアー']) {
      expect(bestMatch(song, [t(title, 'Marlo Finch', 222)]).sure, isFalse, reason: title);
      expect(bestMatch(song, [t(title, 'Marlo Finch', 222), t('Last bus home', 'Marlo Finch', 240)]).track!.title, 'Last bus home', reason: title);
    }
    expect(bestMatch(w('Tour de France', 'Marlo Finch', 222), [t('Tour de France', 'Marlo Finch', 222)]).sure, isTrue);
  });

  test('doubt is shown: another version, another length, or no artist', () {
    final song = w('Last bus home', 'Marlo Finch', 222);
    expect(bestMatch(song, [t('Last bus home (Remix)', 'Marlo Finch', 222)]).sure, isFalse);
    expect(bestMatch(song, [t('Last bus home', 'Marlo Finch', 290)]).sure, isFalse);
    expect(bestMatch(w('Last bus home'), [t('Last bus home', 'Marlo Finch', 222)]).sure, isFalse);
    expect(bestMatch(w('Last bus home'), [t('Last bus home', 'Marlo Finch', 222)]).track, isNotNull);
  });

  test('something else is not taken, but can still be chosen', () {
    final m = bestMatch(w('Last bus home', 'Marlo Finch', 222), [t('Cooking rice', 'Kitchen', 600)]);
    expect(m.track, isNull);
    expect(m.others.length, 1);
    expect(bestMatch(w('Home', 'Marlo Finch', 222), const []).track, isNull);
    // The same title by somebody else entirely, much longer.
    expect(bestMatch(w('Home', 'Marlo Finch', 222), [t('Home', 'Other', 1000)]).track, isNull);
  });

  test('accents, other scripts and other spellings', () {
    expect(bestMatch(w('Señorita café', 'Beyoncé'), [t('Beyonce - Senorita Cafe', 'BeyoncéVEVO', 200)]).sure, isTrue);
    expect(bestMatch(w("Don't stop", 'A & B'), [t('A and B - Dont Stop', 'A and B', 200)]).sure, isTrue);
    expect(bestMatch(w('夜の電車', '青い窓', 198), [t('青い窓「夜の電車」MV', '青い窓', 199)]).sure, isTrue);
    expect(bestMatch(w('Тихий двор', 'Лес и поле', 214), [t('Лес и поле - Тихий двор', 'Лес', 214)]).sure, isTrue);
    // Written in Latin letters on YouTube: the artist and the length speak for it, but someone should look.
    final other = bestMatch(w('夜の電車', 'Aoi Mado', 198), [t('Yoru no densha', 'Aoi Mado', 198)]);
    expect(other.track, isNotNull);
    expect(other.sure, isFalse);
  });

  // What YouTube really answered.
  const voices = '平沢唯(CV:豊崎愛生) · 秋山澪(CV:日笠陽子) · 桜高軽音部 · 田井中 ...';
  final lazy = t('Don\'t say "lazy"', '平沢唯(CV:豊崎愛生), 秋山澪(CV:日笠陽子)', 264, credits: (names: voices, many: true));
  final covers = [
    t('[AZKi] - Don\'t say "lazy" / Ho-kago Tea Time', "Ryuji's Holo Music ch.", 259),
    t('[Nekomata Okayu] - Don\'t say "lazy" / Ho-kago Tea Time', "Ryuji's Holo Music ch.", 263),
    t('【歌ってみた】Don\'t say ”lazy”／放課後ティータイム（Covered by 岡田奈々）', '岡田奈々', 264),
    t('Don\'t say "lazy"', 'Shoko Nakagawa OFFICIAL YouTube CHANNEL', 264,
        credits: (names: 'Shoko Nakagawa Don\'t say "lazy"', many: false)),
    t('Don\'t say “lazy” (原曲歌手:桜高軽音部)', '歌っちゃ王', 264, credits: (names: '歌っちゃ王 Don\'t ...', many: false)),
    t('Don\'t say "lazy" (off vocal)', 'Release', 264, credits: (names: voices, many: true)),
    t('Don\'t say "lazy" / 放課後ティータイム - Bass Cover【原曲ボーカル入り】', 'BSD_MV', 264),
    t('【カラオケ音源】Don\'t say "lazy" / 桜高軽音部【けいおん！】', "Ryo's Music Lab.", 264),
  ];

  test('a cover that names the band is not taken for the band', () {
    for (final artist in ['桜高軽音部', '放課後ティータイム', 'Ho-kago Tea Time', 'Houkago Tea Time']) {
      for (final title in ['Don\'t say "lazy"', 'Please Don\'t Say You Are Lazy']) {
        for (final seconds in [0, 262]) {
          final m = bestMatch(w(title, artist, seconds), [...covers, lazy]);
          expect(m.track, lazy, reason: '$title, $artist, $seconds');
        }
      }
      for (final c in covers) {
        expect(bestMatch(w('Don\'t say "lazy"', artist, 264), [c]).sure, isFalse, reason: '${c.title}, $artist');
      }
    }
    expect(bestMatch(w('Don\'t say "lazy"', '桜高軽音部', 264), [...covers, lazy]).sure, isTrue);
  });

  test('a cover is right when it was asked for', () {
    final m = bestMatch(w('Don\'t say "lazy"', 'Shoko Nakagawa', 261), [lazy, ...covers]);
    expect((m.track, m.sure), (covers[3], true));
  });

  test('the channel of the artist wins over uploads by others', () {
    final own = t('YOASOBI「アイドル」 Official Music Video', 'YOASOBI and Echoes', 226);
    final m = bestMatch(w('アイドル', 'YOASOBI', 213), [t('YOASOBI - Idol「アイドル」Lyrics Video [Kan/Rom/Eng]', 'mimanimi', 214), own]);
    expect((m.track, m.sure), (own, true));
  });

  test('a channel with another name is known by the credits of the label', () {
    final video = t('いきものがかり 『ブルーバード』Music Video', 'いきものがかり Official YouTube Channel', 217);
    final other = t('(Vietsub - Romaji - Kanji) Bluebird (ブルーバード) - Ikimono Gakari', 'Sharpie Origin', 217);
    final label = t('Blue Bird (2021 Remastered)', 'いきものがかり Official YouTube Channel', 218,
        credits: (names: 'Ikimonogakari BAKU', many: false));
    final song = w('ブルーバード', 'Ikimonogakari', 218);
    final m = bestMatch(song, [other, label, video]);
    expect((m.track, m.sure), (video, true));
    // Written in another script it is still likelier than somebody's upload, but someone should look.
    final n = bestMatch(song, [other, label]);
    expect((n.track, n.sure), (label, false));
  });

  test('another song of the artist is not sure for having the words in it', () {
    final song = w('Home', 'Marlo Finch', 200);
    final m = bestMatch(song, [t('The long way home', 'Marlo Finch', 212), t('Home', 'Marlo Finch', 209)]);
    expect((m.track!.title, m.sure), ('Home', true));
    expect(bestMatch(song, [t('The long way home', 'Marlo Finch', 212)]).sure, isFalse);
  });

  test('the number of the recording brings the very one, or nothing', () {
    const song = WantedSong(title: 'Creep', artist: 'Radiohead', duration: Duration(seconds: 238), isrc: 'GBAYE9200070');
    final right = t('Creep', 'Radiohead', 239, credits: (names: 'Radiohead Creep', many: false));
    final m = sameRecording(song, [t('Creep', 'Radiohead', 238), right]);
    expect((m!.track, m.sure, m.others.length), (right, true, 2));
    for (final wrong in [
      t('Creep', 'Radiohead', 238), // no label's
      t('Never Gonna Give You Up', 'Rick Astley', 238, credits: (names: 'Rick Astley Whenever', many: false)),
      t('Creep (Acoustic)', 'Radiohead', 238, credits: (names: 'Radiohead Creep EP', many: false)),
      t('Creep', 'Radiohead', 259, credits: (names: 'Radiohead Creep', many: false)),
    ]) {
      expect(sameRecording(song, [wrong]), isNull, reason: wrong.title);
    }
    expect((isrcOf('gb-aye-92-00070'), isrcOf('x'), isrcOf(null)), ('GBAYE9200070', null, null));
  });

  group('another upload of the same song', () {
    void same(String title, String channel, (String, String) wanted) {
      final s = sameSong(t(title, channel, 222));
      expect((s.title, s.artist, s.duration.inSeconds), (wanted.$1, wanted.$2, 222), reason: title);
    }

    test('the title tells song and artist apart, whoever put it there', () {
      same('Last bus home', 'Marlo Finch', ('Last bus home', 'Marlo Finch'));
      same('Marlo Finch - Last bus home (Official Video)', 'Marlo Finch', ('Last bus home', 'Marlo Finch'));
      same('Marlo Finch - Last bus home', 'Good Songs 4U', ('Last bus home', 'Marlo Finch'));
      same('Last bus home - Marlo Finch', 'Marlo Finch', ('Last bus home', 'Marlo Finch'));
      same('Last bus home - Live', 'Marlo Finch', ('Last bus home - Live', 'Marlo Finch'));
      same('Last bus home', 'Unknown artist', ('Last bus home', ''));
    });

    test('only a sure one counts, never the song itself or one that was tried, and one search is enough', () async {
      final own = t('Marlo Finch - Last bus home (Official Video)', 'Marlo Finch', 222);
      final cover = t('Last bus home (cover)', 'Somebody', 222), live = t('Last bus home (Live)', 'Marlo Finch', 230);
      final one = t('Last bus home', 'Marlo Finch', 222), two = t('Marlo Finch - Last bus home (Lyrics)', 'Words', 223);
      final music = _Music([cover, own, live, one, two]), others = OtherUploads(music);
      final first = await others.of(own, {own.id});
      expect(first, one);
      expect(await others.of(own, {own.id, one.id}), two);
      expect(await others.of(own, {own.id, one.id, two.id}), isNull);
      expect(music.asked, ['Marlo Finch Last bus home']);
    });
  });
}

class _Music implements MusicSource {
  _Music(this.answer);
  final List<Track> answer;
  final asked = <String>[];
  @override
  Future<List<Track>> search(String query, {int limit = 25}) async {
    asked.add(query);
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
