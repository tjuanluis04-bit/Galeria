// ignore_for_file: invalid_use_of_protected_member
part of '../media_viewer_screen.dart';

extension _ViewerSlideshow on _MediaViewerScreenState {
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
}
