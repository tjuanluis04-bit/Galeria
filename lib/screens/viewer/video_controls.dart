// ignore_for_file: invalid_use_of_protected_member
part of '../media_viewer_screen.dart';

extension _ViewerVideoControls on _InlineVideoPageState {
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
        _brightness = await ScreenBrightness.instance.application;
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
      await ScreenBrightness.instance.setApplicationScreenBrightness(v);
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
}
