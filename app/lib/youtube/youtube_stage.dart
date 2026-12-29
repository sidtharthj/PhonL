/// YouTube's own embedded player, which the app plays its songs with. Its picture is shown only when the user wants it;
/// the sound goes on without it, also while the app is hidden.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../audio/engine.dart';

abstract class YouTubeStage {
  /// Plays tracks whose source is 'youtube'.
  AudioEngine get engine;

  /// True while a YouTube song is loaded and there is a picture that can be shown.
  ValueListenable<bool> get active;

  /// True when the system lets nothing play before the user has pressed play on the picture itself.
  ValueListenable<bool> get wantsPress;

  /// The player itself. Mount it once, out of sight when its picture is not shown.
  Widget build(BuildContext context);

  /// Forgets everything YouTube has stored in this app.
  Future<void> signOut();
}
