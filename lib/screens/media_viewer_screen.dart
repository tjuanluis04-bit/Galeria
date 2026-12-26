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
import 'mosaic_screen.dart';
import 'highlight_screen.dart';
import 'trim_screen.dart';
import 'draw_screen.dart';
import 'social_preview_screen.dart';

/// Visor a pantalla completa para fotos y videos, con deslizamiento para
/// pasar al siguiente/anterior sin volver a la grilla, y acciones rápidas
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
  /// depender de que el celular tenga la rotación automática activada (la
  /// mayoría de la gente la tiene desactivada). Se mantiene mientras
  /// deslizás entre videos y se restablece al salir del visor.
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

  /// Renombra el archivo que se está viendo (conserva la extensión).
  Future<void> renameCurrent() async {
    if (_files.isEmpty) return;
    final file = _files[_index];
    final fullName = folderName(file.path);
    final dot = fullName.lastIndexOf('.');
    final base = dot > 0 ? fullName.substring(0, dot) : fullName;
    final ext = dot > 0 ? fullName.substring(dot) : '';
    final controller = TextEditingController(text: base);
    String? error;
    final newBase = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Renombrar'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(errorText: error, errorMaxLines: 4, suffixText: ext),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            if (error != null)
              TextButton(
                onPressed: () {
                  controller.text = toSafeName(controller.text);
                  setD(() => error = null);
                },
                child: const Text('Usar símbolos parecidos'),
              ),
            FilledButton(
              onPressed: () {
                final err = validateName(controller.text);
                if (err != null) {
                  setD(() => error = err);
                  return;
                }
                Navigator.pop(ctx, controller.text.trim());
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (newBase == null || newBase == base || !mounted) return;
    final newPath = '${parentPath(file.path)}/$newBase$ext';
    if (await File(newPath).exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Ya existe un archivo con ese nombre')));
      }
      return;
    }
    final result = await FileOps.renameFile(file.path, newPath);
    if (!mounted) return;
    if (result.success) {
      await FavoritesService.instance.rename(file.path, newPath);
      setState(() {
        _changed = true;
        if (_selected.remove(file.path)) _selected.add(newPath);
        _files[_index] = File(newPath);
      });
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('No se pudo renombrar: ${result.error ?? ''}')));
    }
  }

  void _toggleSlideshow() {
    setState(() => _slideshowActive = !_slideshowActive);
    if (_slideshowActive) {
      _scheduleSlideshowStep();
    } else {
      _slideshowTimer?.cancel();
    }
  }

  Future<void> _pickSlideshowSpeed() async {
    final options = <double>[0.5, 1, 1.5, 2, 3, 5, 8, 10];
    final chosen = await showDialog<double>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Segundos entre imágenes'),
        children: [
          for (final s in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s),
              child: Text('${s.toStringAsFixed(s == s.roundToDouble() ? 0 : 1)}s'),
            ),
        ],
      ),
    );
    if (chosen != null) {
      await SettingsService.instance.setSlideshowSeconds(chosen);
      if (_slideshowActive) _scheduleSlideshowStep();
    }
  }

  /// Programa el siguiente avance automático. Solo avanza mientras se está
  /// mirando una imagen: si el elemento actual es un video, se espera a que
  /// termine solo (ya avanza automáticamente por su cuenta al acabar).
  void _scheduleSlideshowStep() {
    _slideshowTimer?.cancel();
    if (!_slideshowActive || _files.isEmpty) return;
    final current = _files[_index.clamp(0, _files.length - 1)];
    if (isVideoFile(current.path)) {
      // Durante la presentación se saltan los videos y se sigue con la
      // próxima imagen (si ya no quedan más, se detiene).
      if (_index < _files.length - 1) {
        _slideshowTimer = Timer(const Duration(milliseconds: 120), () {
          if (!mounted || !_slideshowActive) return;
          _pageController.nextPage(
              duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
        });
      } else {
        setState(() => _slideshowActive = false);
      }
      return;
    }
    final seconds = SettingsService.instance.slideshowSeconds;
    _slideshowTimer = Timer(Duration(milliseconds: (seconds * 1000).round()), () {
      if (!mounted || !_slideshowActive) return;
      if (_index < _files.length - 1) {
        _pageController.nextPage(duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
      } else {
        setState(() => _slideshowActive = false);
      }
    });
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
    // Por si algún video de acá adentro cambió el brillo de la app, se
    // restaura el brillo normal del sistema al salir del visor.
    try {
      ScreenBrightness().resetScreenBrightness();
    } catch (_) {}
    super.dispose();
  }

  void _toggleSelectCurrent() {
    if (_files.isEmpty) return;
    final path = _files[_index].path;
    setState(() {
      if (_selected.contains(path)) {
        _selected.remove(path);
      } else {
        _selected.add(path);
      }
    });
  }

  Future<void> _moveSelectedOrCurrent() async {
    if (_files.isEmpty) return;
    final targets = _selected.isNotEmpty
        ? _files.where((f) => _selected.contains(f.path)).toList()
        : [_files[_index]];

    final dest = await showMovePickerSheet(context, startPath: rootStoragePath);
    if (dest == null) return;

    final succeeded = <String>{};
    var errors = 0;
    for (final file in targets) {
      final newPath = '$dest/${folderName(file.path)}';
      final result = await FileOps.moveFile(file.path, newPath);
      if (result.success) {
        succeeded.add(file.path);
      } else {
        errors++;
      }
    }
    if (!mounted) return;

    final currentPath = _files[_index].path;
    setState(() {
      if (succeeded.isNotEmpty) _changed = true;
      _files.removeWhere((f) => succeeded.contains(f.path));
      _selected.removeWhere((p) => succeeded.contains(p));
      if (_files.isNotEmpty) {
        final stillIdx = _files.indexWhere((f) => f.path == currentPath);
        _index = stillIdx != -1 ? stillIdx : _index.clamp(0, _files.length - 1);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients && _files.isNotEmpty) {
        _pageController.jumpToPage(_index);
      }
    });

    if (succeeded.length > 1) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${succeeded.length} elementos movidos a ${folderName(dest)}')));
    } else if (succeeded.length == 1) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Movido a ${folderName(dest)}')));
    }
    if (errors > 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$errors elemento(s) no se pudieron mover')));
    }
    if (_files.isEmpty) Navigator.pop(context, true);
  }

  Future<void> _deleteSelectedOrCurrent() async {
    if (_files.isEmpty) return;
    final targets = _selected.isNotEmpty
        ? _files.where((f) => _selected.contains(f.path)).toList()
        : [_files[_index]];

    var totalBytes = 0;
    for (final f in targets) {
      try {
        totalBytes += await f.length();
      } catch (_) {}
    }
    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar'),
        content: Text(
          (targets.length == 1
                  ? '¿Eliminar "${folderName(targets.first.path)}"? No se puede deshacer.'
                  : '¿Eliminar ${targets.length} elementos seleccionados? No se puede deshacer.') +
              '\n\nPeso: ${formatBytes(totalBytes)}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirm != true) return;

    final succeeded = <String>{};
    var errors = 0;
    for (final file in targets) {
      final result = await FileOps.deleteFile(file.path);
      if (result.success) {
        succeeded.add(file.path);
      } else {
        errors++;
      }
    }
    if (!mounted) return;

    final currentPath = _files[_index].path;
    setState(() {
      if (succeeded.isNotEmpty) _changed = true;
      _files.removeWhere((f) => succeeded.contains(f.path));
      _selected.removeWhere((p) => succeeded.contains(p));
      if (_files.isNotEmpty) {
        final stillIdx = _files.indexWhere((f) => f.path == currentPath);
        _index = stillIdx != -1 ? stillIdx : _index.clamp(0, _files.length - 1);
      }
    });
    if (errors > 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$errors elemento(s) no se pudieron eliminar')));
    }
    if (_files.isEmpty) Navigator.pop(context, true);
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
                'Tenés ${_selected.length} elemento(s) seleccionados para mover o '
                'borrar. Si salís, se pierde esa selección.',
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
                _changed = true; // para que la grilla actualice el corazón al volver
                if (mounted) setState(() {});
              },
            ),
            if (!isVideoFile(current.path))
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
                    : 'Presentación automática (mantené presionado para elegir velocidad)',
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
            if (!isVideoFile(current.path))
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

