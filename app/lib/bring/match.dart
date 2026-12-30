/// Telling which of YouTube's answers is the song that was wanted.
library;

import 'dart:math' as math;

import '../core/models.dart';
import 'wanted.dart';

/// What was found for one song.
class Match {
  const Match({this.track, this.sure = false, this.others = const []});

  /// Null when nothing looked like the song.
  final Track? track;

  /// False when the user had better look at it.
  final bool sure;

  /// Everything there was to choose from, the likeliest first.
  final List<Track> others;
}

/// What to type into the search for [song].
String searchWords(WantedSong song) {
  final artists = _artists(song.artist).take(2).join(' ');
  final words = '$artists ${_plain(song.title)}'.trim();
  return words.length <= 150 ? words : words.substring(0, 150).trim();
}

/// [t] as something to look for. On YouTube the title often names the artist, and the channel somebody else.
WantedSong sameSong(Track t) {
  final artist = t.artist == 'Unknown artist' ? '' : t.artist;
  WantedSong as(String title, String artist) => WantedSong(title: title, artist: artist, duration: t.duration);
  final parts = RegExp(r'^(.+?)\s+[-\u2013\u2014]\s+(.+)$').firstMatch(_plain(t.title));
  if (parts == null) return as(t.title, artist);
  final left = parts[1]!, right = parts[2]!;
  if (_isBy(right, artist)) return as(left, artist);
  // 'Song - Live' names a version, not an artist.
  if (!_isBy(left, artist) && _versions(right).isNotEmpty) return as(t.title, artist);
  return as(right, left);
}

/// Who [t] is by, in a form in which the names of two songs can be compared: the channel, whoever the title names, and
/// each of several artists. Stricter than [bestMatch]: 'Queen' is not 'Queen Latifah'.
Set<String> performers(Track t) => {
      for (final by in {t.artist, sameSong(t).artist})
        for (final a in {..._artists(by), for (final a in _artists(by)) ...a.split(RegExp(r'\s+(?:&|and|x)\s+', caseSensitive: false))})
          if (_loose(_words(a).join()).replaceFirst(RegExp(r'(vevo|oficial|music|chanel|topic|tv)+$'), '') case final name
              when name.isNotEmpty && !const {'unknownartist', 'variousartists', 'various'}.contains(name))
            name,
    };

/// Picks the likeliest of [found]. Being wrong is worse than asking, so [Match.sure] takes a fitting title, the right
/// performer and, where both are known, a fitting length.
Match bestMatch(WantedSong song, List<Track> found) {
  final homes = _homes(song, found);
  final rated = [for (final (i, t) in found.indexed) (track: t, rating: _rate(song, t, homes), place: i)]
    ..sort((a, b) {
      final by = b.rating.points.compareTo(a.rating.points);
      return by != 0 ? by : a.place.compareTo(b.place);
    });
  final others = [for (final r in rated) r.track];
  final best = rated.where((r) => r.rating.possible).firstOrNull;
  return best == null
      ? Match(others: others)
      : Match(track: best.track, sure: best.rating.sure, others: [best.track, ...others.where((t) => t != best.track)]);
}

/// The answer to a search for the number of the recording. YouTube answers with something else when it does not know
/// the number, so this takes an upload by a label that fits in length and in title or artist. Null when there is none.
Match? sameRecording(WantedSong song, List<Track> found) {
  final fitting = [
    for (final t in found)
      if (t.credits != null && (_off(song, t) ?? 0) <= 4)
        if (_rate(song, t) case final r when r.versions == 0 && (r.title >= 0.75 || r.by == _By.artist)) t,
  ];
  if (fitting.isEmpty) return null;
  final best = bestMatch(song, fitting);
  return Match(track: best.track ?? fitting.first, sure: true, others: [...{?best.track, ...best.others, ...found}]);
}

/// The artist's channels, also when they are called something else than [WantedSong.artist], such as the same name in
/// another script: a label put songs there that name the artist.
Set<String> _homes(WantedSong song, List<Track> found) {
  final artists = _artists(song.artist);
  return {
    for (final t in found)
      if (t.credits case final c? when !c.many && artists.any((a) => _isBy(a, c.names))) t.artist,
  };
}

/// Whose upload it is.
enum _By {
  /// The artist's own channel, or an upload by a label that names the artist.
  artist(1.2),

  /// Somebody's, with the artist in the title. That can be the song itself as well as a cover of it.
  named(0.6),

  /// A label's, on a channel for many artists, and the names it gives are not the wanted one. Characters of a series
  /// and their voices are often named instead of the band.
  label(0.6),

  /// Nobody was asked for.
  open(0),

  /// Somebody else sings it.
  other(-0.4);

  const _By(this.points);
  final double points;
}

int? _off(WantedSong song, Track t) => song.duration > Duration.zero && t.duration > Duration.zero
    ? ((song.duration - t.duration).inMilliseconds.abs() / 1000).round()
    : null;

