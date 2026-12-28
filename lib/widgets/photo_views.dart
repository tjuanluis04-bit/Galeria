import 'dart:io';
import 'package:flutter/material.dart';
import '../services/photo_thumbnails.dart';

/// Miniatura de la cuadrícula: se genera una vez y queda en disco.
class PhotoThumbnail extends StatelessWidget {
  final File file;
  final int side;
  const PhotoThumbnail({super.key, required this.file, required this.side});

  Widget _image(File source, {int? cacheWidth, ImageErrorWidgetBuilder? onError}) => Image.file(
        source,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: onError ?? ((_, __, ___) => const Icon(Icons.broken_image_outlined)),
      );

  @override
  Widget build(BuildContext context) {
    final lower = file.path.toLowerCase();
    Widget original() => _image(file, cacheWidth: side);
    // GIF y WebP pueden ser animados: se muestran directo, como antes.
    if (lower.endsWith('.gif') || lower.endsWith('.webp')) return original();
    return FutureBuilder<String?>(
      future: PhotoThumbnails.instance.get(file.path, side),
      initialData: PhotoThumbnails.instance.ready(file.path, side),
      builder: (context, snap) {
        final thumb = snap.data;
        if (thumb != null) return _image(File(thumb), onError: (_, __, ___) => original());
        if (snap.connectionState != ConnectionState.done) {
          return const ColoredBox(color: Colors.white10);
        }
        return original();
      },
    );
  }
}

/// Foto en el visor. Si Flutter no puede decodificarla (RAW y, según el
/// teléfono, HEIF o AVIF), la convierte Android.
class ViewerPhoto extends StatelessWidget {
  final File file;
  const ViewerPhoto({super.key, required this.file});

  @override
  Widget build(BuildContext context) => Image.file(
        file,
        errorBuilder: (_, __, ___) => FutureBuilder<String?>(
          future: PhotoThumbnails.instance.get(file.path, 4096, cover: false),
          builder: (context, snap) {
            final converted = snap.data;
            if (converted != null) return Image.file(File(converted));
            if (snap.connectionState != ConnectionState.done) {
              return const CircularProgressIndicator();
            }
            return const Text('Este teléfono no puede mostrar este formato',
                style: TextStyle(color: Colors.white70));
          },
        ),
      );
}
