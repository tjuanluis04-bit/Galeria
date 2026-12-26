import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../services/highlight_service.dart';
import '../utils/file_utils.dart';

/// Recortar un video: uno o varios rangos, cada uno se guarda como un video
/// nuevo junto al original (con su misma fecha). El original no se toca.
class TrimScreen extends StatefulWidget {
  final String videoPath;
  const TrimScreen({super.key, required this.videoPath});

  @override
  State<TrimScreen> createState() => _TrimScreenState();
}

class _TrimScreenState extends State<TrimScreen> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  String? _error;
  bool _saving = false;
  int _done = 0;
  final List<RangeValues> _ranges = []; // en milisegundos
  final List<String> _saved = [];

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.videoPath));
    _init();
  }

  Future<void> _init() async {
    try {
      await _controller.initialize();
      final total = _controller.value.duration.inMilliseconds.toDouble();
      if (!mounted) return;
      setState(() {
        _ready = total > 0;
        if (_ready) _ranges.add(RangeValues(0, total));
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo abrir el video: $e');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _fmt(double ms) {
    final d = Duration(milliseconds: ms.round());
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _done = 0;
      _error = null;
      _saved.clear();
    });
    _controller.pause();
    final dir = parentPath(widget.videoPath);
    final base = folderName(widget.videoPath).replaceAll(RegExp(r'\.[^.]+$'), '');
    try {
      final modified = (await File(widget.videoPath).stat()).modified;
      for (final r in _ranges) {
        var n = 1;
        var target = File('$dir/${base}_recorte_$n.mp4');
        while (await target.exists()) {
          n++;
          target = File('$dir/${base}_recorte_$n.mp4');
        }
        final out = await HighlightService.generate(
          sourcePath: widget.videoPath,
          outputPath: target.path,
          segments: [(r.start.round(), r.end.round())],
        );
        try {
          await File(out).setLastModified(modified);
        } catch (_) {}
        _saved.add(folderName(out));
        if (mounted) setState(() => _done++);
      }
    } catch (e) {
      _error = 'Error al recortar: $e';
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final total = _ready ? _controller.value.duration.inMilliseconds.toDouble() : 0.0;
    return Scaffold(
      appBar: AppBar(title: const Text('Recortar video')),
      body: !_ready
          ? Center(child: _error != null ? Text(_error!) : const CircularProgressIndicator())
          : Column(
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.32,
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _controller.value.isPlaying ? _controller.pause() : _controller.play();
                    }),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: _controller.value.aspectRatio,
                        child: VideoPlayer(_controller),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (var i = 0; i < _ranges.length; i++) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Recorte ${i + 1}: ${_fmt(_ranges[i].start)} → ${_fmt(_ranges[i].end)} '
                                '(${_fmt(_ranges[i].end - _ranges[i].start)})',
                              ),
                            ),
                            if (_ranges.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: _saving ? null : () => setState(() => _ranges.removeAt(i)),
                              ),
                          ],
                        ),
                        RangeSlider(
                          values: _ranges[i],
                          min: 0,
                          max: total,
                          onChanged: _saving
                              ? null
                              : (v) {
                                  // La vista previa salta al extremo que se mueve.
                                  final moved = v.start != _ranges[i].start ? v.start : v.end;
                                  _controller.seekTo(Duration(milliseconds: moved.round()));
                                  setState(() => _ranges[i] = v);
                                },
                        ),
                      ],
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Añadir otro recorte'),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _ranges.add(RangeValues(0, total < 30000 ? total : 30000))),
                      ),
                      const Text(
                        'Cada corte empieza en el fotograma clave anterior (puede incluir '
                        'un instante más al inicio). No se pierde calidad.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      if (_error != null)
                        Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                      if (_saved.isNotEmpty)
                        Text('Guardado junto al original:\n${_saved.join('\n')}'),
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.content_cut),
                      label: Text(_saving
                          ? 'Guardando ${_done + 1} de ${_ranges.length}…'
                          : 'Guardar ${_ranges.length} recorte(s) como copia'),
                      onPressed: _saving || _ranges.any((r) => r.end - r.start < 1000) ? null : _save,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
