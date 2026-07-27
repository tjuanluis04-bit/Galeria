import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/thumbnail_cache.dart';
import '../services/settings_service.dart';
import '../utils/file_utils.dart';

class VideoTileThumbnail extends StatefulWidget {
  final String path;
  const VideoTileThumbnail({super.key, required this.path});

  @override
  State<VideoTileThumbnail> createState() => _VideoTileThumbnailState();
}

class _VideoTileThumbnailState extends State<VideoTileThumbnail> {
  Timer? _delay;
  Future<String?>? _thumbFuture;

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant VideoTileThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _delay?.cancel();
      _thumbFuture = null;
      _scheduleLoad();
    }
  }

  /// Si ya está en caché, se pide al toque. Si no, se espera un poquito: en
  /// un scroll rápido la mayoría de las celdas se arman y se destruyen sin
  /// llegar a quedar quietas en pantalla, así que esto evita mandar a generar
  /// miniaturas de video (trabajo pesado) para celdas que ni se llegan a ver.
  void _scheduleLoad() {
    final cached = ThumbnailCache.instance.peekThumbnail(widget.path);
    if (cached != null) {
      _thumbFuture = Future.value(cached);
      return;
    }
    _delay = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() => _thumbFuture = ThumbnailCache.instance.thumbnailFor(widget.path));
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    final ss = s.toString().padLeft(2, '0');
    if (h > 0) {
      final mm = m.toString().padLeft(2, '0');
      return '$h:$mm:$ss';
    }
    return '$m:$ss';
  }

  Widget _buildBadge(BuildContext context) {
    final mode = SettingsService.instance.videoIndicator;
    if (mode == VideoIndicator.off) return const SizedBox.shrink();
    if (mode == VideoIndicator.size) {
      int bytes = 0;
      try {
        bytes = File(widget.path).statSync().size;
      } catch (_) {}
      return _badge(formatBytes(bytes));
    }
    final cachedDur = ThumbnailCache.instance.cachedDuration(widget.path);
    if (cachedDur != null) return _badge(_formatDuration(cachedDur));
    return FutureBuilder<Duration?>(
      future: ThumbnailCache.instance.durationFor(widget.path),
      builder: (context, durSnap) {
        final d = durSnap.data;
        if (d == null) return const SizedBox.shrink();
        return _badge(_formatDuration(d));
      },
    );
  }

  Widget _badge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _thumbFuture == null
            ? Container(color: Colors.black26, alignment: Alignment.center)
            : FutureBuilder<String?>(
                future: _thumbFuture,
                builder: (context, snapshot) {
                  final thumbPath = snapshot.data;
                  if (thumbPath == null) {
                    return Container(
                      color: Colors.black26,
                      alignment: Alignment.center,
                      child: snapshot.connectionState == ConnectionState.waiting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.movie, size: 32),
                    );
                  }
                  return Image.file(File(thumbPath), fit: BoxFit.cover, cacheWidth: 300);
                },
              ),
        const Positioned(
          bottom: 4,
          right: 4,
          child: Icon(Icons.play_circle_fill, color: Colors.white70),
        ),
        Positioned(bottom: 4, left: 4, child: _buildBadge(context)),
      ],
    );
  }
}
