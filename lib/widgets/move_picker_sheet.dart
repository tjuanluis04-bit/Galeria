import 'dart:io';
import 'package:flutter/material.dart';
import '../services/file_ops.dart';
import '../services/category_service.dart';
import '../services/folder_stats.dart';
import '../services/storage_roots.dart';
import '../utils/file_utils.dart';

/// Abre el panel de "mover a" como una hoja que se desliza encima del
/// contenido actual (foto/video o cuadrícula), en vez de navegar a otra pantalla
/// completa. Devuelve la ruta elegida, o null si se canceló.
Future<String?> showMovePickerSheet(BuildContext context, {required String startPath}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx2, scrollController) => _MovePickerContent(
        startPath: startPath,
        scrollController: scrollController,
      ),
    ),
  );
}

class _MovePickerContent extends StatefulWidget {
  final String startPath;
  final ScrollController scrollController;
  const _MovePickerContent({required this.startPath, required this.scrollController});

  @override
  State<_MovePickerContent> createState() => _MovePickerContentState();
}

class _MovePickerContentState extends State<_MovePickerContent> {
  late String _current;
  List<Directory> _folders = [];
  bool _loading = true;
  String _selectedCategory = 'Todas';
  final TextEditingController _searchController = TextEditingController();
  String _search = '';
  List<Directory>? _searchResults;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _current = widget.startPath;
    CategoryService.instance.load().then((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final entities = Directory(_current)
          .listSync()
          .whereType<Directory>()
          .where((d) => !folderName(d.path).startsWith('.'))
          .toList();
      entities.sort((a, b) =>
          folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase()));
      if (!mounted) return;
      setState(() {
        _folders = entities;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _folders = [];
        _loading = false;
      });
    }
  }

  void _open(String path) {
    setState(() {
      _current = path;
      _selectedCategory = 'Todas';
      _search = '';
      _searchResults = null;
      _searchController.clear();
    });
    _load();
  }

  // true cuando se entró con la flecha desde una categoría: en ese caso, al
  // crear una subcarpeta el contenido se mueve directo a ella.
  bool _fromCategory = false;

  Future<bool> _hasSubfolders(String path) async {
    try {
      return await Directory(path)
          .list(followLinks: false)
          .any((e) => e is Directory && !folderName(e.path).startsWith('.'));
    } catch (_) {
      return false;
    }
  }

  Future<void> _createFolderHere() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nueva carpeta'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Crear')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final invalid = validateName(name);
    if (invalid != null) {
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(invalid),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
          ),
        );
      }
      return;
    }
    final newPath = '$_current/${name.trim()}';
    final result = await FileOps.createDir(newPath);
    if (result.success) {
      if (_fromCategory && mounted) {
        Navigator.pop(context, newPath); // mover directo a la recién creada
        return;
      }
      _load();
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error al crear: ${result.error}')));
    }
  }

  Future<void> _createCategory() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nueva categoría'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej: Amor, Trabajo, Verde…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Crear')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await CategoryService.instance.createCategory(name.trim());
    if (!mounted) return;
    setState(() => _selectedCategory = name.trim());
  }

  Widget _buildCategoryPills() {
    final categories = CategoryService.instance.categoryNames;
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          _pill('Todas', _selectedCategory == 'Todas', () {
            setState(() => _selectedCategory = 'Todas');
          }),
          for (final c in categories)
            _pill(
              c,
              _selectedCategory == c,
              () => setState(() => _selectedCategory = c),
              onLongPress: () => _manageOneCategory(c),
            ),
          ActionChip(
            label: const Text('+'),
            onPressed: _createCategory,
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(width: 4),
            ActionChip(
              avatar: const Icon(Icons.reorder, size: 16),
              label: const Text('Editar'),
              onPressed: _manageCategoriesDialog,
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _pill(String label, bool selected, VoidCallback onTap, {VoidCallback? onLongPress}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onLongPress: onLongPress,
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      ),
    );
  }

  Future<void> _renameCategoryDialog(String name) async {
    final controller = TextEditingController(text: name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renombrar categoría'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (newName == null || newName.trim().isEmpty) return;
    await CategoryService.instance.renameCategory(name, newName.trim());
    if (!mounted) return;
    setState(() {
      if (_selectedCategory == name) _selectedCategory = newName.trim();
    });
  }

  Future<void> _deleteCategoryConfirm(String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar categoría'),
        content: Text(
          '¿Eliminar "$name"? Las carpetas en sí no se tocan, solo se quita este acceso rápido.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirm != true) return;
    await CategoryService.instance.deleteCategory(name);
    if (!mounted) return;
    setState(() {
      if (_selectedCategory == name) _selectedCategory = 'Todas';
    });
  }

  Future<void> _manageOneCategory(String name) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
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
    if (action == 'rename') await _renameCategoryDialog(name);
    if (action == 'delete') await _deleteCategoryConfirm(name);
  }

  /// Lista completa con arrastrar-para-reordenar, renombrar y eliminar.
  Future<void> _manageCategoriesDialog() async {
    var names = List<String>.from(CategoryService.instance.categoryNames);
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
                child: Text('Editar categorías', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const Text('Mantén presionado ⠿ para reordenar', style: TextStyle(fontSize: 12)),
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
                    await CategoryService.instance.reorderCategories(names);
                    if (mounted) setState(() {});
                  },
                  itemBuilder: (ctx3, i) {
                    final name = names[i];
                    return ListTile(
                      key: ValueKey(name),
                      leading: const Icon(Icons.drag_handle),
                      title: Text(name),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: () async {
                              await _renameCategoryDialog(name);
                              names = List<String>.from(CategoryService.instance.categoryNames);
                              setSheetState(() {});
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                            onPressed: () async {
                              await _deleteCategoryConfirm(name);
                              names = List<String>.from(CategoryService.instance.categoryNames);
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

  Widget _contentDot(String path) {
    return Positioned(
      right: -2,
      top: -2,
      child: FutureBuilder<bool>(
        future: FolderStatsService.instance.hasMediaRecursive(path),
        builder: (ctx, snap) {
          if (snap.data != true) return const SizedBox.shrink();
          return Container(
            width: 9,
            height: 9,
            decoration: const BoxDecoration(color: Colors.greenAccent, shape: BoxShape.circle),
          );
        },
      ),
    );
  }

  Widget _buildCategoryFolderList() {
    final paths = List<String>.from(CategoryService.instance.foldersIn(_selectedCategory));
    if (paths.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Todavía no hay carpetas en esta categoría.\n'
            'Abre el menú "⋮" de una carpeta y elige "Categorizar" para agregarla aquí.',
            textAlign: TextAlign.center,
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
        await CategoryService.instance.reorderFoldersInCategory(_selectedCategory, paths);
        if (mounted) setState(() {});
      },
      itemBuilder: (ctx, i) {
        final path = paths[i];
        final exists = Directory(path).existsSync();
        return ListTile(
          key: ValueKey(path),
          leading: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(Icons.folder, color: exists ? Colors.amber : Colors.grey),
              if (exists) _contentDot(path),
            ],
          ),
          title: Text(folderName(path)),
          subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
          enabled: exists,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Quitar de esta categoría',
                onPressed: () async {
                  await CategoryService.instance.removeFolderFromCategory(path, _selectedCategory);
                  if (mounted) setState(() {});
                },
              ),
              // La flecha aparece solo si la carpeta tiene subcarpetas.
              FutureBuilder<bool>(
                future: _hasSubfolders(path),
                builder: (ctx, snap) => snap.data == true
                    ? IconButton(
                        icon: const Icon(Icons.arrow_forward_ios, size: 18),
                        tooltip: 'Ver subcarpetas',
                        onPressed: () {
                          _fromCategory = true;
                          _open(path);
                        },
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          onTap: exists ? () => Navigator.pop(context, path) : null,
        );
      },
    );
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final matches = <Directory>[];
    // Busca en el almacenamiento interno Y en la tarjeta SD si hay una
    // detectada, para no perderse carpetas que estén ahí.
    final roots = <String>{widget.startPath};
    try {
      final extra = await StorageRoots.detect();
      roots.addAll(extra.map((r) => r.path));
    } catch (_) {}
    for (final root in roots) {
      try {
        final stream = Directory(root).list(recursive: true, followLinks: false);
        await for (final entity in stream) {
          if (entity is! Directory) continue;
          if (folderName(entity.path).toLowerCase().contains(trimmed)) {
            matches.add(entity);
            if (matches.length >= 200) break; // límite de seguridad
          }
        }
      } catch (_) {}
    }
    if (!mounted || _search != query) return;
    matches.sort((a, b) => folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase()));
    setState(() {
      _searchResults = matches;
      _searching = false;
    });
  }

  Widget _buildNestedBrowser() {
    if (_search.trim().isNotEmpty) {
      if (_searching && _searchResults == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final results = _searchResults ?? [];
      if (results.isEmpty) {
        return Center(child: Text('Sin resultados para "$_search"'));
      }
      return ListView.builder(
        controller: widget.scrollController,
        itemCount: results.length,
        itemBuilder: (ctx, i) {
          final dir = results[i];
          return ListTile(
            leading: Stack(
              clipBehavior: Clip.none,
              children: [const Icon(Icons.folder, color: Colors.amber), _contentDot(dir.path)],
            ),
            title: Text(folderName(dir.path)),
            subtitle: Text(dir.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            onTap: () => _open(dir.path),
          );
        },
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_folders.isEmpty) {
      return const Center(child: Text('Sin subcarpetas aquí'));
    }
    return ListView.builder(
      controller: widget.scrollController,
      itemCount: _folders.length,
      itemBuilder: (ctx, i) {
        final dir = _folders[i];
        return ListTile(
          leading: Stack(
            clipBehavior: Clip.none,
            children: [const Icon(Icons.folder, color: Colors.amber), _contentDot(dir.path)],
          ),
          title: Text(folderName(dir.path)),
          onTap: () => _open(dir.path),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRoot = _current == widget.startPath;
    final showingCategory = _selectedCategory != 'Todas';
    return SafeArea(
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: Colors.grey.shade600,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (!showingCategory && !isRoot)
                  IconButton(
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: () => _open(parentPath(_current)),
                  ),
                Expanded(
                  child: Text(
                    showingCategory ? 'Categoría: $_selectedCategory' : 'Mover a: ${folderName(_current)}',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _buildCategoryPills(),
          const SizedBox(height: 4),
          if (!showingCategory)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Buscar carpeta por nombre…',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() {
                            _search = '';
                            _searchResults = null;
                            _searchController.clear();
                          }),
                        ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                ),
                onChanged: (v) {
                  setState(() => _search = v);
                  _runSearch(v);
                },
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: showingCategory ? _buildCategoryFolderList() : _buildNestedBrowser(),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (!showingCategory)
                  OutlinedButton.icon(
                    onPressed: _createFolderHere,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Nueva'),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
                if (!showingCategory)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _current),
                    child: const Text('Seleccionar esta carpeta'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
