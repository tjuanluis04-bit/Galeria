part of '../media_viewer_screen.dart';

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
    // se restablece el zoom: así, si vuelves a esta foto más tarde, no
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
                      child: ViewerPhoto(file: widget.file),
                    )
                  : ViewerPhoto(file: widget.file),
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
