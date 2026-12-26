import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import '../main.dart' show rootStoragePath;
import '../services/thumbnail_cache.dart';
import '../utils/file_utils.dart';

/// Guarda N fotogramas del video como imágenes separadas, en su resolución
/// original, con una marca de agua PNG opcional en la esquina elegida.
class FrameExportScreen extends StatefulWidget {
  final String videoPath;
  const FrameExportScreen({super.key, required this.videoPath});

  @override
  State<FrameExportScreen> createState() => _FrameExportScreenState();
}

class _FrameExportScreenState extends State<FrameExportScreen> {
  int _count = 10;
  String? _watermark;
  Alignment _corner = Alignment.bottomRight;
  double _markSize = 0.2; // ancho de la marca respecto del fotograma
  bool _working = false;
  int _done = 0;
  String? _message;

  static const _corners = {
    'Arriba izq.': Alignment.topLeft,
    'Arriba der.': Alignment.topRight,
    'Abajo izq.': Alignment.bottomLeft,
    'Abajo der.': Alignment.bottomRight,
  };

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  Future<void> _export() async {
    setState(() {
      _working = true;
      _done = 0;
      _message = null;
    });
    try {
      final duration = await ThumbnailCache.instance.durationFor(widget.videoPath);
      final totalMs = duration?.inMilliseconds ?? 0;
      if (totalMs <= 0) throw Exception('No se pudo leer la duración del video');
      final mark = _watermark == null ? null : await _decode(await File(_watermark!).readAsBytes());
      final dir = parentPath(widget.videoPath);
      final base = folderName(widget.videoPath).replaceAll(RegExp(r'\.[^.]+$'), '');
      final modified = (await File(widget.videoPath).stat()).modified;

      for (var i = 0; i < _count; i++) {
        final timeMs = (totalMs * (i + 0.5) / _count).round();
        var bytes = await VideoThumbnail.thumbnailData(
          video: widget.videoPath,
          imageFormat: ImageFormat.PNG,
          timeMs: timeMs,
          quality: 100,
        );
        if (bytes == null) continue;
        if (mark != null) bytes = await _stamp(bytes, mark);
        var n = i + 1;
        var target = File('$dir/${base}_frame_$n.png');
        while (await target.exists()) {
          n += _count;
          target = File('$dir/${base}_frame_$n.png');
        }
        await target.writeAsBytes(bytes);
        try {
          await target.setLastModified(modified);
        } catch (_) {}
        if (mounted) setState(() => _done++);
      }
      _message = 'Listo: $_done imagen(es) guardadas junto al video.';
    } catch (e) {
      _message = 'Error: $e';
    }
    if (mounted) setState(() => _working = false);
  }

  Future<Uint8List> _stamp(Uint8List frameBytes, ui.Image mark) async {
    final frame = await _decode(frameBytes);
    final w = frame.width.toDouble();
    final h = frame.height.toDouble();
    final markW = w * _markSize;
    final markH = markW * mark.height / mark.width;
    final margin = w * 0.02;
    final left = _corner.x < 0 ? margin : w - markW - margin;
    final top = _corner.y < 0 ? margin : h - markH - margin;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(frame, Offset.zero, Paint());
    canvas.drawImageRect(
      mark,
      Rect.fromLTWH(0, 0, mark.width.toDouble(), mark.height.toDouble()),
      Rect.fromLTWH(left, top, markW, markH),
      Paint()..filterQuality = FilterQuality.high,
    );
    final result = await recorder.endRecording().toImage(frame.width, frame.height);
    final data = await result.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  /// Explorador mínimo para elegir un PNG como marca de agua.
  Future<void> _pickWatermark() async {
    var current = rootStoragePath;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(folderName(current), maxLines: 1, overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: double.maxFinite,
            height: 360,
            child: FutureBuilder<List<FileSystemEntity>>(
              future: Directory(current).list().toList(),
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  return snap.hasError
                      ? const Center(child: Text('No se puede abrir'))
                      : const Center(child: CircularProgressIndicator());
                }
                final items = snap.data!
                    .where((e) =>
                        !folderName(e.path).startsWith('.') &&
                        (e is Directory || e.path.toLowerCase().endsWith('.png')))
                    .toList()
                  ..sort((a, b) {
                    if ((a is Directory) != (b is Directory)) return a is Directory ? -1 : 1;
                    return folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase());
                  });
                return ListView(
                  children: [
                    if (current != rootStoragePath)
                      ListTile(
                        leading: const Icon(Icons.arrow_upward),
                        title: const Text('Subir'),
                        onTap: () => setD(() => current = parentPath(current)),
                      ),
                    for (final e in items)
                      ListTile(
                        leading: e is Directory
                            ? const Icon(Icons.folder, color: Colors.amber)
                            : Image.file(File(e.path), width: 36, height: 36, cacheWidth: 96),
                        title: Text(folderName(e.path)),
                        onTap: () {
                          if (e is Directory) {
                            setD(() => current = e.path);
                          } else {
                            Navigator.pop(ctx, e.path);
                          }
                        },
                      ),
                  ],
                );
              },
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _watermark = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fotogramas sueltos')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Cantidad de imágenes: $_count'),
          Slider(
            value: _count.toDouble(),
            min: 1,
            max: 60,
            divisions: 59,
            label: '$_count',
            onChanged: _working ? null : (v) => setState(() => _count = v.round()),
          ),
          const Divider(),
          const Text('Marca de agua (opcional)'),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.image_outlined),
                label: Text(_watermark == null ? 'Elegir PNG' : 'Cambiar PNG'),
                onPressed: _working ? null : _pickWatermark,
              ),
              if (_watermark != null) ...[
                const SizedBox(width: 8),
                Image.file(File(_watermark!), width: 40, height: 40),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _watermark = null),
                ),
              ],
            ],
          ),
          if (_watermark != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final c in _corners.entries)
                  ChoiceChip(
                    label: Text(c.key),
                    selected: _corner == c.value,
                    onSelected: (_) => setState(() => _corner = c.value),
                  ),
              ],
            ),
            Text('Tamaño: ${(_markSize * 100).round()}% del ancho'),
            Slider(
              value: _markSize,
              min: 0.05,
              max: 0.5,
              onChanged: (v) => setState(() => _markSize = v),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.save_alt),
            label: Text(_working ? 'Guardando $_done de $_count…' : 'Guardar $_count imágenes'),
            onPressed: _working ? null : _export,
          ),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
        ],
      ),
    );
  }
}
