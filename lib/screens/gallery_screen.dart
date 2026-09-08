import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../main.dart' show rootStoragePath;
import '../utils/file_utils.dart';
import '../services/file_ops.dart';
import '../services/settings_service.dart';
import '../services/category_service.dart';
import '../services/folder_stats.dart';
import '../services/storage_roots.dart';
import '../services/thumbnail_cache.dart';
import '../services/quick_access_service.dart';
import '../widgets/video_tile_thumbnail.dart';
import '../widgets/move_picker_sheet.dart';
import 'media_viewer_screen.dart';
import 'group_folder_picker_screen.dart';

class GalleryScreen extends StatefulWidget {
  final String path;
  const GalleryScreen({super.key, required this.path});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> with SingleTickerProviderStateMixin {
  List<Directory> _folders = [];
  List<File> _mediaFiles = [];
  bool _loading = true;
  String? _error;
  final Set<String> _selectedFiles = {};
  final Set<String> _selectedFolders = {};
  List<StorageRoot> _extraRoots = [];
  TabController? _tabController;
  late String _currentRoot = widget.path;
  String _selectedGroup = 'Todas';

  // ---------- Selección por arrastre (mantener presionado y deslizar) ----------
  final Map<String, GlobalKey> _mediaTileKeys = {};
  final GlobalKey _scrollAreaKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  Offset? _pointerDownPos;
  Offset? _lastPointerPos;
  Timer? _longPressTimer;
  Timer? _edgeScrollTimer;
  double _edgeScrollSpeed = 0;
  bool _dragSelecting = false;
  String? _dragSelectLastPath;
  bool _suppressNextTap = false;

  bool get _selectionMode => _selectedFiles.isNotEmpty || _selectedFolders.isNotEmpty;

  /// true si esta es la pantalla de nivel superior (la primera que se abre),
  /// que es la única que muestra pestañas de almacenamiento y accesos
  /// rápidos. Al entrar a una carpeta se apila una pantalla nueva sin esto.
  bool get _isRoot => widget.path == rootStoragePath;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await SettingsService.instance.load();
    await CategoryService.instance.load();
    await QuickAccessService.instance.load();
    if (_isRoot) {
      final roots = await StorageRoots.detect();
      final extra = roots.where((r) => r.path != rootStoragePath).toList();
      if (!mounted) return;
      setState(() {
        _extraRoots = extra;
        if (extra.isNotEmpty) {
          _tabController = TabController(length: extra.length + 1, vsync: this)
            ..addListener(_onTabChanged);
        }
      });
    }
    _load();
  }

  void _onTabChanged() {
    final tc = _tabController;
    if (tc == null || tc.indexIsChanging) return;
    final newRoot = tc.index == 0 ? rootStoragePath : _extraRoots[tc.index - 1].path;
    if (newRoot == _currentRoot) return;
    _clearSelection();
    setState(() => _currentRoot = newRoot);
    _load();
  }

