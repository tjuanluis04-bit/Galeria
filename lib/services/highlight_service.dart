import 'package:flutter/services.dart';

class HighlightService {
  static const _channel = MethodChannel('com.galeria.app/highlight');

  /// Genera un video nuevo uniendo varios tramos del video original.
  /// [segments] es una lista de (inicio, fin) en milisegundos.
  /// Devuelve la ruta del archivo generado, o lanza una excepción con un
  /// mensaje legible si algo sale mal (video sin pista de video, etc).
  static Future<String> generate({
    required String sourcePath,
    required String outputPath,
    required List<(int startMs, int endMs)> segments,
  }) async {
    final result = await _channel.invokeMethod<String>('generate', {
      'sourcePath': sourcePath,
      'outputPath': outputPath,
      'segments': segments.map((s) => {'startMs': s.$1, 'endMs': s.$2}).toList(),
    });
    if (result == null) {
      throw Exception('No se pudo generar el video');
    }
    return result;
  }
}
