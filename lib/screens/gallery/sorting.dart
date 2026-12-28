// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GallerySorting on _GalleryScreenState {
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
      case FolderSortField.modified:
        cmp = (_folderModified[a.path] ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(_folderModified[b.path] ?? DateTime.fromMillisecondsSinceEpoch(0));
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
    if (s.folderSortField == FolderSortField.modified) {
      await Future.wait(_folders.map((d) async {
        try {
          _folderModified[d.path] = (await d.stat()).modified;
        } catch (_) {}
      }));
    }
    if (s.folderSortField != FolderSortField.name && s.folderSortField != FolderSortField.modified) {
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
      case ContentFilter.favorites:
        return _mediaFiles.where((f) => FavoritesService.instance.isFavorite(f.path)).toList();
      case ContentFilter.all:
        return _mediaFiles;
    }
  }
}
