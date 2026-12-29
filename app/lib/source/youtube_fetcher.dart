/// Brings the sound of a YouTube song onto this device.
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/models.dart';
import '../data/codec.dart' show isYouTubeId;
import '../data/downloads.dart';
import 'youtube_source.dart';

/// Through youtube_explode_dart as published, with [YouTubeGuard] under it: when YouTube refuses, that is the answer.
class YouTubeFetcher implements SongFetcher {
  YouTubeFetcher({http.Client? client}) : _client = client ?? http.Client();

  static const _findLimit = Duration(seconds: 45), _quietLimit = Duration(seconds: 30);

  final http.Client _client;

  @override
  Future<void> fetch(String videoId, File to,
      {required void Function(double done) onProgress, required bool Function() stopped}) async {
    if (!isYouTubeId(videoId)) throw const AppFailure(FailureKind.unavailable, 'This song could not be found.');
    final guard = YouTubeGuard(_client, media: true);
    final yt = YoutubeExplode(httpClient: YoutubeHttpClient(guard));
    RandomAccessFile? file;
    try {
      final streams = yt.videos.streams;
      final sound = bestSound((await streams.getManifest(videoId).timeout(_findLimit)).audioOnly);
      if (sound == null) {
        throw const AppFailure(FailureKind.unavailable, 'YouTube does not offer this song in a form this app can keep.');
      }
      if (stopped()) return;
      file = await to.open(mode: FileMode.writeOnly);
      final total = sound.size.totalBytes;
      var got = 0;
      await for (final part in streams.get(sound).timeout(_quietLimit)) {
        if (stopped()) return;
        got += part.length;
        if (got > total) break;
        await file.writeFrom(part);
        onProgress(got / total);
      }
      if (got != total) throw const AppFailure(FailureKind.offline, 'The download broke off. Try again in a moment.');
    } on FileSystemException catch (e) {
      throw AppFailure(FailureKind.storage, 'The song could not be saved. Check that this device has free space.', e);
    } catch (e) {
      throw guard.refusal ?? youTubeTrouble(e);
    } finally {
      yt.close();
      await file?.close();
    }
  }
}

/// The best sound that Windows, Android and the Mac all play: AAC in an MP4 file, in the song's own language.
AudioOnlyStreamInfo? bestSound(Iterable<AudioOnlyStreamInfo> all) {
  final fit = [
    for (final s in all)
      if (s.codec.type == 'audio' && s.container == StreamContainer.mp4 && s.audioCodec.startsWith('mp4a')) s,
  ];
  final own = [for (final s in fit) if (s.audioTrack?.audioIsDefault ?? true) s];
  return (own.isEmpty ? fit : own).sortByBitrate().firstOrNull;
}