({double points, bool possible, bool sure, double title, _By by, int versions}) _rate(WantedSong song, Track t, [Set<String> homes = const {}]) {
  final wanted = _words(_plain(song.title)), artists = _artists(song.artist);
  final said = _Words(t.title);
  final title = said.share(wanted), by = _by(artists, t, said, homes), off = _off(song, t);

  // Another version of the song: asked for but not offered, or offered but not asked for.
  final asked = {..._versions(song.title), ..._versions(song.artist)};
  final offered = {..._versions(t.title), ..._versions(t.artist).intersection(_tellingChannels)};
  final other = offered.difference(asked).length, missing = _versions(song.title).difference(offered).length;

  // What else the title says: another song by the artist, the name of who sings it here, or a series.
  final rest = _rest(t, wanted, artists, by), more = math.min(rest, 3);

  final time = switch (off) { null => 0.0, <= 3 => 0.5, <= 10 => 0.35, <= 30 => 0.1, <= 60 => -0.2, _ => -0.7 };
  // The artist's own, of that length, only written in another script.
  final elsewhere = title < 0.5 && by == _By.artist && off != null && off <= 4 && said._wide != wanted.any(_isWide);
  final fits = title >= 0.75 && other == 0 && missing == 0;
  return (
    points: (elsewhere ? 0.5 : title) + by.points + time - 0.7 * other - 0.3 * missing - 0.1 * more,
    possible: title >= 0.5 && (by != _By.other || title == 1) && (off == null || off <= 240) ||
        // The title may be written in another script on YouTube.
        (by == _By.artist || by == _By.named) && off != null && off <= 4,
    sure: fits &&
        switch (by) {
          _By.artist => rest == 0 ? off == null || off <= 20 : off != null && off <= 3,
          _By.named => rest == 0 && off != null && off <= 3,
          _ => false,
        },
    title: title,
    by: by,
    versions: other + missing,
  );
}

_By _by(List<String> artists, Track t, _Words title, Set<String> homes) {
  if (artists.isEmpty) return _By.open;
  final credits = t.credits;
  if (homes.contains(t.artist) || artists.any((a) => _isBy(a, t.artist) || credits != null && _isBy(a, credits.names))) return _By.artist;
  if (credits != null) return credits.many ? _By.label : _By.other;
  return artists.any((a) => title.share(_words(a)) >= 0.6 || _isBy(a, t.title)) ? _By.named : _By.other;
}

/// Whether [name], of a channel or in the credits, is or holds the artist [a].
bool _isBy(String a, String name) {
  final wanted = _words(a), given = _Words(name);
  if (wanted.isEmpty) return false;
  if (given.share(wanted) == 1) return true;
  // 'MarloFinchVEVO', and 'Ho-kago Tea Time' for 'Houkago Teatime'.
  final one = _loose(wanted.join()), all = _loose(given._all);
  return one.length >= 5 && all.contains(one) || all.replaceFirst(RegExp(r'(vevo|official|music|channel|tv)+$'), '') == one;
}

/// Japanese long vowels are written in several ways.
String _loose(String s) => s.replaceAll('ou', 'o').replaceAllMapped(RegExp(r'([a-z])\1'), (m) => m[1]!);

/// How many words of the title are neither the song, nor the artist, nor packaging.
int _rest(Track t, List<String> wanted, List<String> artists, _By by) {
  final known = {
    ...wanted,
    for (final a in artists) ..._words(a),
    if (by == _By.artist) ...{..._words(t.artist), if (t.credits case final c?) ..._words(c.names)},
  };
  final joined = _loose(artists.map((a) => _words(a).join()).join(' '));
  final wide = [for (final w in known) if (_isWide(w)) w]..sort((a, b) => b.length.compareTo(a.length));
  var n = 0;
  for (var w in _words(_plain(t.title))) {
    if (known.contains(w) || _packaging.contains(w) || _marks.containsKey(w)) continue;
    if (_isWide(w)) {
      for (final k in wide) {
        w = w.replaceAll(k, '');
      }
      if (w.isEmpty) continue;
    } else if (w.length > 2 && joined.contains(_loose(w))) {
      continue;
    }
    n++;
  }
  return n;
}

const _packaging = {
  'official', 'audio', 'video', 'music', 'mv', 'pv', 'hd', 'hq', '4k', 'lyric', 'lyrics', 'visualizer', 'visualiser',
  'remaster', 'remastered', 'full', 'song', 'original', 'explicit', 'clean', 'feat', 'ft', 'and', 'the', 'a', 'by',
  'album', 'version', 'ver', 'stereo', 'mono', 'topic', 'vevo', 'フル', '歌詞', '歌詞付き', '公式', '高音質',
};

