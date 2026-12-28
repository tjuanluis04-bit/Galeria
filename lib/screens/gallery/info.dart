// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryInfo on _GalleryScreenState {
  /// Suma el peso de archivos sueltos y de carpetas completas (con todo lo
  /// que tengan adentro), para mostrarlo antes de borrar.
  Future<int> _totalBytes(Iterable<String> files, Iterable<String> folders) async {
    var total = 0;
    for (final f in files) {
      try {
        total += await File(f).length();
      } catch (_) {}
    }
    for (final d in folders) {
      try {
        await for (final e in Directory(d).list(recursive: true, followLinks: false)) {
          if (e is File) {
            try {
              total += await e.length();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return total;
  }

  /// Información de lo seleccionado: para carpetas, peso + cantidad de videos
  /// e imágenes (con todo lo que tengan adentro); para fotos/videos, el peso.
  Future<void> _showSelectionInfo() async {
    var folderBytes = 0, images = 0, videos = 0;
    for (final d in _selectedFolders) {
      try {
        await for (final e in Directory(d).list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          if (isImageFile(e.path)) {
            images++;
          } else if (isVideoFile(e.path)) {
            videos++;
          } else {
            continue;
          }
          try {
            folderBytes += await e.length();
          } catch (_) {}
        }
      } catch (_) {}
    }
    final fileBytes = await _totalBytes(_selectedFiles, const []);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Información de la selección'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedFolders.isNotEmpty) ...[
              Text('${_selectedFolders.length} carpeta(s)',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('Peso: ${formatBytes(folderBytes)}'),
              Text('Imágenes: $images'),
              Text('Videos: $videos'),
              const Text('(cuenta también lo que hay dentro de sus subcarpetas)',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
              const SizedBox(height: 12),
            ],
            if (_selectedFiles.isNotEmpty) ...[
              Text('${_selectedFiles.length} foto(s)/video(s)',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('Peso: ${formatBytes(fileBytes)}'),
            ],
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
      ),
    );
  }

  // ---------- Menú de carpeta (⋮): renombrar, categorizar, info, borrar ----------

  void _showFolderMenu(Directory dir) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Renombrar'),
              onTap: () {
                Navigator.pop(ctx);
                _renameFolder(dir);
              },
            ),
            ListTile(
              leading: const Icon(Icons.label_outline),
              title: const Text('Categorizar'),
              subtitle: const Text('Para acceder más rápido al mover contenido'),
              onTap: () {
                Navigator.pop(ctx);
                _showCategorizeDialog(dir);
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Información'),
              onTap: () {
                Navigator.pop(ctx);
                _showFolderInfo(dir);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Eliminar carpeta'),
              onTap: () {
                Navigator.pop(ctx);
                _deleteFolder(dir);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showFolderInfo(Directory dir) async {
    final stats = await FolderStatsService.instance.directStats(dir.path);
    List<Directory> subfolders = [];
    try {
      subfolders = await Directory(dir.path)
          .list()
          .where((e) => e is Directory && !folderName(e.path).startsWith('.'))
          .cast<Directory>()
          .toList();
      subfolders.sort((a, b) => folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase()));
    } catch (_) {}
    final subStats = await Future.wait(
      subfolders.map((d) => FolderStatsService.instance.directStats(d.path)),
    );
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(folderName(dir.path)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('En esta carpeta:', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text('Imágenes: ${stats.images}'),
                Text('Videos: ${stats.videos}'),
                Text('Tamaño: ${formatBytes(stats.totalBytes)}'),
                if (subfolders.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Subcarpetas:', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  for (var i = 0; i < subfolders.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.folder, size: 14, color: Colors.amber),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${folderName(subfolders[i].path)}: '
                              '${subStats[i].images} img, ${subStats[i].videos} vid, '
                              '${formatBytes(subStats[i].totalBytes)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'Cada número cuenta solo lo que está directamente en esa carpeta, '
                  'sin sumar lo de más adentro.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
      ),
    );
  }
}
