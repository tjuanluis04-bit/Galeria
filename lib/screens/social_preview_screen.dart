import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../utils/file_utils.dart';

class _SocialFormat {
  final String platform;
  final String name;
  final int pxW;
  final int pxH;
  final bool circular;
  const _SocialFormat(this.platform, this.name, this.pxW, this.pxH, {this.circular = false});

  double get ratio => pxW / pxH;
  String get label => '$platform — $name';
  String get sizeLabel => '$pxW x $pxH px';
}

// Medidas orientativas basadas en las guías de tamaño más citadas de cada
// red social. Cada plataforma cambia estos números de vez en cuando, así
// que son para tener una idea realista del recorte, no un valor oficial
// exacto y permanente. Solo se incluye "Portada"/"Reels" en las redes que
// realmente tienen ese formato.
const _formats = <_SocialFormat>[
  // Instagram
  _SocialFormat('Instagram', 'Foto de perfil', 320, 320, circular: true),
  _SocialFormat('Instagram', 'Post cuadrado', 1080, 1080),
  _SocialFormat('Instagram', 'Post horizontal', 1080, 566),
  _SocialFormat('Instagram', 'Post vertical', 1080, 1350),
  _SocialFormat('Instagram', 'Historia / Reel', 1080, 1920),

  // Facebook
  _SocialFormat('Facebook', 'Foto de perfil', 170, 170, circular: true),
  _SocialFormat('Facebook', 'Portada', 820, 312),
  _SocialFormat('Facebook', 'Post cuadrado', 1200, 1200),
  _SocialFormat('Facebook', 'Post horizontal', 1200, 630),
  _SocialFormat('Facebook', 'Post vertical', 1080, 1350),
  _SocialFormat('Facebook', 'Reel', 1080, 1920),

  // WhatsApp
  _SocialFormat('WhatsApp', 'Foto de perfil', 500, 500, circular: true),
  _SocialFormat('WhatsApp', 'Estado', 1080, 1920),

  // TikTok
  _SocialFormat('TikTok', 'Foto de perfil', 200, 200, circular: true),
  _SocialFormat('TikTok', 'Video', 1080, 1920),

  // Telegram
  _SocialFormat('Telegram', 'Foto de perfil', 512, 512, circular: true),
  _SocialFormat('Telegram', 'Foto en canal/publicación', 1280, 1280),

  // X (Twitter)
  _SocialFormat('X (Twitter)', 'Foto de perfil', 400, 400, circular: true),
  _SocialFormat('X (Twitter)', 'Portada', 1500, 500),
  _SocialFormat('X (Twitter)', 'Post cuadrado', 1200, 1200),
  _SocialFormat('X (Twitter)', 'Post horizontal', 1600, 900),

  // YouTube
  _SocialFormat('YouTube', 'Foto de perfil', 800, 800, circular: true),
  _SocialFormat('YouTube', 'Portada del canal', 2560, 1440),
  _SocialFormat('YouTube', 'Miniatura', 1280, 720),
  _SocialFormat('YouTube', 'Shorts (Reels)', 1080, 1920),

  // LinkedIn
  _SocialFormat('LinkedIn', 'Foto de perfil', 400, 400, circular: true),
  _SocialFormat('LinkedIn', 'Portada', 1584, 396),
  _SocialFormat('LinkedIn', 'Post cuadrado', 1200, 1200),
  _SocialFormat('LinkedIn', 'Post horizontal', 1200, 627),
];

const _maskColors = <Color>[
  Colors.black,
  Colors.white,
  Colors.red,
  Colors.green,
  Colors.blue,
  Colors.yellow,
  Colors.orange,
  Colors.purple,
  Colors.grey,
  Colors.pink,
];

/// Fondo tipo "png transparente": tablero de ajedrez gris claro/oscuro.
class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const tile = 14.0;
    canvas.clipRect(Offset.zero & size); // que ningún cuadro se salga del borde
    final light = Paint()..color = const Color(0xFFC8C8C8);
    final dark = Paint()..color = const Color(0xFF9A9A9A);
    canvas.drawRect(Offset.zero & size, light);
    for (var y = 0; y * tile < size.height; y++) {
      for (var x = 0; x * tile < size.width; x++) {
        if ((x + y) % 2 == 0) {
          canvas.drawRect(Rect.fromLTWH(x * tile, y * tile, tile, tile), dark);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Fondo de la vista previa: color liso, o tablero si [color] es null.
class _MaskBackground extends StatelessWidget {
  final Color? color;
  final Widget child;
  const _MaskBackground({required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    if (color == null) {
      return CustomPaint(painter: _CheckerPainter(), child: child);
    }
    return ColoredBox(color: color!, child: child);
  }
}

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
  Color? _maskColor = Colors.black; // null = fondo tipo png (tablero)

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

      // Sin reescalar: se guardan los píxeles originales del área recortada,
      // para no perder calidad (la proporción es la de la red elegida).
      final outW = srcRect.width.roundToDouble();
      final outH = srcRect.height.roundToDouble();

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
      try {
        await target.setLastModified((await widget.file.stat()).modified);
      } catch (_) {}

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
    final maskIsLight = (_maskColor ?? Colors.grey).computeLuminance() > 0.5;
    return Scaffold(
      appBar: AppBar(title: const Text('Preview para redes sociales')),
      body: Column(
        children: [
          Expanded(
            child: _MaskBackground(
              color: _maskColor,
              child: Container(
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
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Column(
              children: [
                Text(
                  _format.label,
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                Text(
                  _format.sizeLabel,
                  style: TextStyle(color: Colors.grey[400], fontSize: 13),
                ),
              ],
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
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
            children: [
              Text('Color de fondo: ', style: TextStyle(color: Colors.grey[400], fontSize: 12)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: GestureDetector(
                  onTap: () => setState(() => _maskColor = null),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _maskColor == null ? Colors.deepPurpleAccent : Colors.white24,
                        width: _maskColor == null ? 3 : 1,
                      ),
                    ),
                    child: ClipOval(
                      child: CustomPaint(painter: _CheckerPainter(), size: const Size(26, 26)),
                    ),
                  ),
                ),
              ),
              for (final c in _maskColors)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () => setState(() => _maskColor = c),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _maskColor == c
                              ? Colors.deepPurpleAccent
                              : (maskIsLight ? Colors.black26 : Colors.white24),
                          width: _maskColor == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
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
