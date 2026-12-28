import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../main.dart' show rootStoragePath;
import '../utils/file_utils.dart';
import '../services/file_ops.dart';
import '../services/settings_service.dart';
import '../services/favorites_service.dart';
import '../widgets/move_picker_sheet.dart';
import '../widgets/job_dialog.dart';
import '../widgets/photo_views.dart';
import '../services/file_job.dart';
import 'mosaic_screen.dart';
import 'highlight_screen.dart';
import 'trim_screen.dart';
import 'draw_screen.dart';
import 'social_preview_screen.dart';

part 'viewer/actions.dart';
part 'viewer/slideshow.dart';
part 'viewer/video_controls.dart';
part 'viewer/video_widgets.dart';
part 'viewer/image_page.dart';
part 'viewer/video_page.dart';

/// Visor a pantalla completa para fotos y videos, con deslizamiento para
/// pasar al siguiente/anterior sin volver a la cuadrícula, y acciones rápidas
/// (seleccionar varios para mover, eliminar, mosaico) directamente desde aquí.
class MediaViewerScreen extends StatefulWidget {
  final List<File> files;
  final int initialIndex;
  const MediaViewerScreen({super.key, required this.files, required this.initialIndex});

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  late final PageController _pageController;
  late List<File> _files;
  late int _index;
  bool _changed = false;
  bool _pagingEnabled = true;
  final Set<int> _pointers = {};
  bool _multiTouch = false;

  /// Al abrir una herramienta se pide pausar el video que está detrás.
  final ValueNotifier<int> pauseRequests = ValueNotifier(0);

