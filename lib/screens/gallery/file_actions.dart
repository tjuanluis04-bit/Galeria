// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryFileActions on _GalleryScreenState {
  // ---------- Crear / renombrar / borrar carpetas ----------

  Future<void> _createFolder() async {
    final name = await _promptValidatedName(title: 'Nueva carpeta');
    if (name == null || name.trim().isEmpty) return;
    final newPath = '$_currentRoot/${name.trim()}';
    if (await Directory(newPath).exists()) {
      _showSnack('Ya existe una carpeta con ese nombre');
      return;
    }
    final result = await FileOps.createDir(newPath);
    if (result.success) {
      _load();
    } else {
      _showSnack('Error al crear la carpeta: ${result.error}');
    }
  }

  /// Pide un nombre y NO deja aceptar uno con caracteres que Android rechaza
  /// (| * ? : < > " \\ / % $): muestra el motivo en el mismo cuadro, en vez
  /// de intentar renombrar y terminar en un error técnico.
  Future<String?> _promptValidatedName({required String title, String? initial}) {
    final controller = TextEditingController(text: initial ?? '');
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(errorText: error, errorMaxLines: 4),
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
              child: const Text('Aceptar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _renameFolder(Directory dir) async {
    final currentName = folderName(dir.path);
    final name = await _promptValidatedName(title: 'Renombrar carpeta', initial: currentName);
    if (name == null || name.trim().isEmpty || name.trim() == currentName) return;
    final newPath = '${parentPath(dir.path)}/${name.trim()}';
    final result = await FileOps.renameDir(dir.path, newPath);
    if (result.success) {
      await CategoryService.instance.renameFolder(dir.path, newPath);
      await QuickAccessService.instance.renameFolder(dir.path, newPath);
      await FavoritesService.instance.moved(dir.path, newPath);
      await SettingsService.instance.moveFolder(dir.path, newPath);
      FolderStatsService.instance.invalidate(dir.path);
      FolderStatsService.instance.invalidate(newPath);
      if (!mounted) return;
      // Si es la carpeta abierta, la pantalla pasa a la ruta nueva.
      if (dir.path == _currentRoot) _currentRoot = newPath;
      _clearSelection();
      _load();
    } else {
      _showSnack('Error al renombrar: ${result.error}');
    }
  }

  /// Renombra un archivo (conserva la extensión).
  Future<void> _renameFile(String path) async {
    final fullName = folderName(path);
    final dot = fullName.lastIndexOf('.');
    final base = dot > 0 ? fullName.substring(0, dot) : fullName;
    final ext = dot > 0 ? fullName.substring(dot) : '';
    final name = await _promptValidatedName(title: 'Renombrar video', initial: base);
    if (name == null || name.isEmpty || name == base) return;
    final newPath = '${parentPath(path)}/$name$ext';
    if (await File(newPath).exists()) {
      _showSnack('Ya existe un archivo con ese nombre');
      return;
    }
    final result = await FileOps.renameFile(path, newPath);
    if (result.success) {
      await FavoritesService.instance.rename(path, newPath);
      _clearSelection();
      _load();
    } else {
      _showSnack('Error al renombrar: ${result.error}');
    }
  }

  Future<void> _deleteFolder(Directory dir) async {
    final bytes = await _totalBytes(const [], [dir.path]);
    final confirm = await _confirm(
        '¿Eliminar la carpeta "${folderName(dir.path)}" y todo su contenido?\n\nPeso: ${formatBytes(bytes)}');
    if (confirm != true || !mounted) return;
    final job = FileJob();
    final result = await runWithProgress(context, 'Eliminando…', job, () => job.delete([dir.path]));
    if (result.done.containsKey(dir.path)) {
      await CategoryService.instance.forgetFolder(dir.path);
      await QuickAccessService.instance.forgetFolder(dir.path);
    }
    FolderStatsService.instance.invalidate(dir.path);
    if (!mounted) return;
    // Si se eliminó la carpeta abierta, se vuelve a la anterior (que se recarga).
    if (dir.path == _currentRoot && result.done.containsKey(dir.path)) {
      Navigator.pop(context);
      return;
    }
    _load();
    if (result.errors > 0) _showSnack('No se pudo eliminar la carpeta');
  }

  Future<void> _deleteSelected() async {
    final total = _selectedFiles.length + _selectedFolders.length;
    final bytes = await _totalBytes(_selectedFiles, _selectedFolders);
    final confirm = await _confirm(
      '¿Eliminar $total elemento(s)'
      '${_selectedFolders.isNotEmpty ? " (incluye carpetas completas con su contenido)" : ""}? '
      'Esta acción no se puede deshacer.\n\nPeso total: ${formatBytes(bytes)}',
    );
    if (confirm != true || !mounted) return;
    final folders = _selectedFolders.toSet();
    final job = FileJob();
    final result = await runWithProgress(
        context, 'Eliminando…', job, () => job.delete([..._selectedFiles, ...folders]));
    for (final p in result.done.keys.where(folders.contains)) {
      await CategoryService.instance.forgetFolder(p);
      await QuickAccessService.instance.forgetFolder(p);
    }
    if (!mounted) return;
    _clearSelection();
    _load();
    if (job.cancelled) {
      _showSnack('Cancelado. Lo que ya se eliminó no se puede recuperar.');
    } else if (result.errors > 0) {
      _showSnack('${result.errors} elemento(s) no se pudieron eliminar');
    }
  }

  Future<void> _moveSelected() async {
    final dest = await showMovePickerSheet(context, startPath: rootStoragePath);
    if (dest == null || !mounted) return;
    final folders = _selectedFolders.toSet();
    final job = FileJob();
    final result = await runWithProgress(
        context, 'Moviendo…', job, () => job.move([..._selectedFiles, ...folders], dest));
    for (final e in result.done.entries) {
      await FavoritesService.instance.moved(e.key, e.value);
      if (folders.contains(e.key)) {
        await CategoryService.instance.renameFolder(e.key, e.value);
        await QuickAccessService.instance.renameFolder(e.key, e.value);
        await SettingsService.instance.moveFolder(e.key, e.value);
      }
    }
    if (!mounted) return;
    _clearSelection();
    _load();
    if (job.cancelled) {
      _showSnack('Cancelado. Se movieron ${result.done.length} elemento(s).');
    } else if (result.errors > 0) {
      _showSnack(job.reason ?? '${result.errors} elemento(s) no se pudieron mover');
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool?> _confirm(String message) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
  }

  Future<String?> _promptText({required String title, String? hint, String? initial}) {
    final controller = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Aceptar')),
        ],
      ),
    );
  }

  void _openViewer(int index) async {
    final files = _filteredMedia;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MediaViewerScreen(files: files, initialIndex: index),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _openBackup() async {
    if (!await showBackupDialog(context)) return;
    await SettingsService.instance.load();
    await CategoryService.instance.load();
    await QuickAccessService.instance.load();
    await FavoritesService.instance.reload();
    if (!mounted) return;
    setState(() => _selectedGroup = 'Todas');
    _load();
  }
}
