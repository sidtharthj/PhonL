/// The video of a downloaded song. It is silent: the sound comes from the song's own file, and the picture follows it.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/contracts.dart';
import 'film.dart';

class FilePicture extends StatefulWidget {
  const FilePicture({super.key, required this.path, required this.player, this.film = systemFilm});
  final String path;
  final Player player;
  final Film Function() film;
  @override
  State<FilePicture> createState() => _FilePictureState();
}

class _FilePictureState extends State<FilePicture> {
  Film? _film;
  bool _ready = false, _busy = false;

  void _listen(Player p) {
    p.state.addListener(_follow);
    p.position.addListener(_follow);
  }

  void _leave(Player p) {
    p.state.removeListener(_follow);
    p.position.removeListener(_follow);
  }

  @override
  void initState() {
    super.initState();
    _listen(widget.player);
    unawaited(_open());
  }

  @override
  void didUpdateWidget(FilePicture old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      _leave(old.player);
      _listen(widget.player);
    }
    if (old.path != widget.path) unawaited(_open());
  }

  Future<void> _open() async {
    final old = _film, film = _film = widget.film();
    _ready = false;
    _close(old);
    try {
      await film.open(widget.path);
    } catch (e) {
      // The song plays all the same, over black.
      debugPrint('Video: $e');
      return;
    }
    if (!mounted || film != _film) return;
    setState(() => _ready = true);
    unawaited(_follow());
  }

  Future<void> _follow() async {
    final film = _film;
    if (film == null || !_ready || _busy) return;
    _busy = true;
    try {
      await film.follow(widget.player.position.value, plays: widget.player.state.value.status == PlayerStatus.playing);
    } catch (e) {
      debugPrint('Video: $e');
    } finally {
      _busy = false;
    }
  }

  void _close(Film? film) => film?.close().catchError((Object e) => debugPrint('Video: $e'));

  @override
  void dispose() {
    _leave(widget.player);
    _close(_film);
    _film = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: const Color(0xFF000000), child: _ready ? _film!.build() : const SizedBox.expand());
}