class _InlineImagePage extends StatefulWidget {
  final File file;
  final bool active;
  const _InlineImagePage({required this.file, required this.active});

  @override
  State<_InlineImagePage> createState() => _InlineImagePageState();
}

class _InlineImagePageState extends State<_InlineImagePage> {
  final TransformationController _zoomController = TransformationController();
  bool _isZoomed = false;

  @override
  void didUpdateWidget(covariant _InlineImagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Si esta página deja de ser la que se está viendo (se deslizó a otra),
    // se restablece el zoom: así, si volvés a esta foto más tarde, no
    // aparece todavía agrandada tal como la dejaste.
    if (oldWidget.active && !widget.active && _isZoomed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resetZoom();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _zoomController.addListener(_onZoomChanged);
  }

  @override
  void dispose() {
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    super.dispose();
  }

  void _onZoomChanged() {
    final zoomed = _zoomController.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
      context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(!zoomed);
    }
  }

  void _resetZoom() => _zoomController.value = Matrix4.identity();

  // Cambio instantáneo: mientras el PageView anima, ignora los toques, y por
  // eso no se podía volver a tocar ni hacer zoom enseguida.
  void _goAdjacent(bool forward) {
    final page = context.findAncestorStateOfType<_MediaViewerScreenState>();
    if (page == null) return;
    final target = page._index + (forward ? 1 : -1);
    if (target < 0 || target >= page._files.length) return;
    page._pageController.jumpToPage(target);
  }

