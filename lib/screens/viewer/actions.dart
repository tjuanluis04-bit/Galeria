// ignore_for_file: invalid_use_of_protected_member
part of '../media_viewer_screen.dart';

extension _ViewerActions on _MediaViewerScreenState {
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
    if (dest == null || !mounted) return;

    final job = FileJob();
    final result = await runWithProgress(
        context, 'Moviendo…', job, () => job.move([for (final f in targets) f.path], dest));
    for (final e in result.done.entries) {
      await FavoritesService.instance.moved(e.key, e.value);
    }
    final succeeded = result.done.keys.toSet();
    final errors = result.errors;
    if (!mounted) return;
    if (job.cancelled) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Movimiento cancelado')));
    }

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
    if (confirm != true || !mounted) return;

    final job = FileJob();
    final result = await runWithProgress(
        context, 'Eliminando…', job, () => job.delete([for (final f in targets) f.path]));
    final succeeded = result.done.keys.toSet();
    final errors = result.errors;
    if (!mounted) return;
    if (job.cancelled) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Eliminación cancelada')));
    }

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
}
