/// The system's web view, holding YouTube's pages. The only file that knows which package draws it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_android/webview_all_android.dart';
import 'package:webview_all_windows/webview_all_windows.dart';

import '../core/models.dart';
import '../data/app_folder.dart';
import 'film.dart';
import 'player_page.dart';

/// What the player needs from a web view. Tests replace it with a fake.
abstract interface class PlayerWeb {
  Future<void> run(String script);
  Widget build();
  Future<void> close();
}

typedef OpenPlayerWeb = Future<PlayerWeb> Function(void Function(Map<String, Object?> event) onEvent);

Future<Directory> _profile() async => Directory(p.join((await appFolder()).path, 'web'));

/// Lies beside the browser's folder once the user has signed out.
File _forgetNote(Directory profile) => File('${profile.path}.forget');

/// Signing out clears cookies and websites' data, but not the list of visited pages or what was typed
/// into forms. The browser holds those files open, so its whole folder goes before the next start.
@visibleForTesting
Future<void> dropForgottenProfile(Directory profile) async {
  final note = _forgetNote(profile), old = Directory('${profile.path}.old');
  try {
    if (await old.exists()) await old.delete(recursive: true);
    if (!await note.exists()) return;
    // All of it or, when something still uses it, nothing until next time.
    if (await profile.exists()) await profile.rename(old.path);
    if (await old.exists()) await old.delete(recursive: true);
    await note.delete();
  } on FileSystemException catch (e) {
    debugPrint('The old browser data could not be removed yet: $e');
  }
}

Future<void>? _dropped;

Future<void> _prepare() async {
  if (!Platform.isWindows) return;
  if (await WindowsWebViewController.getWebViewVersion() == null) {
    throw const AppFailure(FailureKind.unavailable,
        'YouTube needs Microsoft Edge WebView2, which this computer does not have. Install it from Microsoft, then try again.');
  }
  final profile = await _profile();
  await (_dropped ??= dropForgottenProfile(profile));
  await WindowsWebViewController.ensureEnvironment(
    userDataPath: profile.path,
    // Songs are started with the wheel, which the page cannot tell from starting by itself.
    additionalArguments: '--autoplay-policy=no-user-gesture-required',
  );
}

Future<WebViewController> _newView([
  PlatformWebViewControllerCreationParams params = const PlatformWebViewControllerCreationParams(
      mediaPlaybackPolicy: WebViewMediaPlaybackPolicy.allowWithoutUserGesture),
]) async {
  await _prepare();
  final view = WebViewController.fromPlatformCreationParams(params);
  try {
    await view.setJavaScriptMode(JavaScriptMode.unrestricted);
    // YouTube's player does not need the camera or the microphone. Left alone, some systems ask the user.
    await view.platform.setOnPlatformPermissionRequest((r) => r.deny().ignore());
    // On the Mac nothing is downloaded unless the app takes care of it.
    if (!Platform.isMacOS) {
      await view.setDownloadDelegate(
          WebViewDownloadDelegate(onDownloadRequest: (_) => const WebViewDownloadDecision.cancel()));
    }
    if (view.platform case final AndroidWebViewController android) {
      await android.setAllowFileAccess(false);
      await android.setAllowContentAccess(false);
      await android.setGeolocationEnabled(false);
      await android.setMixedContentMode(MixedContentMode.neverAllow);
    }
    return view;
  } catch (_) {
    view.platform.closeWebViewSession().ignore();
    rethrow;
  }
}

/// Any site, because adverts lead anywhere, but only a safe connection. Never another app's own scheme.
@visibleForTesting
bool mayOpenOutside(Uri? url) =>
    url != null && url.isScheme('https') && url.host.isNotEmpty && url.userInfo.isEmpty;

final _sinceOpened = Stopwatch();

/// At most one a second, so that no page can fill the screen with windows.
void _openOutside(Uri? url) {
  if (!mayOpenOutside(url) || _sinceOpened.isRunning && _sinceOpened.elapsed < const Duration(seconds: 1)) return;
  _sinceOpened
    ..reset()
    ..start();
  launchUrl(url!, mode: LaunchMode.externalApplication).ignore();
}

/// Windows the user asked for open in their own browser. Those a page opens by itself do not.
Future<void> _newWindow(WebViewNewWindowRequest<WebViewController> r) async {
  final url = r.url;
  await r.reject();
  if (r.isUserGesture ?? true) _openOutside(url);
}

/// What the page around the player said, or null when it was somebody else or makes no sense. On Android
/// the frames inside it, YouTube's and those of its adverts, can speak here too.
@visibleForTesting
Map<String, Object?>? playerEvent(JavaScriptMessage m) {
  if (m.isMainFrame == false || m.message.length > 1000) return null;
  try {
    final said = jsonDecode(m.message);
    return said is Map<String, Object?> ? said : null;
  } on FormatException {
    return null;
  }
}

