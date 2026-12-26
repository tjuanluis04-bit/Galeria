import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../utils/file_utils.dart';

class _Stroke {
  final Color color;
  final double width; // en píxeles de la imagen
  final bool eraser;
  final List<Offset> points; // en coordenadas de la imagen
  _Stroke(this.color, this.width, this.eraser, this.points);
}

/// Dibujar sobre una foto. El borrador solo borra trazos (nunca la foto).
/// Se guarda como copia junto al original, en su resolución completa.
class DrawScreen extends StatefulWidget {
  final File file;
  const DrawScreen({super.key, required this.file});

  @override
  State<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends State<DrawScreen> {
  ui.Image? _image;
  String? _error;
  final List<_Stroke> _strokes = [];
  Color _color = Colors.red;
  double _width = 8; // grosor en pantalla
  bool _eraser = false;
  bool _saving = false;
  int _revision = 0;

  static const _colors = [
    Colors.black, Colors.white, Colors.red, Colors.orange, Colors.yellow,
    Colors.green, Colors.blue, Colors.purple, Colors.pink, Colors.brown, Colors.grey,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final codec = await ui.instantiateImageCodec(await widget.file.readAsBytes());
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _image = frame.image);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo abrir la imagen: $e');
    }
  }

  Future<bool> _save() async {
    final img = _image;
    if (img == null) return false;
    setState(() => _saving = true);
    try {
      final size = Size(img.width.toDouble(), img.height.toDouble());
      final recorder = ui.PictureRecorder();
      _DrawPainter(img, _strokes, _revision).paint(Canvas(recorder), size);
      final out = await recorder.endRecording().toImage(img.width, img.height);
      final data = await out.toByteData(format: ui.ImageByteFormat.png);

      final dir = parentPath(widget.file.path);
      final base = folderName(widget.file.path).replaceAll(RegExp(r'\.[^.]+$'), '');
      var target = File('$dir/${base}_dibujo.png');
      var n = 1;
      while (await target.exists()) {
        target = File('$dir/${base}_dibujo_${n++}.png');
      }
      await target.writeAsBytes(data!.buffer.asUint8List());
      try {
        await target.setLastModified((await widget.file.stat()).modified);
      } catch (_) {}
      if (!mounted) return true;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Copia guardada: ${folderName(target.path)}')));
      setState(() => _saving = false);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al guardar: $e')));
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dibujar'),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: 'Deshacer',
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() {
                      _strokes.removeLast();
                      _revision++;
                    }),
          ),
          IconButton(
            icon: const Icon(Icons.save_alt),
            tooltip: 'Guardar copia',
            onPressed: _saving || _strokes.isEmpty ? null : _save,
          ),
        ],
      ),
      body: img == null
          ? Center(child: _error != null ? Text(_error!) : const CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final scale = [box.maxWidth / img.width, box.maxHeight / img.height]
                          .reduce((a, b) => a < b ? a : b);
                      final w = img.width * scale, h = img.height * scale;
                      return Center(
                        child: SizedBox(
                          width: w,
                          height: h,
                          child: GestureDetector(
                            onPanStart: (d) => setState(() {
                              _strokes.add(_Stroke(
                                _color,
                                _width / scale,
                                _eraser,
                                [d.localPosition / scale],
                              ));
                              _revision++;
                            }),
                            onPanUpdate: (d) => setState(() {
                              _strokes.last.points.add(d.localPosition / scale);
                              _revision++;
                            }),
                            child: FittedBox(
                              child: CustomPaint(
                                size: Size(img.width.toDouble(), img.height.toDouble()),
                                painter: _DrawPainter(img, _strokes, _revision),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            IconButton(
                              icon: Icon(Icons.auto_fix_normal,
                                  color: _eraser ? Colors.deepPurpleAccent : null),
                              tooltip: 'Borrador',
                              onPressed: () => setState(() => _eraser = !_eraser),
                            ),
                            for (final c in _colors)
                              GestureDetector(
                                onTap: () => setState(() {
                                  _color = c;
                                  _eraser = false;
                                }),
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  margin: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(
                                    color: c,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: !_eraser && _color == c
                                          ? Colors.deepPurpleAccent
                                          : Colors.white38,
                                      width: !_eraser && _color == c ? 3 : 1,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 16),
                          const Text('Grosor'),
                          Expanded(
                            child: Slider(
                              value: _width,
                              min: 2,
                              max: 40,
                              onChanged: (v) => setState(() => _width = v),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _DrawPainter extends CustomPainter {
  final ui.Image image;
  final List<_Stroke> strokes;
  final int revision;
  _DrawPainter(this.image, this.strokes, this.revision);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImage(image, Offset.zero, Paint());
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..blendMode = s.eraser ? BlendMode.clear : BlendMode.srcOver;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, s.width / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (final p in s.points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DrawPainter old) => old.revision != revision;
}
