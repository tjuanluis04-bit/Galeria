// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryGroups on _GalleryScreenState {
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
}