  @override
  void dispose() {
    _tabController?.dispose();
    _longPressTimer?.cancel();
    _edgeScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dir = Directory(_currentRoot);
      final entities = await dir.list().toList();
      final folders = <Directory>[];
      final media = <File>[];
      for (final e in entities) {
        final name = folderName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          folders.add(e);
        } else if (e is File && isMediaFile(e.path)) {
          media.add(e);
        }
      }
      if (!mounted) return;
      final validPaths = media.map((f) => f.path).toSet();
      _mediaTileKeys.removeWhere((k, _) => !validPaths.contains(k));
      _mediaStatCache.removeWhere((k, _) => !validPaths.contains(k));
      final validFolderPaths = folders.map((d) => d.path).toSet();
      _folderTileKeys.removeWhere((k, _) => !validFolderPaths.contains(k));
      setState(() {
        _folders = folders;
        _mediaFiles = media;
        _loading = false;
      });
      await _applySort();
    } catch (e) {
      if (!mounted) return;
      final isProtected = _currentRoot.contains('/Android/data') || _currentRoot.contains('/Android/obb');
      setState(() {
        _error = isProtected
            ? 'Esta carpeta está protegida por el sistema operativo (a partir de Android 11, '
                'ni siquiera con el permiso de "Administrar almacenamiento" se puede entrar a '
                'las carpetas de datos de otras apps). No hay forma de acceder a su contenido '
                'desde esta app.'
            : 'No se pudo abrir esta carpeta.\n$e';
        _loading = false;
      });
    }
  }

  // ---------- Orden y filtro ----------

  final Map<String, FileStat> _mediaStatCache = {};

  int _sizeOf(File f) => _mediaStatCache[f.path]?.size ?? 0;

  DateTime _modifiedOf(File f) =>
      _mediaStatCache[f.path]?.modified ?? DateTime.fromMillisecondsSinceEpoch(0);

  int _compareMedia(File a, File b) {
    final s = SettingsService.instance;
    int cmp;
    switch (s.sortField) {
      case SortField.name:
        cmp = folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase());
        break;
      case SortField.size:
        cmp = _sizeOf(a).compareTo(_sizeOf(b));
        break;
      case SortField.duration:
        final da = isVideoFile(a.path)
            ? (ThumbnailCache.instance.cachedDuration(a.path)?.inMilliseconds ?? -1)
            : -1;
        final db = isVideoFile(b.path)
            ? (ThumbnailCache.instance.cachedDuration(b.path)?.inMilliseconds ?? -1)
            : -1;
        cmp = da.compareTo(db);
        break;
      case SortField.dateDefault:
        cmp = _modifiedOf(a).compareTo(_modifiedOf(b));
        break;
    }
    return s.sortDescending ? -cmp : cmp;
  }

  final Map<String, FolderStats> _folderStatsCache = {};

  int _compareFolder(Directory a, Directory b) {
    final s = SettingsService.instance;
    int cmp;
    switch (s.folderSortField) {
      case FolderSortField.name:
        cmp = folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase());
        break;
      case FolderSortField.size:
        cmp = (_folderStatsCache[a.path]?.totalBytes ?? 0)
            .compareTo(_folderStatsCache[b.path]?.totalBytes ?? 0);
        break;
      case FolderSortField.fileCount:
        cmp = (_folderStatsCache[a.path]?.total ?? 0)
            .compareTo(_folderStatsCache[b.path]?.total ?? 0);
        break;
    }
    return s.folderSortDescending ? -cmp : cmp;
  }

  Future<void> _applySort() async {
    final s = SettingsService.instance;
    if (s.sortField == SortField.duration) {
      final videos = _mediaFiles.where((f) => isVideoFile(f.path));
      await Future.wait(videos.map((f) => ThumbnailCache.instance.durationFor(f.path)));
    }
    if (s.sortField == SortField.size || s.sortField == SortField.dateDefault) {
      final pending = _mediaFiles.where((f) => !_mediaStatCache.containsKey(f.path));
      await Future.wait(pending.map((f) async {
        try {
          _mediaStatCache[f.path] = await f.stat();
        } catch (_) {}
      }));
    }
    if (s.folderSortField != FolderSortField.name) {
      final results = await Future.wait(_folders.map((d) => FolderStatsService.instance.directStats(d.path)));
      for (var i = 0; i < _folders.length; i++) {
        _folderStatsCache[_folders[i].path] = results[i];
      }
    }
    if (!mounted) return;
    setState(() {
      _mediaFiles.sort(_compareMedia);
      _folders.sort(_compareFolder);
    });
  }

  List<File> get _filteredMedia {
    switch (SettingsService.instance.contentFilter) {
      case ContentFilter.images:
        return _mediaFiles.where((f) => isImageFile(f.path)).toList();
      case ContentFilter.videos:
        return _mediaFiles.where((f) => isVideoFile(f.path)).toList();
      case ContentFilter.all:
        return _mediaFiles;
    }
  }

  // ---------- Selección ----------

  void _toggleSelectFile(String path) {
    setState(() {
      if (_selectedFiles.contains(path)) {
        _selectedFiles.remove(path);
      } else {
        _selectedFiles.add(path);
      }
    });
  }

  void _toggleSelectFolder(String path) {
    setState(() {
      if (_selectedFolders.contains(path)) {
        _selectedFolders.remove(path);
      } else {
        _selectedFolders.add(path);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedFiles
        ..clear()
        ..addAll(_filteredMedia.map((f) => f.path));
      _selectedFolders
        ..clear()
        ..addAll(_folders.map((d) => d.path));
    });
  }

  void _clearSelection() => setState(() {
        _selectedFiles.clear();
        _selectedFolders.clear();
      });

  // ---------- Selección por arrastre (mantener presionado y deslizar) ----------
  //
  // Se implementa con un Listener (eventos de puntero "en crudo") en vez de
  // GestureDetector.onLongPress para no competir por el gesto con el onTap de
  // cada miniatura ni con el onLongPress de las carpetas: un Listener nunca
  // "reclama" el gesto, solo observa, así que el resto de la UI sigue
  // funcionando exactamente igual que antes. Funciona tanto sobre fotos/
  // videos como sobre carpetas.

  final Map<String, GlobalKey> _folderTileKeys = {};

  /// Devuelve (ruta, esCarpeta) del elemento que está bajo esa posición, o
  /// null si no hay ninguno ahí (por ejemplo, un espacio vacío).
  (String, bool)? _tileAt(Offset globalPosition) {
    for (final entry in _mediaTileKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(globalPosition)) return (entry.key, false);
    }
    for (final entry in _folderTileKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(globalPosition)) return (entry.key, true);
    }
    return null;
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointerDownPos = event.position;
    _longPressTimer?.cancel();
    _longPressTimer = Timer(kLongPressTimeout, () {
      final pos = _pointerDownPos;
      if (pos == null) return;
      _startDragSelect(pos);
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    _lastPointerPos = event.position;
    if (_dragSelecting) {
      _updateDragSelect(event.position);
      _updateEdgeAutoScroll(event.position);
      return;
    }
    final start = _pointerDownPos;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      // Se movió antes de completarse el toque largo: es un scroll normal.
      _longPressTimer?.cancel();
      _pointerDownPos = null;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _longPressTimer?.cancel();
    _pointerDownPos = null;
    _stopEdgeAutoScroll();
    if (_dragSelecting) {
      setState(() => _dragSelecting = false);
      _dragSelectLastPath = null;
      // Evita que el "tap" que llega justo al soltar el dedo desmarque el
      // elemento que se acaba de seleccionar con el toque largo.
      _suppressNextTap = true;
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _longPressTimer?.cancel();
    _pointerDownPos = null;
    _stopEdgeAutoScroll();
    if (_dragSelecting) setState(() => _dragSelecting = false);
    _dragSelectLastPath = null;
  }

  // Si el dedo se acerca al borde superior o inferior de la lista mientras se
  // está seleccionando por arrastre, la desplaza sola en esa dirección hasta
  // que el dedo se aleje del borde o se suelte.
  static const double _edgeZone = 90;
  static const double _edgeMaxSpeed = 16; // píxeles por "tick" (~60 veces/seg)

  void _updateEdgeAutoScroll(Offset globalPosition) {
    final box = _scrollAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) {
      _stopEdgeAutoScroll();
      return;
    }
    final local = box.globalToLocal(globalPosition);
    final height = box.size.height;
    double speed = 0;
    if (local.dy >= 0 && local.dy < _edgeZone) {
      speed = -_edgeMaxSpeed * ((_edgeZone - local.dy) / _edgeZone);
    } else if (local.dy <= height && local.dy > height - _edgeZone) {
      speed = _edgeMaxSpeed * ((local.dy - (height - _edgeZone)) / _edgeZone);
    }
    if (speed == 0) {
      _stopEdgeAutoScroll();
      return;
    }
    _edgeScrollSpeed = speed;
    _edgeScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _tickEdgeAutoScroll());
  }

  void _tickEdgeAutoScroll() {
    if (!_dragSelecting || _edgeScrollSpeed == 0 || !_scrollController.hasClients) {
      _stopEdgeAutoScroll();
      return;
    }
    final position = _scrollController.position;
    final target =
        (position.pixels + _edgeScrollSpeed).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) return; // ya llegó al principio/final de la lista
    _scrollController.jumpTo(target);
    // Con la lista ya movida, el dedo (quieto en la pantalla) ahora "toca"
    // una miniatura distinta: se revisa de nuevo para seguir marcando.
    final lastPos = _lastPointerPos;
    if (lastPos != null) _updateDragSelect(lastPos);
  }

  void _stopEdgeAutoScroll() {
    _edgeScrollTimer?.cancel();
    _edgeScrollTimer = null;
    _edgeScrollSpeed = 0;
  }

  void _startDragSelect(Offset globalPosition) {
    final hit = _tileAt(globalPosition);
    if (hit == null) return;
    final (path, isFolder) = hit;
    _dragSelectLastPath = path;
    HapticFeedback.mediumImpact();
    setState(() {
      _dragSelecting = true;
      if (isFolder) {
        _selectedFolders.add(path);
      } else {
        _selectedFiles.add(path);
      }
    });
  }

  void _updateDragSelect(Offset globalPosition) {
    final hit = _tileAt(globalPosition);
    if (hit == null || hit.$1 == _dragSelectLastPath) return;
    final (path, isFolder) = hit;
    _dragSelectLastPath = path;
    final already = isFolder ? _selectedFolders.contains(path) : _selectedFiles.contains(path);
    if (!already) {
      HapticFeedback.selectionClick();
      setState(() {
        if (isFolder) {
          _selectedFolders.add(path);
        } else {
          _selectedFiles.add(path);
        }
      });
    }
  }

  // ---------- Crear / renombrar / borrar carpetas ----------

  Future<void> _createFolder() async {
    final name = await _promptText(title: 'Nueva carpeta', hint: 'Nombre de la carpeta');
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

  Future<void> _renameFolder(Directory dir) async {
    final currentName = folderName(dir.path);
    final name = await _promptText(title: 'Renombrar carpeta', hint: 'Nuevo nombre', initial: currentName);
    if (name == null || name.trim().isEmpty || name.trim() == currentName) return;
    final newPath = '${parentPath(dir.path)}/${name.trim()}';
    final result = await FileOps.renameDir(dir.path, newPath);
    if (result.success) {
      await CategoryService.instance.renameFolder(dir.path, newPath);
      await QuickAccessService.instance.renameFolder(dir.path, newPath);
      FolderStatsService.instance.invalidate(dir.path);
      _load();
    } else {
      _showSnack('Error al renombrar: ${result.error}');
    }
  }

  Future<void> _deleteFolder(Directory dir) async {
    final confirm = await _confirm('¿Eliminar la carpeta "${folderName(dir.path)}" y todo su contenido?');
    if (confirm != true) return;
    final result = await FileOps.deleteDir(dir.path);
    if (result.success) {
      await CategoryService.instance.forgetFolder(dir.path);
      await QuickAccessService.instance.forgetFolder(dir.path);
      FolderStatsService.instance.invalidate(dir.path);
      _load();
    } else {
      _showSnack('Error al eliminar: ${result.error}');
    }
  }

  Future<void> _deleteSelected() async {
    final total = _selectedFiles.length + _selectedFolders.length;
    final confirm = await _confirm(
      '¿Eliminar $total elemento(s)'
      '${_selectedFolders.isNotEmpty ? " (incluye carpetas completas con su contenido)" : ""}? '
      'Esta acción no se puede deshacer.',
    );
    if (confirm != true) return;
    for (final p in _selectedFiles.toList()) {
      await FileOps.deleteFile(p);
    }
    for (final p in _selectedFolders.toList()) {
      await FileOps.deleteDir(p);
      await CategoryService.instance.forgetFolder(p);
      await QuickAccessService.instance.forgetFolder(p);
    }
    _clearSelection();
    _load();
  }

  Future<void> _moveSelected() async {
    final dest = await showMovePickerSheet(context, startPath: rootStoragePath);
    if (dest == null) return;
    var errors = 0;
    for (final p in _selectedFiles.toList()) {
      final result = await FileOps.moveFile(p, '$dest/${folderName(p)}');
      if (!result.success) errors++;
    }
    for (final p in _selectedFolders.toList()) {
      final result = await FileOps.moveDir(p, '$dest/${folderName(p)}');
      if (!result.success) errors++;
      await CategoryService.instance.forgetFolder(p);
      await QuickAccessService.instance.forgetFolder(p);
    }
    _clearSelection();
    _load();
    if (errors > 0) _showSnack('$errors elemento(s) no se pudieron mover');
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

  /// Categoriza de una sola vez todas las carpetas marcadas en la selección
  /// múltiple (checkbox on/off por categoría se aplica a todas juntas).
  void _categorizeSelectedFolders() {
    final paths = _selectedFolders.toList();
    if (paths.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final all = CategoryService.instance.categoryNames;
          bool allIn(String cat) =>
              paths.every((p) => CategoryService.instance.categoriesOf(p).contains(cat));
          return AlertDialog(
            title: Text('Categorizar ${paths.length} carpetas'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (all.isEmpty) const Text('Todavía no creaste ninguna categoría.'),
                  for (final cat in all)
                    CheckboxListTile(
                      title: Text(cat),
                      value: allIn(cat),
                      onChanged: (checked) async {
                        for (final p in paths) {
                          if (checked == true) {
                            await CategoryService.instance.addFolderToCategory(p, cat);
                          } else {
                            await CategoryService.instance.removeFolderFromCategory(p, cat);
                          }
                        }
                        setDialogState(() {});
                        setState(() {});
                      },
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva categoría'),
                      onPressed: () async {
                        final controller = TextEditingController();
                        final name = await showDialog<String>(
                          context: ctx,
                          builder: (ctx2) => AlertDialog(
                            title: const Text('Nueva categoría'),
                            content: TextField(controller: controller, autofocus: true),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx2), child: const Text('Cancelar')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx2, controller.text),
                                  child: const Text('Crear')),
                            ],
                          ),
                        );
                        if (name != null && name.trim().isNotEmpty) {
                          await CategoryService.instance.createCategory(name.trim());
                          for (final p in paths) {
                            await CategoryService.instance.addFolderToCategory(p, name.trim());
                          }
                          setDialogState(() {});
                          setState(() {});
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
            ],
          );
        },
      ),
    );
  }

  void _showCategorizeDialog(Directory dir) {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final current = CategoryService.instance.categoriesOf(dir.path);
          final all = CategoryService.instance.categoryNames;
          return AlertDialog(
            title: Text('Categorizar "${folderName(dir.path)}"'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (all.isEmpty) const Text('Todavía no creaste ninguna categoría.'),
                  for (final cat in all)
                    CheckboxListTile(
                      title: Text(cat),
                      value: current.contains(cat),
                      onChanged: (checked) async {
                        if (checked == true) {
                          await CategoryService.instance.addFolderToCategory(dir.path, cat);
                        } else {
                          await CategoryService.instance.removeFolderFromCategory(dir.path, cat);
                        }
                        setDialogState(() {});
                      },
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva categoría'),
                      onPressed: () async {
                        final controller = TextEditingController();
                        final name = await showDialog<String>(
                          context: ctx,
                          builder: (ctx2) => AlertDialog(
                            title: const Text('Nueva categoría'),
                            content: TextField(controller: controller, autofocus: true),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx2), child: const Text('Cancelar')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx2, controller.text),
                                  child: const Text('Crear')),
                            ],
                          ),
                        );
                        if (name != null && name.trim().isNotEmpty) {
                          await CategoryService.instance.createCategory(name.trim());
                          await CategoryService.instance.addFolderToCategory(dir.path, name.trim());
                          setDialogState(() {});
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
            ],
          );
        },
      ),
    );
  }

  // ---------- Menú de vista (⚙): filtro, orden, columnas, indicador ----------

  void _showViewOptions() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final s = SettingsService.instance;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Contenido', style: Theme.of(context).textTheme.titleSmall),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in ContentFilter.values)
                        ChoiceChip(
                          label: Text(_filterLabel(f)),
                          selected: s.contentFilter == f,
                          onSelected: (_) async {
                            await s.setContentFilter(f);
                            setSheetState(() {});
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Orden de fotos/videos', style: Theme.of(context).textTheme.titleSmall),
                      ),
                      IconButton(
                        icon: Icon(s.sortDescending ? Icons.arrow_downward : Icons.arrow_upward),
                        tooltip: 'Invertir dirección',
                        onPressed: () async {
                          await s.toggleSortDirection();
                          setSheetState(() {});
                          await _applySort();
                        },
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in SortField.values)
                        ChoiceChip(
                          label: Text(_sortLabel(f)),
                          selected: s.sortField == f,
                          onSelected: (_) async {
                            await s.setSort(f);
                            setSheetState(() {});
                            await _applySort();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Orden de carpetas', style: Theme.of(context).textTheme.titleSmall),
                      ),
                      IconButton(
                        icon: Icon(s.folderSortDescending ? Icons.arrow_downward : Icons.arrow_upward),
                        tooltip: 'Invertir dirección',
                        onPressed: () async {
                          await s.toggleFolderSortDirection();
                          setSheetState(() {});
                          await _applySort();
                        },
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in FolderSortField.values)
                        ChoiceChip(
                          label: Text(_folderSortLabel(f)),
                          selected: s.folderSortField == f,
                          onSelected: (_) async {
                            await s.setFolderSort(f);
                            setSheetState(() {});
                            await _applySort();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Columnas de la grilla: ${s.gridColumns}', style: Theme.of(context).textTheme.titleSmall),
                  Slider(
                    value: s.gridColumns.toDouble(),
                    min: 2,
                    max: 6,
                    divisions: 4,
                    label: '${s.gridColumns}',
                    onChanged: (v) async {
                      await s.setGridColumns(v.round());
                      setSheetState(() {});
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 16),
                  Text('Indicador sobre videos', style: Theme.of(context).textTheme.titleSmall),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final v in VideoIndicator.values)
                        ChoiceChip(
                          label: Text(_indicatorLabel(v)),
                          selected: s.videoIndicator == v,
                          onSelected: (_) async {
                            await s.setVideoIndicator(v);
                            setSheetState(() {});
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _filterLabel(ContentFilter f) => switch (f) {
        ContentFilter.all => 'Todo',
        ContentFilter.images => 'Solo imágenes',
        ContentFilter.videos => 'Solo videos',
      };

  String _sortLabel(SortField f) => switch (f) {
        SortField.dateDefault => 'Por defecto (fecha)',
        SortField.name => 'Nombre',
        SortField.size => 'Tamaño',
        SortField.duration => 'Duración',
      };

  String _folderSortLabel(FolderSortField f) => switch (f) {
        FolderSortField.name => 'Nombre',
        FolderSortField.size => 'Tamaño',
        FolderSortField.fileCount => 'Cantidad de archivos',
      };

  String _indicatorLabel(VideoIndicator v) => switch (v) {
        VideoIndicator.duration => 'Duración',
        VideoIndicator.size => 'Tamaño',
        VideoIndicator.off => 'Desactivado',
      };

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

  @override
  Widget build(BuildContext context) {
    final showTabs = _isRoot && _tabController != null && !_selectionMode;
    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? Text('${_selectedFiles.length + _selectedFolders.length} seleccionado(s)')
            : Text(_isRoot ? 'Galería' : folderName(widget.path)),
        leading: _selectionMode
            ? IconButton(icon: const Icon(Icons.close), onPressed: _clearSelection)
            : null,
        bottom: showTabs
            ? TabBar(
                controller: _tabController,
                tabs: [
                  const Tab(icon: Icon(Icons.smartphone), text: 'Interno'),
                  for (final root in _extraRoots)
                    Tab(icon: const Icon(Icons.sd_card), text: root.label),
                ],
              )
            : null,
        actions: _selectionMode
            ? [
                IconButton(
                  icon: const Icon(Icons.select_all),
                  tooltip: 'Seleccionar todo',
                  onPressed: _selectAll,
                ),
                if (_selectedFolders.length == 1 && _selectedFiles.isEmpty)
                  IconButton(
                    icon: const Icon(Icons.drive_file_rename_outline),
                    tooltip: 'Renombrar',
                    onPressed: () => _renameFolder(Directory(_selectedFolders.first)),
                  ),
                if (_selectedFolders.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.label_outline),
                    tooltip: 'Categorizar ${_selectedFolders.length} carpeta(s)',
                    onPressed: _categorizeSelectedFolders,
                  ),
                IconButton(
                  icon: const Icon(Icons.drive_file_move_outline),
                  tooltip: 'Mover',
                  onPressed: _moveSelected,
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Eliminar',
                  onPressed: _deleteSelected,
                ),
              ]
            : [
                if (!_isRoot) ...[
                  IconButton(
                    icon: const Icon(Icons.drive_file_rename_outline),
                    tooltip: 'Renombrar esta carpeta',
                    onPressed: () => _renameFolder(Directory(widget.path)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.label_outline),
                    tooltip: 'Categorizar esta carpeta',
                    onPressed: () => _showCategorizeDialog(Directory(widget.path)),
                  ),
                  GestureDetector(
                    onLongPress: () => _deleteFolder(Directory(widget.path)),
                    child: IconButton(
                      icon: const Icon(Icons.info_outline),
                      tooltip: 'Información (mantené presionado para eliminar esta carpeta)',
                      onPressed: () => _showFolderInfo(Directory(widget.path)),
                    ),
                  ),
                ],
                IconButton(
                  icon: const Icon(Icons.tune),
                  tooltip: 'Orden, filtro y vista',
                  onPressed: _showViewOptions,
                ),
                IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
              ],
      ),
      floatingActionButton: _selectionMode
          ? null
          : (_isRoot && _selectedGroup != 'Todas')
              ? FloatingActionButton.extended(
                  onPressed: () => _addFoldersToGroup(_selectedGroup),
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('Añadir carpetas'),
                )
              : FloatingActionButton(
                  onPressed: _createFolder,
                  tooltip: 'Nueva carpeta',
                  child: const Icon(Icons.create_new_folder_outlined),
                ),
      body: GestureDetector(
        onHorizontalDragEnd: _isRoot ? _onGroupSwipe : null,
        child: Column(
          children: [
            if (_isRoot && !_selectionMode) _buildGroupPills(),
            Expanded(
              child: Listener(
                key: _scrollAreaKey,
                onPointerDown: _onPointerDown,
                onPointerMove: _onPointerMove,
                onPointerUp: _onPointerUp,
                onPointerCancel: _onPointerCancel,
                child: _buildBody(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Accesos rápidos por grupo (tira horizontal en la raíz) ----------

  Widget _buildGroupPills() {
    final groups = QuickAccessService.instance.groupNames;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('Todas'),
              selected: _selectedGroup == 'Todas',
              onSelected: (_) => setState(() => _selectedGroup = 'Todas'),
            ),
          ),
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onLongPress: () => _manageOneGroup(g),
                child: ChoiceChip(
                  label: Text(g),
                  selected: _selectedGroup == g,
                  onSelected: (_) => setState(() => _selectedGroup = g),
                ),
              ),
            ),
          ActionChip(
            label: const Text('+'),
            onPressed: _createGroup,
          ),
          if (groups.isNotEmpty) ...[
            const SizedBox(width: 4),
            ActionChip(
              avatar: const Icon(Icons.reorder, size: 16),
              label: const Text('Editar'),
              onPressed: _manageGroupsDialog,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _createGroup() async {
    final name = await _promptText(title: 'Nueva categoría de acceso rápido', hint: 'Nombre');
    if (name == null || name.trim().isEmpty) return;
    final trimmed = name.trim();
    await QuickAccessService.instance.createGroup(trimmed);
    setState(() => _selectedGroup = trimmed);
    await _addFoldersToGroup(trimmed);
  }

  Future<void> _addFoldersToGroup(String group) async {
    final existing = QuickAccessService.instance.foldersIn(group).toSet();
    final result = await Navigator.push<Set<String>>(
      context,
      MaterialPageRoute(builder: (_) => GroupFolderPickerScreen(initialSelected: existing)),
    );
    if (result == null) return;
    await QuickAccessService.instance.addFolders(group, result);
    // Si se destildó alguna que ya estaba, también se respeta esa quita.
    for (final p in existing) {
      if (!result.contains(p)) await QuickAccessService.instance.removeFolder(group, p);
    }
    if (mounted) setState(() {});
  }

  Future<void> _renameGroupDialog(String name) async {
    final newName = await _promptText(title: 'Renombrar categoría', initial: name);
    if (newName == null || newName.trim().isEmpty) return;
    await QuickAccessService.instance.renameGroup(name, newName.trim());
    if (!mounted) return;
    setState(() {
      if (_selectedGroup == name) _selectedGroup = newName.trim();
    });
  }

  Future<void> _deleteGroupConfirm(String name) async {
    final confirm = await _confirm('¿Eliminar la categoría "$name"? Las carpetas en sí no se tocan.');
    if (confirm != true) return;
    await QuickAccessService.instance.deleteGroup(name);
    if (!mounted) return;
    setState(() {
      if (_selectedGroup == name) _selectedGroup = 'Todas';
    });
  }

  Future<void> _manageOneGroup(String name) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Añadir más carpetas'),
              onTap: () => Navigator.pop(ctx, 'add'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Renombrar'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Eliminar categoría'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'add') await _addFoldersToGroup(name);
    if (action == 'rename') await _renameGroupDialog(name);
    if (action == 'delete') await _deleteGroupConfirm(name);
  }

  Future<void> _manageGroupsDialog() async {
    var names = List<String>.from(QuickAccessService.instance.groupNames);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx2, scrollCtl) => Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Editar categorías de acceso rápido', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const Text('Mantené presionado ⠿ para reordenar', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: scrollCtl,
                  itemCount: names.length,
                  onReorder: (oldIndex, newIndex) async {
                    if (newIndex > oldIndex) newIndex--;
                    final item = names.removeAt(oldIndex);
                    names.insert(newIndex, item);
                    setSheetState(() {});
                    await QuickAccessService.instance.reorderGroups(names);
                    if (mounted) setState(() {});
                  },
                  itemBuilder: (ctx3, i) {
                    final name = names[i];
                    return ListTile(
                      key: ValueKey(name),
                      leading: const Icon(Icons.drag_handle),
                      title: Text(name),
                      subtitle: Text('${QuickAccessService.instance.foldersIn(name).length} carpeta(s)'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: () async {
                              await _renameGroupDialog(name);
                              names = List<String>.from(QuickAccessService.instance.groupNames);
                              setSheetState(() {});
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                            onPressed: () async {
                              await _deleteGroupConfirm(name);
                              names = List<String>.from(QuickAccessService.instance.groupNames);
                              setSheetState(() {});
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _buildGroupView(String group) {
    final paths = List<String>.from(QuickAccessService.instance.foldersIn(group));
    if (paths.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Esta categoría todavía no tiene carpetas.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _addFoldersToGroup(group),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Añadir carpetas'),
              ),
            ],
          ),
        ),
      );
    }
    return ReorderableListView.builder(
      itemCount: paths.length,
      onReorder: (oldIndex, newIndex) async {
        if (newIndex > oldIndex) newIndex--;
        final item = paths.removeAt(oldIndex);
        paths.insert(newIndex, item);
        await QuickAccessService.instance.reorderFolders(group, paths);
        if (mounted) setState(() {});
      },
      itemBuilder: (ctx, i) {
        final path = paths[i];
        final exists = Directory(path).existsSync();
        final onSd = !path.startsWith(rootStoragePath);
        return ListTile(
          key: ValueKey(path),
          leading: Icon(Icons.folder, color: !exists ? Colors.grey : (onSd ? Colors.lightBlueAccent : Colors.amber)),
          title: Text(folderName(path)),
          subtitle: exists
              ? Text(path, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))
              : const Text('Esta carpeta ya no existe', style: TextStyle(fontSize: 11, color: Colors.redAccent)),
          trailing: IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Quitar de esta categoría',
            onPressed: () async {
              await QuickAccessService.instance.removeFolder(group, path);
              if (mounted) setState(() {});
            },
          ),
          onTap: !exists
              ? null
              : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => GalleryScreen(path: path)),
                  ).then((_) => setState(() {})),
        );
      },
    );
  }

  /// Desliza el dedo hacia los lados en cualquier parte de la pantalla para
  /// pasar de una categoría de acceso rápido a la siguiente/anterior.
  void _onGroupSwipe(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v.abs() < 200) return;
    final groups = ['Todas', ...QuickAccessService.instance.groupNames];
    final idx = groups.indexOf(_selectedGroup);
    if (idx == -1) return;
    int nextIdx;
    if (v < 0) {
      nextIdx = (idx + 1).clamp(0, groups.length - 1); // deslizar a la izquierda: siguiente
    } else {
      nextIdx = (idx - 1).clamp(0, groups.length - 1); // deslizar a la derecha: anterior
    }
    if (nextIdx != idx) setState(() => _selectedGroup = groups[nextIdx]);
  }

  Widget _buildBody() {
    if (_isRoot && _selectedGroup != 'Todas') {
      return _buildGroupView(_selectedGroup);
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    final media = _filteredMedia;
    if (_folders.isEmpty && media.isEmpty) {
      return const Center(child: Text('Carpeta vacía'));
    }
    final columns = SettingsService.instance.gridColumns;
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        key: PageStorageKey('gallery_scroll_$_currentRoot'),
        controller: _scrollController,
        // Mientras se arrastra el dedo para seleccionar en lote, se bloquea
        // el scroll: si no, el gesto de deslizar hacia arriba/abajo termina
        // moviendo la lista en vez de seguir marcando elementos. El
        // auto-scroll en los bordes sigue funcionando porque se hace de
        // forma programática (jumpTo), no arrastrando.
        physics: _dragSelecting
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_folders.isNotEmpty)
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (ctx, i) {
                  final dir = _folders[i];
                  final selected = _selectedFolders.contains(dir.path);
                  final categorized = CategoryService.instance.categoriesOf(dir.path).isNotEmpty;
                  final onSd = !dir.path.startsWith(rootStoragePath);
                  final key = _folderTileKeys.putIfAbsent(dir.path, () => GlobalKey());
                  return ListTile(
                    key: key,
                    selected: selected,
                    leading: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(Icons.folder, color: onSd ? Colors.lightBlueAccent : Colors.amber),
                        Positioned(
                          right: -2,
                          top: -2,
                          child: FutureBuilder<bool>(
                            future: FolderStatsService.instance.hasMediaRecursive(dir.path),
                            builder: (ctx, snap) {
                              if (snap.data != true) return const SizedBox.shrink();
                              return Container(
                                width: 9,
                                height: 9,
                                decoration: const BoxDecoration(
                                  color: Colors.greenAccent,
                                  shape: BoxShape.circle,
                                ),
                              );
                            },
                          ),
                        ),
                        if (categorized)
                          const Positioned(
                            left: -2,
                            top: -2,
                            child: Icon(Icons.label, color: Colors.deepPurpleAccent, size: 12),
                          ),
                      ],
                    ),
                    title: Text(folderName(dir.path)),
                    trailing: IconButton(
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => _showFolderMenu(dir),
                    ),
                    onTap: () {
                      if (_suppressNextTap) {
                        _suppressNextTap = false;
                        return;
                      }
                      if (_selectionMode) {
                        _toggleSelectFolder(dir.path);
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => GalleryScreen(path: dir.path)),
                      ).then((_) => _load());
                    },
                  );
                },
                childCount: _folders.length,
              ),
            ),
          if (_folders.isNotEmpty && media.isNotEmpty)
            const SliverToBoxAdapter(child: Divider(height: 1)),
          if (media.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.all(4),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _buildMediaTile(media, i),
                  childCount: media.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMediaTile(List<File> media, int index) {
    final file = media[index];
    final selected = _selectedFiles.contains(file.path);
    final isVideo = isVideoFile(file.path);
    final key = _mediaTileKeys.putIfAbsent(file.path, () => GlobalKey());
    return GestureDetector(
      key: key,
      onTap: () {
        if (_suppressNextTap) {
          _suppressNextTap = false;
          return;
        }
        if (_selectionMode) {
          _toggleSelectFile(file.path);
          return;
        }
        _openViewer(index);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          isVideo
              ? VideoTileThumbnail(path: file.path)
              : Image.file(file, fit: BoxFit.cover, cacheWidth: 300),
          if (selected)
            Container(
              color: Colors.deepPurple.withOpacity(0.5),
              alignment: Alignment.center,
              child: const Icon(Icons.check_circle, color: Colors.white),
            ),
        ],
      ),
    );
  }
}
