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
import '../services/favorites_service.dart';
import '../widgets/video_tile_thumbnail.dart';
import '../widgets/move_picker_sheet.dart';
import '../widgets/backup_dialog.dart';
import '../widgets/job_dialog.dart';
import '../widgets/photo_views.dart';
import '../services/file_job.dart';
import 'media_viewer_screen.dart';
import 'group_folder_picker_screen.dart';

part 'gallery/sorting.dart';
part 'gallery/selection.dart';
part 'gallery/file_actions.dart';
part 'gallery/info.dart';
part 'gallery/categories.dart';
part 'gallery/view_options.dart';
part 'gallery/groups.dart';
part 'gallery/body.dart';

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
    await FavoritesService.instance.load();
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
    _startWatching();
  }

  // Vigila la carpeta abierta: si aparece un archivo nuevo (por ejemplo un
  // highlight reel recién generado, un mosaico, un recorte) o desaparece
  // alguno, la cuadrícula se actualiza sola, sin tocar el ícono de actualizar.
  Timer? _watchTimer;
  String _dirSignature = '';

  Future<String> _computeSignature() async {
    try {
      final dir = Directory(_currentRoot);
      final stat = await dir.stat();
      var count = 0;
      await for (final _ in dir.list(followLinks: false)) {
        count++;
      }
      return '${stat.modified.millisecondsSinceEpoch}:$count';
    } catch (_) {
      return '';
    }
  }

  void _startWatching() {
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!mounted || _loading || _selectionMode || _dragSelecting) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return; // hay otra pantalla encima
      if (_isRoot && _selectedGroup != 'Todas') return;
      final sig = await _computeSignature();
      if (!mounted || sig.isEmpty) return;
      if (_dirSignature.isEmpty) {
        _dirSignature = sig; // primera lectura: queda como punto de partida
      } else if (sig != _dirSignature) {
        _dirSignature = sig;
        await _load();
      }
    });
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
    _watchTimer?.cancel();
    _tabController?.dispose();
    _longPressTimer?.cancel();
    _edgeScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Cada carpeta puede tener sus propios ajustes de vista (o usar los
    // generales): se activan los de esta antes de cargar y ordenar.
    SettingsService.instance.activateFor(_currentRoot);
    _dirSignature = ''; // se vuelve a tomar la referencia después de cargar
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

  final Map<String, FolderStats> _folderStatsCache = {};

  final Map<String, DateTime> _folderModified = {};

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

  @override
  Widget build(BuildContext context) {
    final showTabs = _isRoot && _tabController != null && !_selectionMode;
    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? Text('${_selectedFiles.length + _selectedFolders.length} seleccionado(s)')
            : Text(_isRoot ? 'Galería' : folderName(_currentRoot)),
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
                if (_selectedFiles.length == 1 &&
                    _selectedFolders.isEmpty &&
                    isVideoFile(_selectedFiles.first))
                  IconButton(
                    icon: const Icon(Icons.drive_file_rename_outline),
                    tooltip: 'Renombrar video',
                    onPressed: () => _renameFile(_selectedFiles.first),
                  ),
                IconButton(
                  icon: const Icon(Icons.info_outline),
                  tooltip: 'Información de lo seleccionado',
                  onPressed: _showSelectionInfo,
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
                    onPressed: () => _renameFolder(Directory(_currentRoot)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.label_outline),
                    tooltip: 'Categorizar esta carpeta',
                    onPressed: () => _showCategorizeDialog(Directory(_currentRoot)),
                  ),
                  GestureDetector(
                    onLongPress: () => _deleteFolder(Directory(_currentRoot)),
                    child: IconButton(
                      icon: const Icon(Icons.info_outline),
                      tooltip: 'Información (mantén presionado para eliminar esta carpeta)',
                      onPressed: () => _showFolderInfo(Directory(_currentRoot)),
                    ),
                  ),
                ],
                IconButton(
                  icon: const Icon(Icons.tune),
                  tooltip: 'Orden, filtro y vista',
                  onPressed: _showViewOptions,
                ),
                if (_isRoot)
                  IconButton(
                    icon: const Icon(Icons.settings_backup_restore),
                    tooltip: 'Exportar o importar datos',
                    onPressed: _openBackup,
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
}