class SystemPlayerWeb implements PlayerWeb {
  SystemPlayerWeb._(this._view);
  final WebViewController _view;

  static Future<PlayerWeb> open(void Function(Map<String, Object?> event) onEvent) async {
    final view = await _newView();
    try {
      await view.setBackgroundColor(const Color(0xFF000000));
      // YouTube's player is a frame in our page. Android keeps its cookies from it unless told otherwise.
      if (view.platform case final AndroidWebViewController android) {
        await AndroidWebViewCookieManager(const PlatformWebViewCookieManagerCreationParams())
            .setAcceptThirdPartyCookies(android, true);
      }
      await view.addJavaScriptChannel('Host', onMessageReceived: (m) {
        if (playerEvent(m) case final said?) onEvent(said);
      });
      await view.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (r) {
          if (!r.isMainFrame || r.url == youTubeAppPage || r.url == 'about:blank') {
            return NavigationDecision.navigate;
          }
          _openOutside(Uri.tryParse(r.url));
          return NavigationDecision.prevent;
        },
      ));
      // The YouTube logo, titles and adverts lead to the user's own browser.
      await view.setNewWindowDelegate(_newWindow);
      await view.setOnProcessFailed((_) => onEvent(const {'e': 'crash'}));
      if (Platform.isWindows) {
        // WebView2 gives a page loaded as text no address, so ours is answered at its address instead.
        await view.setRequestDelegate(WebViewRequestDelegate(
          urlPatterns: const ['$youTubeAppPage*'],
          onRequest: (_) => WebViewRequestDecision.respond(WebViewResourceResponse.bytes(
              utf8.encode(youTubePlayerPage), mimeType: 'text/html', headers: const {'Content-Type': 'text/html; charset=utf-8'})),
        ));
        await view.loadRequest(Uri.parse(youTubeAppPage));
      } else {
        await view.loadHtmlString(youTubePlayerPage, baseUrl: youTubeAppPage);
      }
      return SystemPlayerWeb._(view);
    } catch (_) {
      view.platform.closeWebViewSession().ignore();
      rethrow;
    }
  }

  @override
  Future<void> run(String script) => _view.runJavaScript(script);
  @override
  Widget build() => WebViewWidget(controller: _view);
  @override
  Future<void> close() => _view.platform.closeWebViewSession();
}

/// A downloaded video, opened by itself. The browser wraps it in a page of its own making.
class WebFilm implements Film {
  WebViewController? _view;

  @override
  Future<void> open(String path) async {
    final view = _view = await _newView(), there = Completer<void>();
    await view.setBackgroundColor(const Color(0xFF000000));
    await view.setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) => there.isCompleted ? null : there.complete(),
      onWebResourceError: (e) => there.isCompleted ? null : there.completeError(StateError(e.description)),
    ));
    await view.loadFile(path);
    await there.future.timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> follow(Duration at, {required bool plays}) async => _view?.runJavaScript('''
(() => {
  const v = document.querySelector('video'), at = ${at.inMilliseconds / 1000}, plays = $plays;
  if (!v) return;
  v.muted = true; v.controls = false; v.loop = false;
  v.style.cssText = 'position:fixed;inset:0;width:100%;height:100%;max-width:none;max-height:none;object-fit:contain;pointer-events:none';
  if (v.readyState < 1) return;
  if (!v.seeking && at < v.duration && Math.abs(v.currentTime - at) > 0.25) v.currentTime = at;
  if (plays && at < v.duration) { if (v.paused) v.play().catch(() => {}); } else if (!v.paused) v.pause();
})()''');

  @override
  Widget build() => WebViewWidget(controller: _view!);

  /// The widget lets go of it first.
  @override
  Future<void> close() async {
    final view = _view;
    _view = null;
    if (view != null) await Future(view.platform.closeWebViewSession);
  }
}

/// Throws [AppFailure] when what YouTube stored may still be there.
Future<void> forgetWebsites() async {
  await _prepare();
  if (Platform.isWindows) await _forgetNote(await _profile()).create();
  checkForgotten(await WebViewDataManager().clearAllWebsiteData());
}

@visibleForTesting
void checkForgotten(WebViewDataClearingResult result) {
  if (result.clearedDataTypes.contains(WebViewDataType.cookies)) return;
  throw AppFailure(FailureKind.storage,
      'What YouTube stored in this app could not be removed. Close PhonL, open it again and try once more.',
      result.failures);
}
