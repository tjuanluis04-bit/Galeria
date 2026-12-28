part of '../media_viewer_screen.dart';

class _InlineVideoPage extends StatefulWidget {
  final File file;
  final bool active;
  const _InlineVideoPage({required this.file, required this.active});

  @override
  State<_InlineVideoPage> createState() => _InlineVideoPageState();
}

const List<BoxFit> _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];


const List<double> _speeds = [
    0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0,
    3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0,
  ];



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
        await ScreenBrightness.instance.setApplicationScreenBrightness(_brightness);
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
                                // arrastra: solo busca la posición real al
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
