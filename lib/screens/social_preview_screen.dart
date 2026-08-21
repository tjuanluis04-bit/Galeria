import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../utils/file_utils.dart';

class _SocialFormat {
  final String platform;
  final String name;
  final double ratioW;
  final double ratioH;
  final bool circular;
  const _SocialFormat(this.platform, this.name, this.ratioW, this.ratioH, {this.circular = false});

  double get ratio => ratioW / ratioH;
  String get label => '$platform — $name';
}

const _formats = <_SocialFormat>[
  _SocialFormat('Instagram', 'Feed cuadrado', 1, 1),
  _SocialFormat('Instagram', 'Feed vertical', 4, 5),
  _SocialFormat('Instagram', 'Historia / Reel', 9, 16),
  _SocialFormat('Instagram', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('WhatsApp', 'Estado', 9, 16),
  _SocialFormat('WhatsApp', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('TikTok', 'Video', 9, 16),
  _SocialFormat('TikTok', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('Facebook', 'Publicación cuadrada', 1, 1),
  _SocialFormat('Facebook', 'Publicación rectangular', 1.91, 1),
  _SocialFormat('Facebook', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('X (Twitter)', 'Publicación', 16, 9),
  _SocialFormat('X (Twitter)', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('YouTube', 'Miniatura', 16, 9),
  _SocialFormat('YouTube', 'Foto de perfil', 1, 1, circular: true),
  _SocialFormat('LinkedIn', 'Publicación', 1.91, 1),
  _SocialFormat('LinkedIn', 'Foto de perfil', 1, 1, circular: true),
];

/// Muestra cómo quedaría una foto recortada a los tamaños/proporciones más
/// comunes de redes sociales, y permite guardar ese recorte como una copia
/// nueva junto a la original.
class SocialPreviewScreen extends StatefulWidget {
  final File file;
  const SocialPreviewScreen({super.key, required this.file});

  @override
  State<SocialPreviewScreen> createState() => _SocialPreviewScreenState();
}

class _SocialPreviewScreenState extends State<SocialPreviewScreen> {
  int _selected = 0;
  bool _saving = false;
  String? _savedPath;

  _SocialFormat get _format => _formats[_selected];

  Future<void> _saveCrop() async {
    setState(() {
      _saving = true;
      _savedPath = null;
    });
    try {
      final bytes = await widget.file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;

      final srcRatio = img.width / img.height;
      final targetRatio = _format.ratio;
      Rect srcRect;
      if (srcRatio > targetRatio) {
        final w = img.height * targetRatio;
        srcRect = Rect.fromLTWH((img.width - w) / 2, 0, w, img.height.toDouble());
      } else {
        final h = img.width / targetRatio;
        srcRect = Rect.fromLTWH(0, (img.height - h) / 2, img.width.toDouble(), h);
      }

      const maxDim = 1080.0;
      double outW, outH;
      if (targetRatio >= 1) {
        outW = maxDim;
        outH = maxDim / targetRatio;
      } else {
        outH = maxDim;
        outW = maxDim * targetRatio;
      }

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));
      final dstRect = Rect.fromLTWH(0, 0, outW, outH);
      if (_format.circular) {
        // Recorta en círculo: afuera queda transparente (por eso se guarda
        // como PNG, que sí admite transparencia).
        canvas.clipPath(Path()..addOval(dstRect));
      }
      canvas.drawImageRect(img, srcRect, dstRect, Paint());
      final picture = recorder.endRecording();
      final outImage = await picture.toImage(outW.round(), outH.round());
      final outBytes = await outImage.toByteData(format: ui.ImageByteFormat.png);

      final dir = Directory(parentPath(widget.file.path));
      final base = folderName(widget.file.path).replaceAll(RegExp(r'\.[^.]+$'), '');
      final suffix = '${_format.platform}_${_format.name}'
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      var target = File('${dir.path}/${base}_$suffix.png');
      var counter = 1;
      while (await target.exists()) {
        target = File('${dir.path}/${base}_${suffix}_$counter.png');
        counter++;
      }
      await target.writeAsBytes(outBytes!.buffer.asUint8List());

      if (!mounted) return;
      setState(() {
        _saving = false;
        _savedPath = target.path;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Guardado: ${folderName(target.path)}')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Preview para redes sociales')),
      body: Column(
        children: [
          Expanded(
            child: Container(
              color: Colors.black,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              child: AspectRatio(
                aspectRatio: _format.ratio,
                child: _format.circular
                    ? ClipOval(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: Image.file(widget.file),
                        ),
                      )
                    : ClipRect(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: Image.file(widget.file),
                        ),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              _format.label,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _formats.length,
              itemBuilder: (ctx, i) {
                final f = _formats[i];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('${f.platform} ${f.name}'),
                    selected: _selected == i,
                    onSelected: (_) => setState(() {
                      _selected = i;
                      _savedPath = null;
                    }),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _saveCrop,
              icon: _saving
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_alt),
              label: Text(_saving ? 'Guardando…' : 'Guardar este recorte como copia'),
            ),
          ),
          if (_savedPath != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Guardado en: $_savedPath', style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