const _marks = {
  'live': 'live', 'tour': 'live', 'concert': 'live', 'karaoke': 'karaoke', 'cover': 'cover', 'covers': 'cover', 'covered': 'cover', 'coverd': 'cover',
  'tribute': 'cover', 'remix': 'remix', 'instrumental': 'instrumental', 'inst': 'instrumental', 'acapella': 'acapella',
  'acoustic': 'acoustic', 'slowed': 'slowed', 'reverb': 'slowed', 'nightcore': 'nightcore', 'sped': 'sped',
  '8d': '8d', 'reaction': 'reaction', 'tutorial': 'tutorial', 'lesson': 'tutorial', 'tabs': 'tutorial',
  'tab': 'tutorial', 'chords': 'tutorial', 'synthesia': 'tutorial', 'loop': 'loop', 'hour': 'loop', 'hours': 'loop',
  'teaser': 'teaser', 'trailer': 'teaser', 'mashup': 'mashup', 'demo': 'demo', 'bootleg': 'remix', 'midi': 'midi',
  'garageband': 'midi', '8bit': 'midi', 'pitched': 'pitched', 'amv': 'amv', 'arrange': 'arranged', 'arranged': 'arranged',
  'lofi': 'remix', 'utaite': 'cover', 'vtuber': 'cover', 'hololive': 'cover', 'nijisanji': 'cover',
};

/// Marks of more than one word, and of scripts that put no spaces between them.
const _phrases = {
  '歌ってみた': 'cover', 'うたってみた': 'cover', '弾いてみた': 'cover', '叩いてみた': 'cover', '演奏してみた': 'cover',
  '吹いてみた': 'cover', '踊ってみた': 'cover', 'カバー': 'cover', 'カヴァー': 'cover', '原曲': 'cover', '翻唱': 'cover',
  '커버': 'cover', 'made famous by': 'cover', 'originally performed': 'cover', 'in the style of': 'cover',
  'as performed by': 'cover', 'カラオケ': 'karaoke', '노래방': 'karaoke', '伴奏': 'karaoke', 'off vocal': 'instrumental',
  'without vocal': 'instrumental', 'オルゴール': 'midi', 'music box': 'midi', 'アレンジ': 'arranged', 'ライブ': 'live',
  'ライヴ': 'live', 'ツアー': 'live', 'コンサート': 'live', 'the first take': 'live', '楽譜': 'tutorial', 'コード譜': 'tutorial', '作業用': 'loop', '耐久': 'loop',
  '時間ループ': 'loop', 'short ver': 'short', 'tv size': 'short', 'tvサイズ': 'short', 'bass boosted': 'boosted',
};

/// Marks that also count in the name of a channel. A 'Live Lounge' there says little.
const _tellingChannels = {'cover', 'karaoke', 'nightcore', 'tutorial', 'instrumental'};

Set<String> _versions(String title) {
  final low = title.toLowerCase();
  return {
    for (final w in _words(title)) ?_marks[w],
    for (final e in _phrases.entries) if (low.contains(e.key)) e.value,
  };
}

/// Without what is only packaging: '(feat. Someone)', ' - Remastered 2011', '[Official Video]'.
String _plain(String title) {
  final bare = title
      .replaceAll(RegExp(r'[(\[](?:feat|ft|featuring|with|from)\b[^)\]]*[)\]]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'[(\[][^)\]]*(?:official|lyrics?|audio|video|visuali[sz]er|remaster(?:ed)?|\bhd\b|\bhq\b)[^)\]]*[)\]]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s[-\u2013]\s[^-\u2013]*\b(?:remaster(?:ed)?|mono|stereo|single version|album version)\b.*$', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return bare.isEmpty ? title : bare;
}

List<String> _artists(String artist) => [
      for (final a in artist.split(RegExp(r'\s*[,;]\s*|\s+(?:feat\.?|ft\.?|featuring)\s+', caseSensitive: false)))
        if (a.trim().isNotEmpty) a.trim(),
    ];

final _word = RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true);

bool _isWide(String w) => w.codeUnitAt(0) > 0x2e80;

List<String> _words(String s) => [
      for (final m in _word.allMatches(_fold(s.toLowerCase().replaceAll(RegExp("['\u2019`]"), '').replaceAll('&', ' and '))))
        m[0]!,
    ];

class _Words {
  _Words(String text) : _set = _words(text).toSet() {
    _all = _set.join();
  }
  final Set<String> _set;
  late final String _all;
  bool get _wide => _set.any(_isWide);

  /// How much of [words] is in here. Scripts without spaces give one long word, which is looked for inside.
  double share(List<String> words) => words.isEmpty
      ? 0
      : words.where((w) => _set.contains(w) || _isWide(w) && _all.contains(w)).length / words.length;
}

const _plainLetters = {
  'àáâãäåāăą': 'a', 'çćč': 'c', 'ďđ': 'd', 'èéêëēęě': 'e', 'ğ': 'g', 'ìíîïīı': 'i', 'ł': 'l', 'ñńň': 'n',
  'òóôõöøōő': 'o', 'ŕř': 'r', 'śšş': 's', 'ťţ': 't', 'ùúûüūůű': 'u', 'ýÿ': 'y', 'žźż': 'z', 'æ': 'ae', 'œ': 'oe', 'ß': 'ss',
};
final _folds = {
  for (final e in _plainLetters.entries)
    for (final c in e.key.split('')) c: e.value,
};

/// Accents are often left out, or written as marks of their own.
String _fold(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x300 && r <= 0x36f) continue;
    final c = String.fromCharCode(r);
    out.write(_folds[c] ?? c);
  }
  return '$out';
}