  void _openTool(Widget screen) {
    pauseRequests.value++;
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  void _onGlobalPointer(PointerEvent e) {
    if (e is PointerDownEvent) {
      _pointers.add(e.pointer);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _pointers.remove(e.pointer);
    } else {
      return;
    }
    final multi = _pointers.length >= 2;
    if (multi != _multiTouch && mounted) setState(() => _multiTouch = multi);
  }
  bool _slideshowActive = false;
  Timer? _slideshowTimer;
  bool _landscapeForced = false;

  void setPagingEnabled(bool value) {
    if (value == _pagingEnabled) return;
    setState(() => _pagingEnabled = value);
  }

  /// Fuerza la pantalla a horizontal para ver el video más grande, sin
  /// depender de que el teléfono tenga la rotación automática activada (la
  /// mayoría de la gente la tiene desactivada). Se mantiene mientras
  /// deslizas entre videos y se restablece al salir del visor.
  void toggleLandscape() {
    setState(() => _landscapeForced = !_landscapeForced);
    if (_landscapeForced) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
  }

  /// Rutas marcadas con la casilla circular mientras se desliza, para poder
  /// moverlas todas juntas sin salir del visor. El mover individual (sin
  /// seleccionar nada) se sigue pudiendo usar como siempre.
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _files = List.of(widget.files);
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: _index);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
    FavoritesService.instance.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
    _pageController.dispose();
    _slideshowTimer?.cancel();
    if (_landscapeForced) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    // Por si algún video de aquí adentro cambió el brillo de la app, se
    // restaura el brillo normal del sistema al salir del visor.
    try {
      ScreenBrightness.instance.resetApplicationScreenBrightness();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_files.isEmpty) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: Text('Sin archivos', style: TextStyle(color: Colors.white))),
      );
    }
    final current = _files[_index.clamp(0, _files.length - 1)];
    final currentSelected = _selected.contains(current.path);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_selected.isNotEmpty) {
          final leave = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('¿Salir?'),
              content: Text(
                'Tienes ${_selected.length} elemento(s) seleccionados para mover o '
                'borrar. Si sales, se pierde esa selección.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Quedarme')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salir')),
              ],
            ),
          );
          if (leave != true) return;
        }
        if (!mounted) return;
        Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(40, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            child: AppBar(
          leadingWidth: 40,
          titleSpacing: 0,
          backgroundColor: Colors.black,
          title: Text('${_index + 1} / ${_files.length}', style: const TextStyle(fontSize: 14)),
          actions: [
            IconButton(
              icon: Icon(
                FavoritesService.instance.isFavorite(current.path)
                    ? Icons.favorite
                    : Icons.favorite_border,
                color: FavoritesService.instance.isFavorite(current.path) ? Colors.redAccent : null,
              ),
              tooltip: 'Favorito',
              onPressed: () async {
                await FavoritesService.instance.toggle(current.path);
                _changed = true; // para que la cuadrícula actualice el corazón al volver
                if (mounted) setState(() {});
              },
            ),
            if (!isVideoFile(current.path) && !isRawImage(current.path))
              IconButton(
                icon: const Icon(Icons.brush_outlined),
                tooltip: 'Dibujar',
                onPressed: () => _openTool(DrawScreen(file: current)),
              ),
            if (isVideoFile(current.path))
              IconButton(
                icon: const Icon(Icons.content_cut),
                tooltip: 'Recortar video',
                onPressed: () => _openTool(TrimScreen(videoPath: current.path)),
              ),
            if (!isVideoFile(current.path))
              Tooltip(
                message: _slideshowActive
                    ? 'Detener presentación'
                    : 'Presentación automática (mantén presionado para elegir velocidad)',
                child: InkResponse(
                  onTap: _toggleSlideshow,
                  onLongPress: _pickSlideshowSpeed,
                  radius: 24,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(_slideshowActive ? Icons.pause_circle_outline : Icons.slideshow),
                  ),
                ),
              ),
            if (!isVideoFile(current.path) && !isRawImage(current.path))
              IconButton(
                icon: const Icon(Icons.crop_free),
                tooltip: 'Preview para redes sociales',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => SocialPreviewScreen(file: current)),
                ),
              ),
            if (isVideoFile(current.path))
              IconButton(
                icon: const Icon(Icons.movie_creation_outlined),
                tooltip: 'Generar highlight reel',
                onPressed: () => _openTool(HighlightScreen(videoPath: current.path)),
              ),
            if (isVideoFile(current.path))
              IconButton(
                icon: const Icon(Icons.auto_awesome_mosaic),
                tooltip: 'Crear mosaico del video',
                onPressed: () => _openTool(MosaicScreen(videoPath: current.path)),
              ),
            IconButton(
              icon: const Icon(Icons.drive_file_move_outline),
              tooltip: _selected.isEmpty
                  ? 'Mover a otra carpeta'
                  : 'Mover ${_selected.length} elemento(s) seleccionados',
              onPressed: _moveSelectedOrCurrent,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: _selected.isEmpty
                  ? 'Eliminar'
                  : 'Eliminar ${_selected.length} elemento(s) seleccionados',
              onPressed: _deleteSelectedOrCurrent,
            ),
          ],
        ),
          ),
        ),
        body: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              physics: _pagingEnabled && !_multiTouch ? const PageScrollPhysics() : const NeverScrollableScrollPhysics(),
              itemCount: _files.length,
              onPageChanged: (i) {
                setState(() {
                  _index = i;
                  // Una página nueva siempre arranca sin zoom: si quedó
                  // trabado en "false" por la anterior, se destraba.
                  _pagingEnabled = true;
                });
                if (_slideshowActive) _scheduleSlideshowStep();
              },
              itemBuilder: (ctx, i) {
                final file = _files[i];
                if (isVideoFile(file.path)) {
                  return _InlineVideoPage(file: file, active: i == _index);
                }
                return _InlineImagePage(file: file, active: i == _index);
              },
            ),
            // Casilla circular de selección para mover varias fotos/videos
            // juntas: se va tocando mientras se desliza, sin salir del visor.
            Positioned(
              top: 8,
              left: 8,
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _toggleSelectCurrent,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: currentSelected ? Colors.deepPurpleAccent : Colors.white70,
                          width: 2,
                        ),
                      ),
                      child: currentSelected
                          ? const Icon(Icons.check, color: Colors.deepPurpleAccent, size: 18)
                          : null,
                    ),
                  ),
                  if (_selected.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.deepPurpleAccent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_selected.length}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
