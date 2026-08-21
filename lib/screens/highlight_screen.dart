import 'dart:io';
import 'package:flutter/material.dart';
import '../services/highlight_service.dart';
import '../services/thumbnail_cache.dart';
import '../utils/file_utils.dart';

/// Genera un video nuevo ("highlight reel") con varias escenas cortas del
/// video original, repartidas a lo largo de toda su duración. A diferencia
/// del mosaico (que genera una imagen), esto genera un VIDEO real que se
/// puede reproducir y compartir como cualquier otro.
class HighlightScreen extends StatefulWidget {
  final String videoPath;
  const HighlightScreen({super.key, required this.videoPath});

  @override
  State<HighlightScreen> createState() => _HighlightScreenState();
}

class _HighlightScreenState extends State<HighlightScreen> {
  Duration? _duration;
  bool _loadingDuration = true;

  double _secondsPerScene = 3;
  int _sceneCount = 10;

  bool _generating = false;
  String? _resultPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDuration();
  }

  Future<void> _loadDuration() async {
    final d = await ThumbnailCache.instance.durationFor(widget.videoPath);
    if (!mounted) return;
    setState(() {
      _duration = d;
      _loadingDuration = false;
      // Con la duración real, se ajusta la cantidad de escenas por defecto
      // para que el resultado quede dentro de 30s a 3 minutos.
      final totalSeconds = d?.inSeconds ?? 0;
      if (totalSeconds > 0) {
        _sceneCount = (totalSeconds / 12).clamp(5, 25).round();
      }
    });
  }

  double get _totalSeconds => _secondsPerScene * _sceneCount;

  List<(int, int)> _computeSegments() {
    final totalMs = _duration?.inMilliseconds ?? 0;
    if (totalMs <= 0) return [];
    final sceneMs = (_secondsPerScene * 1000).round();
    final segments = <(int, int)>[];
    for (var i = 0; i < _sceneCount; i++) {
      // Reparte los inicios de escena a lo largo de todo el video, dejando
      // margen al final para que la última escena no se pase de largo.
      final startMs = ((totalMs - sceneMs).clamp(0, totalMs) * i / (_sceneCount - 1).clamp(1, 999))
          .round();
      final endMs = (startMs + sceneMs).clamp(0, totalMs);
      if (endMs > startMs) segments.add((startMs, endMs));
    }
    return segments;
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
      _resultPath = null;
    });
    try {
      final segments = _computeSegments();
      if (segments.isEmpty) {
        throw Exception('No se pudo calcular ningún tramo del video');
      }
      final dir = Directory(parentPath(widget.videoPath));
      final base = folderName(widget.videoPath).replaceAll(RegExp(r'\.[^.]+$'), '');
      var target = File('${dir.path}/${base}_highlight.mp4');
      var counter = 1;
      while (await target.exists()) {
        target = File('${dir.path}/${base}_highlight_$counter.mp4');
        counter++;
      }
      final resultPath = await HighlightService.generate(
        sourcePath: widget.videoPath,
        outputPath: target.path,
        segments: segments,
      );
      try {
        final videoStat = await File(widget.videoPath).stat();
        await File(resultPath).setLastModified(videoStat.modified);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _generating = false;
        _resultPath = resultPath;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Highlight reel')),
      body: _loadingDuration
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(folderName(widget.videoPath), style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    _duration == null
                        ? 'No se pudo leer la duración del video'
                        : 'Duración original: ${_duration!.toString().split('.').first}',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Genera un video nuevo (de verdad, no solo una imagen) con '
                    'varias escenas cortas repartidas a lo largo de todo el video '
                    'original, uno atrás del otro.',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 24),

                  Text('Segundos por escena: ${_secondsPerScene.round()}s'),
                  Slider(
                    value: _secondsPerScene,
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: '${_secondsPerScene.round()}s',
                    onChanged: (v) => setState(() => _secondsPerScene = v),
                  ),
                  Text('Cantidad de escenas: $_sceneCount'),
                  Slider(
                    value: _sceneCount.toDouble(),
                    min: 3,
                    max: 40,
                    divisions: 37,
                    label: '$_sceneCount',
                    onChanged: (v) => setState(() => _sceneCount = v.round()),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Duración del highlight: ${_totalSeconds.round()}s'
                    '${_totalSeconds < 30 || _totalSeconds > 180 ? ' (fuera del rango recomendado de 30s a 3 min)' : ''}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: (_totalSeconds < 30 || _totalSeconds > 180) ? Colors.orangeAccent : null,
                    ),
                  ),

                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: (_generating || _duration == null) ? null : _generate,
                    icon: _generating
                        ? const SizedBox(
                            width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.movie_creation_outlined),
                    label: Text(_generating ? 'Generando… puede tardar un poco' : 'Generar highlight reel'),
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text('Error: $_error', style: const TextStyle(color: Colors.redAccent)),
                  ],

                  if (_resultPath != null) ...[
                    const SizedBox(height: 20),
                    const Text('¡Listo! Se guardó junto al video original:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(_resultPath!, style: const TextStyle(fontSize: 12)),
                  ],

                  const SizedBox(height: 16),
                  const Text(
                    'Nota: como no se vuelve a codificar el video (por eso es rápido '
                    'y no necesita ninguna librería externa), cada escena puede '
                    'empezar una fracción de segundo antes o después de lo exacto, '
                    'alineada al fotograma clave más cercano. Es una característica '
                    'normal de este método, no un error.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
    );
  }
}
