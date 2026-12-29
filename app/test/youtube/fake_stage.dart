import 'package:flutter/widgets.dart';
import 'package:phonl/audio/engine.dart';
import 'package:phonl/youtube/youtube_stage.dart';

/// Shows a plain red picture.
class FakeStage implements YouTubeStage {
  @override
  final ValueNotifier<bool> active = ValueNotifier(true);
  @override
  final ValueNotifier<bool> wantsPress = ValueNotifier(false);
  int signedOut = 0;
  @override
  AudioEngine get engine => throw UnimplementedError();
  @override
  Widget build(BuildContext context) => const ColoredBox(key: ValueKey('picture'), color: Color(0xFF8A2020));
  @override
  Future<void> signOut() async => signedOut++;
}
