// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryViewOptions on _GalleryScreenState {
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Aplicar solo a esta carpeta'),
                    subtitle: Text(s.applyToFolderOnly
                        ? 'Estos ajustes valen solo en esta carpeta'
                        : 'Estos ajustes valen para todas las carpetas'),
                    value: s.applyToFolderOnly,
                    onChanged: (v) async {
                      await s.setApplyToFolderOnly(v);
                      setSheetState(() {});
                      setState(() {});
                      await _applySort();
                    },
                  ),
                  const Divider(),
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
                  Text(
                    s.gridColumns == 1
                        ? 'Columnas de la cuadrícula: 1 (una por fila, tipo reels)'
                        : 'Columnas de la cuadrícula: ${s.gridColumns}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Slider(
                    value: s.gridColumns.toDouble(),
                    min: 1,
                    max: 6,
                    divisions: 5,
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
        ContentFilter.favorites => 'Favoritos ♥',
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
        FolderSortField.modified => 'Fecha de modificación',
      };

  String _indicatorLabel(VideoIndicator v) => switch (v) {
        VideoIndicator.duration => 'Duración',
        VideoIndicator.size => 'Tamaño',
        VideoIndicator.off => 'Desactivado',
      };
}
