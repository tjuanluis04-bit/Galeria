import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Fotogramas y duración de videos con MediaMetadataRetriever de Android
/// (ver MainActivity.kt), sin depender de plugins externos.
class VideoFrames {
  static const _channel = MethodChannel('com.galeria.app/media');

  static Future<Uint8List?> bytes(String video,
          {int timeMs = 0, int maxWidth = 0, int quality = 100, bool png = false}) =>
      _channel.invokeMethod<Uint8List>('frame',
          {'path': video, 'timeMs': timeMs, 'maxWidth': maxWidth, 'quality': quality, 'png': png});

  /// Guarda un fotograma JPEG en [outPath] y devuelve esa ruta.
  static Future<String?> file(String video, String outPath, {int maxWidth = 0, int quality = 100}) =>
      _channel.invokeMethod<String>('frame',
          {'path': video, 'maxWidth': maxWidth, 'quality': quality, 'outPath': outPath});

  /// Foto reducida (también HEIF, AVIF y RAW) guardada en [outPath].
  static Future<String?> image(String path, String outPath,
          {required int side, bool cover = true, bool png = false}) =>
      _channel.invokeMethod<String>('image', {
        'path': path, 'side': side, 'cover': cover, 'png': png, 'quality': 85, 'outPath': outPath
      });

  static Future<int?> durationMs(String video) =>
      _channel.invokeMethod<int>('duration', {'path': video});
}
