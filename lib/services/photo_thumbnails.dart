import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'video_frames.dart';

/// Copias reducidas de las fotos, guardadas en la caché de la app.
class PhotoThumbnails {
  PhotoThumbnails._();
  static final PhotoThumbnails instance = PhotoThumbnails._();

  final _pending = <String, Future<String?>>{};
  final _done = <String, String>{};
  Future<Directory>? _folder;

  String? ready(String path, int side) => _done['$side:$path'];

  /// Con [cover], [side] es el lado corto; si no, el lado largo.
  Future<String?> get(String path, int side, {bool cover = true}) =>
      _pending['$side:$path'] ??= _make(path, side, cover);

  Future<String?> _make(String path, int side, bool cover) async {
    try {
      final stat = await FileStat.stat(path);
      final folder = await (_folder ??= getTemporaryDirectory()
          .then((t) => Directory('${t.path}/fotos').create(recursive: true)));
      final png = path.toLowerCase().endsWith('.png');
      // Fecha y tamaño en el nombre: si la foto cambia, se vuelve a generar.
      final target = '${folder.path}/${path.hashCode}_${stat.modified.millisecondsSinceEpoch}'
          '_${stat.size}_$side.${png ? 'png' : 'jpg'}';
      if (!await File(target).exists() &&
          await VideoFrames.image(path, target, side: side, cover: cover, png: png) == null) {
        return null;
      }
      return _done['$side:$path'] = target;
    } catch (_) {
      return null;
    }
  }
}