  // Mientras haya más de un dedo en pantalla (pellizco para zoom), se
  // bloquea el deslizamiento del visor: si no, el gesto de acercar/alejar
  // se confunde con "pasar a la foto siguiente" y la imagen se corre.
  void _onInteractionStart(ScaleStartDetails details) {
    if (details.pointerCount >= 2) {
      context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(false);
    }
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(!_isZoomed);
  }

  Offset _doubleTapPosition = Offset.zero;

  void _handleDoubleTap() {
    if (_isZoomed) {
      _resetZoom();
      return;
    }
    const targetScale = 3.0;
    final x = -_doubleTapPosition.dx * (targetScale - 1);
    final y = -_doubleTapPosition.dy * (targetScale - 1);
    _zoomController.value = Matrix4.identity()
      ..translate(x, y)
      ..scale(targetScale);
  }

  Future<void> _showImageInfo() async {
    int bytes = 0;
    try {
      bytes = (await widget.file.stat()).size;
    } catch (_) {}
    String dimensions = 'Desconocidas';
    try {
      final data = await widget.file.readAsBytes();
      final codec = await ui.instantiateImageCodec(data);
      final frame = await codec.getNextFrame();
      dimensions = '${frame.image.width} x ${frame.image.height} px';
    } catch (_) {}
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(folderName(widget.file.path)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tamaño: ${formatBytes(bytes)}'),
            const SizedBox(height: 8),
            Text('Medidas: $dimensions'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPng = widget.file.path.toLowerCase().endsWith('.png');
    return Stack(
      children: [
        GestureDetector(
          onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
          onDoubleTap: _handleDoubleTap,
          child: InteractiveViewer(
            transformationController: _zoomController,
            minScale: 1.0,
            maxScale: 6.0,
            onInteractionStart: _onInteractionStart,
            onInteractionEnd: _onInteractionEnd,
            child: Center(
              child: isPng
                  // Fondo simple parejo detrás de PNG con transparencia (para
                  // poder ubicar sus bordes), sin intentar calzar el tamaño
                  // exacto del contenedor pixel a pixel: eso era lo que
                  // dejaba una línea fina de artefacto en el borde.
                  ? ColoredBox(
                      color: const Color(0xFF9E9E9E),
                      child: Image.file(widget.file),
                    )
                  : Image.file(widget.file),
            ),
          ),
        ),
        // Zonas laterales: un toque pasa a la foto/video siguiente o anterior.
        // Se desactivan mientras hay zoom para no interrumpir el paneo.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.of(context).size.width * 0.22,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _isZoomed ? null : () => _goAdjacent(false),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.of(context).size.width * 0.22,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _isZoomed ? null : () => _goAdjacent(true),
          ),
        ),
        if (_isZoomed)
          Positioned(
            bottom: 24,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                onPressed: _resetZoom,
                style: FilledButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.zoom_out_map, size: 18),
                label: const Text('Restablecer zoom'),
              ),
            ),
          ),
        // El ícono de información va al final para quedar dibujado (y
        // "tocable") por encima de las zonas laterales; antes estaba antes
        // que ellas y el toque lo interceptaba la navegación.
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            icon: const Icon(Icons.info_outline, color: Colors.white),
            tooltip: 'Información',
            onPressed: _showImageInfo,
          ),
        ),
      ],
    );
  }
}

