import 'dart:io';
import '../utils/file_utils.dart';

class FolderStats {
  final int images;
  final int videos;
  final int totalBytes;
  const FolderStats({required this.images, required this.videos, required this.totalBytes});
  int get total => images + videos;
}

/// Chequeos sobre el contenido de una carpeta. Todo pensado para ser
/// razonablemente rápido incluso con árboles grandes de subcarpetas.
class FolderStatsService {
  FolderStatsService._();
  static final FolderStatsService instance = FolderStatsService._();

  final Map<String, bool> _hasContentCache = {};
  final Map<String, FolderStats> _statsCache = {};

  /// true si la carpeta (o alguna subcarpeta, sin límite de profundidad)
  /// contiene al menos una foto o video. Se corta apenas encuentra la
  /// primera coincidencia, así que en la práctica es muy rápido salvo en
  /// árboles enormes sin ningún archivo multimedia.
  Future<bool> hasMediaRecursive(String path) async {
    final cached = _hasContentCache[path];
    if (cached != null) return cached;
    var found = false;
    try {
      final stream = Directory(path).list(recursive: true, followLinks: false);
      await for (final entity in stream) {
        if (entity is File && isMediaFile(entity.path)) {
          found = true;
          break;
        }
      }
    } catch (_) {
      found = false;
    }
    _hasContentCache[path] = found;
    return found;
  }

  void invalidate(String path) {
    _hasContentCache.remove(path);
    _statsCache.remove(path);
  }

  void clearCache() {
    _hasContentCache.clear();
    _statsCache.clear();
  }

  /// Cuenta solo los archivos DIRECTOS de una carpeta (no cuenta lo que haya
  /// dentro de subcarpetas), junto con el tamaño total en bytes.
  ///
  /// Totalmente asíncrono: usa lectura en stream (Directory.list) y stat()
  /// asíncrono en vez de las versiones "Sync", que bloqueaban el hilo de la
  /// interfaz el tiempo suficiente como para que Android mostrara "Forzar
  /// detención" en carpetas con muchos archivos u ordenando muchas carpetas
  /// a la vez. También cachea el resultado por carpeta: ordenar de nuevo,
  /// entrar/salir o renombrar ya no vuelve a recorrer todo desde cero salvo
  /// que la carpeta realmente haya cambiado (ver invalidate()).
  Future<FolderStats> directStats(String path) async {
    final cached = _statsCache[path];
    if (cached != null) return cached;

    var images = 0;
    var videos = 0;
    var bytes = 0;
    try {
      final stream = Directory(path).list(followLinks: false);
      await for (final entity in stream) {
        if (entity is! File) continue;
        if (isImageFile(entity.path)) {
          images++;
        } else if (isVideoFile(entity.path)) {
          videos++;
        } else {
          continue;
        }
        try {
          final stat = await entity.stat();
          bytes += stat.size;
        } catch (_) {}
      }
    } catch (_) {}

    final result = FolderStats(images: images, videos: videos, totalBytes: bytes);
    _statsCache[path] = result;
    return result;
  }
}
