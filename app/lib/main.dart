import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart' show getApplicationCacheDirectory;

import 'audio/device_player.dart';
import 'audio/just_audio_engine.dart';
import 'audio/media_session.dart';
import 'audio/routing_engine.dart';
import 'bring/keys.dart';
import 'bring/other_uploads.dart';
import 'data/app_folder.dart';
import 'data/downloads.dart';
import 'data/local_library.dart';
import 'data/songs_ahead.dart';
import 'desktop/desktop_window.dart';
import 'device/dithered_art.dart';
import 'screens/app.dart';
import 'screens/device_app.dart';
import 'screens/settings.dart' show appVersion;
import 'screens/system.dart';
import 'screens/update.dart';
import 'update/installers.dart';
import 'update/uninstall.dart';
import 'update/updater.dart';
import 'source/youtube_source.dart';
import 'source/yt_dlp.dart';
import 'sync/google_sync.dart';
import 'youtube/youtube_player.dart';

Future<void> main() async {
  // What went wrong can hold searches and file names, which are nobody else's business.
  if (kReleaseMode) debugPrint = (_, {wrapWidth}) {};
  WidgetsFlutterBinding.ensureInitialized();
  openDesktopWindow();
  runApp(const Root());
}

/// Builds the real parts and joins them together.
Future<App> compose() async {
  // First, because a retry after it fails must not leave a second library open on the same files.
  final engine = JustAudioEngine();
  try {
    return await _composeWith(engine);
  } catch (_) {
    unawaited(engine.dispose().catchError((Object _) {}));
    rethrow;
  }
}

/// Only the released app updates itself: a build made from the code would be replaced by an older one.
Updater? _updater() {
  final installer = systemInstaller();
  return installer == null || !kReleaseMode
      ? null
      : Updater(current: Version.parse(appVersion)!, installer: installer, folder: updateFolder);
}

Future<App> _composeWith(JustAudioEngine engine) async {
  final support = await appFolder();
  final lib = await LocalLibrary.open(dir: Directory(p.join(support.path, 'library')));
  final music = YouTubeSource(), others = OtherUploads(music);
  final tool = systemYtDlp(() async => Directory(p.join((await appFolder()).path, 'tools')));
  // The first song need not wait for it then. Without a connection the first song asks again.
  tool?.prepare().ignore();
  bool better() => lib.setting(betterSound, false);
  // Android clears its folder for this when space runs out. On Windows it goes with the app.
  final cache = Platform.isAndroid ? await getApplicationCacheDirectory() : support;
  final ahead = tool == null
      ? null
      : SongsAhead(dir: Directory(p.join(cache.path, 'ahead')), fetcher: YtDlpFetcher(tool, better: better), better: better);
  final downloads = ahead == null ? null : await _downloads(Directory(p.join(support.path, 'downloads')), ahead, others.of);
  final youtube = YouTubePlayer();
  unawaited(_forgetAccount(lib, youtube));
  final player = DevicePlayer(
    library: lib,
    engine: RoutingEngine(engine, {'youtube': youtube.engine}),
    focus: await openSoundFocus(),
    onDuration: (t, d) => unawaited(lib.updateFileDuration(t.id, d)),
    downloaded: downloads?.pathOf,
    another: others.of,
    ahead: ahead,
    wantsPicture: () => lib.setting(showVideo, false),
  );
  final sync = googleSync(lib, Directory(p.join(support.path, 'sync')));
  unawaited(sync?.start());
  unawaited(attachMediaSession(player, cover: downloads?.coverOf));
  return App(
    library: lib,
    music: music,
    downloads: downloads,
    player: player,
    system: const DeviceSystem(),
    art: ArtStore(kept: downloads?.coverOf),
    youtube: youtube,
    updates: _updater(),
    remover: kReleaseMode ? systemRemover() : null,
    accounts: listAccounts(),
    sync: sync,
  );
}

/// Up to 2.8 YouTube's own player could be signed in. Now nothing shows that or ends it, so it ends here, once.
Future<void> _forgetAccount(LocalLibrary lib, YouTubePlayer youtube) async {
  final key = 'account.${defaultTargetPlatform.name}';
  if (!lib.setting(key, false)) return;
  try {
    await youtube.signOut();
    await lib.setSetting(key, false);
  } catch (e) {
    debugPrint('The old sign-in is still there, until the next start: $e');
  }
}

/// Without them everything else still works, so trouble here must not keep the app from starting.
Future<Downloads?> _downloads(Directory dir, SongFetcher fetcher, AnotherUpload another) async {
  try {
    return await Downloads.open(dir: dir, fetcher: fetcher, another: another, cover: ArtStore.fetch);
  } catch (e) {
    debugPrint('Downloads are not available: $e');
    return null;
  }
}

class Root extends StatefulWidget {
  const Root({super.key, this.start = compose});
  final Future<App> Function() start;
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  App? _app;
  Object? _error;
  AppLifecycleListener? _life;
  UpdateWatch? _watch;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onExitRequested: _onExit);
    _start();
  }

  /// Writes everything down before the window closes. Trouble while doing so must not keep it open.
  Future<AppExitResponse> _onExit() async {
    final app = _app;
    if (app != null) await _close(app);
    return AppExitResponse.exit;
  }

  Future<void> _close(App app) async {
    try {
      // Before the library is closed: this may still bring something in.
      if (app.sync case final GoogleSync s) await s.finish(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Sync did not finish cleanly: $e');
    }
    try {
      await app.player.dispose().timeout(const Duration(seconds: 2), onTimeout: () {});
      await app.downloads?.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      if (app.library case final LocalLibrary l) await l.close().timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('Closing did not finish cleanly: $e');
    }
  }

  @override
  void dispose() {
    _watch?.dispose();
    _life?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final app = await widget.start();
      app.close = () => _close(app);
      attachDesktop(app);
      if (!mounted) return;
      _watch = UpdateWatch(app);
      setState(() => _app = app);
    } catch (e, st) {
      debugPrint('Start-up failed: $e\n$st');
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_app case final app?) return DeviceApp(app: app);
    return StartScreen(
      key: ValueKey(_error == null),
      error: _error,
      retry: () {
        setState(() => _error = null);
        _start();
      },
    );
  }
}
