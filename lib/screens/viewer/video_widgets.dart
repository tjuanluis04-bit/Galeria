// ignore_for_file: invalid_use_of_protected_member
part of '../media_viewer_screen.dart';

extension _ViewerVideoWidgets on _InlineVideoPageState {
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
}
