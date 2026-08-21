import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:flutter_video_info/flutter_video_info.dart';

/// Genera miniaturas de video reales (fotograma real, no un ícono) y las
/// guarda en la carpeta temporal de la app, y cachea la duración de cada
/// video en memoria. Cada ruta se procesa una sola vez por sesión: los
/// Future ya resueltos (o en curso) se reutilizan, así la grilla no vuelve
/// a generar nada al hacer scroll hacia atrás y adelante.
class ThumbnailCache {
  ThumbnailCache._();
  static final ThumbnailCache instance = ThumbnailCache._();

  final Map<String, Future<String?>> _thumbFutures = {};
  final Map<String, String?> _resolvedThumbs = {};
  final Map<String, Future<Duration?>> _durationFutures = {};
  final Map<String, Duration?> _resolvedDurations = {};
  final _videoInfo = FlutterVideoInfo();
  Directory? _cacheDir;

  // Límite de generación de miniaturas en simultáneo: si al hacer scroll
  // rápido entran muchas celdas de video a la vez a la pantalla, generarlas
  // todas al mismo tiempo (cada una es un trabajo nativo de decodificación)
  // traba la interfaz. Con esto se ponen en cola y se procesan de a pocas.
  static const int _maxConcurrent = 2;
  int _running = 0;
  final List<Future<void> Function()> _queue = [];

  Future<T> _throttle<T>(Future<T> Function() job) {
    final completer = Completer<T>();
    Future<void> runner() async {
      try {
        final result = await job();
        completer.complete(result);
      } catch (e) {
        completer.completeError(e);
      } finally {
        _running--;
        _drainQueue();
      }
    }
    if (_running < _maxConcurrent) {
      _running++;
      runner();
    } else {
      _queue.add(runner);
    }
    return completer.future;
  }

  void _drainQueue() {
    while (_running < _maxConcurrent && _queue.isNotEmpty) {
      _running++;
      final next = _queue.removeAt(0);
      next();
    }
  }

  /// Duración ya resuelta (sin esperar), o null si todavía no se calculó.
  /// Útil para ordenar listas sin tener que hacer awaits en el comparador.
  Duration? cachedDuration(String videoPath) => _resolvedDurations[videoPath];

  /// Miniatura ya resuelta (sin esperar ni disparar generación), o null si
  /// todavía no se generó. La devuelve el widget de la grilla para saltarse
  /// el retraso de "scroll asentado" cuando ya la tiene lista.
  String? peekThumbnail(String videoPath) => _resolvedThumbs[videoPath];

  Future<Directory> _dir() async {
    if (_cacheDir != null) return _cacheDir!;
    // getApplicationSupportDirectory() es privada de la app y NO se borra
    // sola por el sistema cuando falta espacio (a diferencia de la carpeta
    // "temporal"), así que las miniaturas quedan guardadas de verdad entre
    // una apertura de la app y la siguiente.
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/thumbs');
    if (!await dir.exists()) await dir.create(recursive: true);
    _cacheDir = dir;
    return dir;
  }

  /// Devuelve (generando y cacheando si hace falta) la ruta a un archivo de
  /// imagen con el primer fotograma representativo del video.
  Future<String?> thumbnailFor(String videoPath) {
    return _thumbFutures.putIfAbsent(videoPath, () async {
      final result = await _throttle(() => _generateThumb(videoPath));
      _resolvedThumbs[videoPath] = result;
      return result;
    });
  }

  Future<String?> _generateThumb(String videoPath) async {
    try {
      int modMillis = 0;
      try {
        modMillis = File(videoPath).statSync().modified.millisecondsSinceEpoch;
      } catch (_) {}
      final dir = await _dir();
      final cacheName = 'thumb_${videoPath.hashCode}_$modMillis.jpg';
      final targetPath = '${dir.path}/$cacheName';
      final targetFile = File(targetPath);
      if (await targetFile.exists()) return targetPath;

      final generated = await VideoThumbnail.thumbnailFile(
        video: videoPath,
        thumbnailPath: dir.path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 320,
        quality: 60,
      );
      if (generated == null) return null;
      if (generated != targetPath) {
        try {
          final renamed = await File(generated).rename(targetPath);
          return renamed.path;
        } catch (_) {
          return generated;
        }
      }
      return generated;
    } catch (_) {
      return null;
    }
  }

  /// Devuelve (y cachea en memoria) la duración del video.
  Future<Duration?> durationFor(String videoPath) {
    return _durationFutures.putIfAbsent(videoPath, () async {
      final d = await _fetchDuration(videoPath);
      _resolvedDurations[videoPath] = d;
      return d;
    });
  }

  Future<Duration?> _fetchDuration(String videoPath) async {
    try {
      final info = await _videoInfo.getVideoInfo(videoPath);
      final raw = info?.duration;
      if (raw == null) return null;
      final ms = num.tryParse(raw.toString());
      if (ms == null) return null;
      return Duration(milliseconds: ms.round());
    } catch (_) {
      return null;
    }
  }

  /// Genera los bytes de un fotograma en un instante puntual del video, para
  /// usar en el mosaico. No se cachea (cada instante es distinto).
  Future<List<int>?> frameBytesAt(String videoPath, int timeMs, {int maxWidth = 480}) async {
    try {
      return await VideoThumbnail.thumbnailData(
        video: videoPath,
        imageFormat: ImageFormat.JPEG,
        maxWidth: maxWidth,
        quality: 70,
        timeMs: timeMs,
      );
    } catch (_) {
      return null;
    }
  }

  void clearMemoryCache() {
    _thumbFutures.clear();
    _durationFutures.clear();
  }
}