class _InlineVideoPage extends StatefulWidget {
  final File file;
  final bool active;
  const _InlineVideoPage({required this.file, required this.active});

  @override
  State<_InlineVideoPage> createState() => _InlineVideoPageState();
}

class _InlineVideoPageState extends State<_InlineVideoPage> {
  VideoPlayerController? _controller;
  bool _ready = false;
  String? _errorMessage;

  late double _speed;
  late double _holdSpeed;
  late BoxFit _fit;
  late bool _looping;
  late bool _muted;
  late double _volume;
  double _brightness = -1;

  bool _showVolumePanel = false;
  bool _showBrightnessPanel = false;
  double? _scrubPreviewMs;
  bool _fastForwarding = false;
  bool _rewinding = false;
  ValueNotifier<int>? _pauseRequests;

  void _pauseForTool() => _controller?.pause();
  Timer? _rewindTimer;

  double? _seekBubbleSeconds; // si no es null, muestra el "+10s"/"-10s" a un lado
  bool _seekBubbleLeft = false;
  Timer? _seekBubbleTimer;

  final TransformationController _zoomController = TransformationController();
  bool _isZoomed = false;

  static const List<double> _speeds = [
    0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0,
    3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0,
  ];

  static const List<BoxFit> _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];

  @override
  void initState() {
    super.initState();
    final s = SettingsService.instance;
    _speed = s.videoSpeed;
    _holdSpeed = s.holdSpeed;
    _fit = _fits[s.videoFitIndex.clamp(0, _fits.length - 1)];
    _looping = s.videoLoop;
    _muted = s.videoMuted;
    _volume = s.videoVolume;
    _brightness = s.videoBrightness;
    _zoomController.addListener(_onZoomChanged);
    _pauseRequests = context.findAncestorStateOfType<_MediaViewerScreenState>()?.pauseRequests;
    _pauseRequests?.addListener(_pauseForTool);
    _init();
  }

  void _onZoomChanged() {
    final zoomed = _zoomController.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
      context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(!zoomed);
    }
  }

  void _resetZoom() => _zoomController.value = Matrix4.identity();

  // Cambio instantáneo: mientras el PageView anima, ignora los toques, y por
  // eso no se podía volver a tocar ni hacer zoom enseguida.
  void _goAdjacent(bool forward) {
    final page = context.findAncestorStateOfType<_MediaViewerScreenState>();
    if (page == null) return;
    final target = page._index + (forward ? 1 : -1);
    if (target < 0 || target >= page._files.length) return;
    page._pageController.jumpToPage(target);
  }

  Future<void> _init() async {
    final controller = VideoPlayerController.file(widget.file);
    _controller = controller;
    try {
      await controller.initialize();
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'No se pudo reproducir este video.\n$e');
      return;
    }
    if (!mounted) return;
    if (controller.value.hasError) {
      setState(() => _errorMessage =
          'No se pudo reproducir este video.\n${controller.value.errorDescription ?? ''}');
      return;
    }
    controller.addListener(_onTick);
    controller.setLooping(_looping);
    controller.setPlaybackSpeed(_speed);
    controller.setVolume(_muted ? 0 : _volume);
    if (_brightness >= 0) {
      try {
        await ScreenBrightness().setScreenBrightness(_brightness);
      } catch (_) {}
    }
    setState(() => _ready = true);
    if (widget.active) controller.play();
  }

  bool _autoNextTriggered = false;

  /// Por defecto, al terminar un video pasa al siguiente automáticamente
  /// (a menos que esté en modo repetir). Ya no hace falta activarlo cada vez.
  ///
  /// Se exige una duración mínima real (más de medio segundo) antes de
  /// considerar "terminado": algunos videos dañados o con códecs no
  /// soportados reportan una duración casi cero apenas se abren, y sin este
  /// resguardo la app los interpretaba como "ya terminados" y pasaba sola al
  /// siguiente sin darle chance de reproducirse ni avisar del problema.
  void _onTick() {
    final c = _controller;
    if (c == null || !_ready) return;
    if (c.value.hasError && _errorMessage == null) {
      setState(() => _errorMessage =
          'No se pudo reproducir este video.\n${c.value.errorDescription ?? ''}');
      return;
    }
    if (!_looping &&
        !_autoNextTriggered &&
        c.value.duration.inMilliseconds > 500 &&
        c.value.position >= c.value.duration) {
      _autoNextTriggered = true;
      final page = context.findAncestorStateOfType<_MediaViewerScreenState>();
      page?._pageController.nextPage(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void didUpdateWidget(covariant _InlineVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resetZoom();
      });
    }
    final c = _controller;
    if (c == null || !_ready) return;
    if (widget.active) {
      c.play();
    } else {
      c.pause();
    }
  }

  @override
  void dispose() {
    _seekBubbleTimer?.cancel();
    _rewindTimer?.cancel();
    _pauseRequests?.removeListener(_pauseForTool);
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final c = _controller;
    if (c == null) return;
    setState(() => c.value.isPlaying ? c.pause() : c.play());
  }

  void _setSpeed(double speed) {
    setState(() => _speed = speed);
    _controller?.setPlaybackSpeed(speed);
    SettingsService.instance.setVideoPlayerPrefs(speed: speed);
  }

  void _cycleFit() {
    final idx = _fits.indexOf(_fit);
    final next = _fits[(idx + 1) % _fits.length];
    setState(() => _fit = next);
    SettingsService.instance.setVideoPlayerPrefs(fitIndex: _fits.indexOf(next));
  }

  String get _fitLabel => switch (_fit) {
        BoxFit.contain => 'Ajustar',
        BoxFit.cover => 'Rellenar',
        BoxFit.fill => 'Estirar',
        _ => 'Ajustar',
      };

  void _toggleLoop() {
    setState(() => _looping = !_looping);
    _controller?.setLooping(_looping);
    SettingsService.instance.setVideoPlayerPrefs(loop: _looping);
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _controller?.setVolume(_muted ? 0 : _volume);
    SettingsService.instance.setVideoPlayerPrefs(muted: _muted);
  }

  void _setVolume(double v) {
    setState(() {
      _volume = v;
      _muted = v <= 0;
    });
    _controller?.setVolume(_muted ? 0 : v);
  }

  void _toggleVolumePanel() {
    setState(() {
      _showVolumePanel = !_showVolumePanel;
      if (_showVolumePanel) _showBrightnessPanel = false;
    });
  }

  Future<void> _toggleBrightnessPanel() async {
    if (!_showBrightnessPanel && _brightness < 0) {
      try {
        _brightness = await ScreenBrightness().current;
      } catch (_) {
        _brightness = 0.5;
      }
    }
    if (!mounted) return;
    setState(() {
      _showBrightnessPanel = !_showBrightnessPanel;
      if (_showBrightnessPanel) _showVolumePanel = false;
    });
  }

  Future<void> _setBrightness(double v) async {
    setState(() => _brightness = v);
    try {
      await ScreenBrightness().setScreenBrightness(v);
    } catch (_) {}
  }

  void _seekBy(Duration delta, {required bool fromLeft}) {
    final c = _controller;
    if (c == null) return;
    final target = c.value.position + delta;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > c.value.duration ? c.value.duration : target);
    c.seekTo(clamped);
    _seekBubbleTimer?.cancel();
    setState(() {
      _seekBubbleSeconds = delta.inSeconds.toDouble();
      _seekBubbleLeft = fromLeft;
    });
    _seekBubbleTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _seekBubbleSeconds = null);
    });
  }

  /// Mantener presionado el lado derecho: adelanta a 2x mientras se sostiene
  /// el dedo, y vuelve a la velocidad normal al soltar.
  void _startFastForward() {
    final c = _controller;
    if (c == null || _fastForwarding) return;
    setState(() => _fastForwarding = true);
    c.setPlaybackSpeed(_holdSpeed);
  }

  void _stopFastForward() {
    final c = _controller;
    if (c == null || !_fastForwarding) return;
    setState(() => _fastForwarding = false);
    c.setPlaybackSpeed(_speed);
  }

  /// Mantener presionado el lado izquierdo: como el reproductor no admite
  /// reproducir "hacia atrás", se simula retrocediendo de a saltos chicos
  /// varias veces por segundo mientras se sostiene el dedo.
  void _startRewind() {
    final c = _controller;
    if (c == null || _rewinding) return;
    setState(() => _rewinding = true);
    _rewindTimer?.cancel();
    _rewindTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final ctrl = _controller;
      if (ctrl == null) return;
      final target = ctrl.value.position - Duration(milliseconds: (200 * _holdSpeed).round());
      ctrl.seekTo(target < Duration.zero ? Duration.zero : target);
    });
  }

  void _stopRewind() {
    _rewindTimer?.cancel();
    _rewindTimer = null;
    if (_rewinding) setState(() => _rewinding = false);
  }

  String get _sizeLabel {
    try {
      return formatBytes(widget.file.lengthSync());
    } catch (_) {
      return '—';
    }
  }

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String get _dateLabel {
    try {
      final d = widget.file.statSync().modified;
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
    } catch (_) {
      return '—';
    }
  }

  void _showInfo() {
    final controller = _controller;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Información del video'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nombre: ${folderName(widget.file.path)}'),
            const SizedBox(height: 8),
            Text('Tamaño: $_sizeLabel'),
            const SizedBox(height: 8),
            Text('Fecha: ${_dateLabel}'),
            if (_ready && controller != null) ...[
              const SizedBox(height: 8),
              Text('Duración: ${controller.value.duration}'),
              const SizedBox(height: 8),
              Text(
                  'Resolución: ${controller.value.size.width.toInt()}x${controller.value.size.height.toInt()}'),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  Widget _compactIcon(IconData icon, String tooltip, VoidCallback onPressed, {Color? color}) {
    return IconButton(
      icon: Icon(icon, color: color ?? Colors.white),
      tooltip: tooltip,
      iconSize: 22,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(),
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }

  Widget _verticalPanel({
    required Widget icon,
    required double value,
    required ValueChanged<double> onChanged,
    ValueChanged<double>? onChangeEnd,
  }) {
    return Container(
      width: 36,
      height: 150,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          icon,
          Expanded(
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: value.clamp(0, 1),
                  min: 0,
                  max: 1,
                  activeColor: Colors.deepPurpleAccent,
                  inactiveColor: Colors.white24,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.white54, size: 40),
              const SizedBox(height: 12),
              Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _goAdjacent(true),
                icon: const Icon(Icons.skip_next),
                label: const Text('Siguiente'),
              ),
            ],
          ),
        ),
      );
    }
    if (!_ready || controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Stack(
      children: [
        Center(
          child: InteractiveViewer(
            transformationController: _zoomController,
            minScale: 1.0,
            maxScale: 6.0,
            onInteractionStart: (details) {
              if (details.pointerCount >= 2) {
                context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(false);
              }
            },
            onInteractionEnd: (details) {
              context.findAncestorStateOfType<_MediaViewerScreenState>()?.setPagingEnabled(!_isZoomed);
            },
            child: GestureDetector(
              onTap: _togglePlay,
              child: SizedBox.expand(
                child: FittedBox(
                  fit: _fit,
                  child: SizedBox(
                    width: controller.value.size.width,
                    height: controller.value.size.height,
                    child: VideoPlayer(controller),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Zonas invisibles a los lados para doble-toque: retroceder (izquierda)
        // y adelantar (derecha) 10 segundos, sin interferir con el tap central
        // de pausar/reproducir.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.of(context).size.width * 0.3,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _isZoomed ? null : () => _goAdjacent(false),
            onDoubleTap: () => _seekBy(const Duration(seconds: -10), fromLeft: true),
            onLongPressStart: (_) => _startRewind(),
            onLongPressEnd: (_) => _stopRewind(),
            onLongPressCancel: _stopRewind,
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.of(context).size.width * 0.3,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _isZoomed ? null : () => _goAdjacent(true),
            onDoubleTap: () => _seekBy(const Duration(seconds: 10), fromLeft: false),
            onLongPressStart: (_) => _startFastForward(),
            onLongPressEnd: (_) => _stopFastForward(),
            onLongPressCancel: _stopFastForward,
          ),
        ),
        if (_fastForwarding || _rewinding)
          Positioned(
            left: _rewinding ? 24 : null,
            right: _fastForwarding ? 24 : null,
            top: 0,
            bottom: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_rewinding ? Icons.fast_rewind : Icons.fast_forward, color: Colors.white),
                    const SizedBox(width: 6),
                    Text('${_holdSpeed.toStringAsFixed(_holdSpeed == _holdSpeed.roundToDouble() ? 0 : 1)}x',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
        if (_seekBubbleSeconds != null)
          Positioned(
            left: _seekBubbleLeft ? 24 : null,
            right: _seekBubbleLeft ? null : 24,
            top: 0,
            bottom: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_seekBubbleLeft ? Icons.fast_rewind : Icons.fast_forward, color: Colors.white),
                    const SizedBox(width: 6),
                    Text('${_seekBubbleSeconds!.abs().round()}s', style: const TextStyle(color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
        if (_isZoomed)
          Positioned(
            bottom: 110,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                onPressed: _resetZoom,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.black54,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                icon: const Icon(Icons.zoom_out_map, size: 18),
                label: const Text('Restablecer zoom'),
              ),
            ),
          ),
        Positioned(
          top: 8,
          right: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(20)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _compactIcon(
                  _muted || _volume <= 0 ? Icons.volume_off : Icons.volume_up,
                  'Silenciar',
                  _toggleMute,
                  color: _muted ? Colors.deepPurpleAccent : Colors.white,
                ),
                _compactIcon(Icons.tune, 'Volumen', _toggleVolumePanel,
                    color: _showVolumePanel ? Colors.deepPurpleAccent : Colors.white),
                _compactIcon(Icons.brightness_6, 'Brillo', _toggleBrightnessPanel,
                    color: _showBrightnessPanel ? Colors.deepPurpleAccent : Colors.white),
                _compactIcon(_looping ? Icons.repeat_on : Icons.repeat, 'Repetir este video', _toggleLoop,
                    color: _looping ? Colors.deepPurpleAccent : Colors.white),
                _compactIcon(Icons.aspect_ratio, 'Ajuste de imagen: $_fitLabel', _cycleFit),
                _compactIcon(
                  Icons.screen_rotation,
                  'Ver en horizontal',
                  () => context.findAncestorStateOfType<_MediaViewerScreenState>()?.toggleLandscape(),
                  color: (context.findAncestorStateOfType<_MediaViewerScreenState>()?._landscapeForced ??
                          false)
                      ? Colors.deepPurpleAccent
                      : Colors.white,
                ),
                // Este ícono ya no cambia la velocidad normal (eso se hace
                // tocando "x1" abajo a la derecha): ahora elige a qué
                // velocidad avanza el video al MANTENER presionado el lado
                // derecho o izquierdo.
                PopupMenuButton<double>(
                  icon: const Icon(Icons.fast_forward, color: Colors.white, size: 22),
                  tooltip: 'Velocidad al mantener presionado',
                  initialValue: _holdSpeed,
                  onSelected: (v) {
                    setState(() => _holdSpeed = v);
                    SettingsService.instance.setHoldSpeed(v);
                  },
                  itemBuilder: (ctx) => _speeds
                      .where((s) => s > 1)
                      .map((s) => PopupMenuItem(value: s, child: Text('${s}x al mantener')))
                      .toList(),
                ),
                _compactIcon(
                  Icons.drive_file_rename_outline,
                  'Renombrar video',
                  () => context.findAncestorStateOfType<_MediaViewerScreenState>()?.renameCurrent(),
                ),
                _compactIcon(Icons.info_outline, 'Información', _showInfo),
              ],
            ),
          ),
        ),
        if (_showVolumePanel)
          Positioned(
            top: 56,
            right: 44,
            child: _verticalPanel(
              icon: Icon(_muted || _volume <= 0 ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white, size: 16),
              value: _muted ? 0 : _volume,
              onChanged: _setVolume,
              onChangeEnd: (v) => SettingsService.instance
                  .setVideoPlayerPrefs(volume: _volume, muted: _muted),
            ),
          ),
        if (_showBrightnessPanel)
          Positioned(
            top: 56,
            right: 44,
            child: _verticalPanel(
              icon: const Icon(Icons.brightness_6, color: Colors.white, size: 16),
              value: _brightness < 0 ? 0.5 : _brightness,
              onChanged: (v) => _setBrightness(v),
              onChangeEnd: (v) =>
                  SettingsService.instance.setVideoPlayerPrefs(brightness: v),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder(
                    valueListenable: controller,
                    builder: (context, value, _) {
                      final pos = value.position;
                      final dur = value.duration;
                      final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
                      final sliderMs = (_scrubPreviewMs ?? pos.inMilliseconds.toDouble())
                          .clamp(0, maxMs)
                          .toDouble();
                      return Row(
                        children: [
                          Text(_fmtDuration(Duration(milliseconds: sliderMs.round())),
                              style: const TextStyle(color: Colors.white, fontSize: 11)),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: sliderMs,
                                min: 0,
                                max: maxMs,
                                activeColor: Colors.deepPurple,
                                inactiveColor: Colors.white24,
                                // Solo actualiza el número en pantalla mientras se
                                // arrastra: recién busca la posición real al
                                // soltar, para no trabar el video con un seekTo
                                // en cada píxel de movimiento del dedo.
                                onChanged: (v) => setState(() => _scrubPreviewMs = v),
                                onChangeEnd: (v) {
                                  controller.seekTo(Duration(milliseconds: v.round()));
                                  setState(() => _scrubPreviewMs = null);
                                },
                              ),
                            ),
                          ),
                          Text(_fmtDuration(dur), style: const TextStyle(color: Colors.white, fontSize: 11)),
                        ],
                      );
                    },
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                        ),
                        onPressed: _togglePlay,
                      ),
                      const Spacer(),
                      PopupMenuButton<double>(
                        tooltip: 'Velocidad de reproducción',
                        initialValue: _speed,
                        onSelected: _setSpeed,
                        itemBuilder: (ctx) =>
                            _speeds.map((s) => PopupMenuItem(value: s, child: Text('${s}x'))).toList(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          child: Text('${_speed}x',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
