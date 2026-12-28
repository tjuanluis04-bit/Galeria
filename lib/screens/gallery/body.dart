// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryBody on _GalleryScreenState {
  Widget _systemFilesButton() {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: FilledButton.icon(
        icon: const Icon(Icons.open_in_new),
        label: const Text('Abrir en la app Archivos del sistema'),
        onPressed: () async {
          try {
            await const MethodChannel('com.galeria.app/system').invokeMethod('openSystemFiles');
          } catch (_) {
            _showSnack('No se encontró la app Archivos del sistema en este teléfono');
          }
        },
      ),
    );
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              if (_currentRoot.contains('/Android')) _systemFilesButton(),
            ],
          ),
        ),
      );
    }
    final media = _filteredMedia;
    if (_folders.isEmpty && media.isEmpty && _currentRoot.contains('/Android/')) {
      return Center(child: _systemFilesButton());
    }
    if (_folders.isEmpty && media.isEmpty) {
      return const Center(child: Text('Carpeta vacía'));
    }
    final columns = SettingsService.instance.gridColumns;
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        key: PageStorageKey('gallery_scroll_$_currentRoot'),
        controller: _scrollController,
        cacheExtent: 1200, // prepara miniaturas antes de que aparezcan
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
    final isPng = !isVideo && file.path.toLowerCase().endsWith('.png');
    final isFav = FavoritesService.instance.isFavorite(file.path);
    final columns = SettingsService.instance.gridColumns;
    // Con pocas columnas las miniaturas se ven grandes: se decodifican a
    // mayor resolución para que no queden borrosas.
    final decodeWidth = columns == 1 ? 900 : (columns == 2 ? 520 : 300);
    return RepaintBoundary(
      child: GestureDetector(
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
                : PhotoThumbnail(file: file, side: decodeWidth),
            if (isPng)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade700,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text('PNG',
                      style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                ),
              ),
            if (isFav)
              const Positioned(
                right: 4,
                top: 4,
                child: Icon(Icons.favorite, color: Colors.redAccent, size: 18),
              ),
            if (selected)
              Container(
                color: Colors.deepPurple.withOpacity(0.5),
                alignment: Alignment.center,
                child: const Icon(Icons.check_circle, color: Colors.white),
              ),
          ],
        ),
      ),
    );
  }
}
