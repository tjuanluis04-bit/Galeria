// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

extension _GalleryCategories on _GalleryScreenState {
  /// Categoriza de una sola vez todas las carpetas marcadas en la selección
  /// múltiple (checkbox on/off por categoría se aplica a todas juntas).
  void _categorizeSelectedFolders() => _categorizeDialog(_selectedFolders.toList());

  void _showCategorizeDialog(Directory dir) => _categorizeDialog([dir.path]);

  /// Cuadro ÚNICO para categorizar una o varias carpetas (las tres formas de
  /// categorizar usan este mismo): la lista tiene scroll, así que se pueden
  /// tener todas las categorías que quieras (antes, pasadas ~15 se cortaban
  /// fuera de pantalla). "Nueva categoría" está arriba, siempre a mano, y
  /// cada categoría se puede renombrar o borrar desde aquí mismo.
  void _categorizeDialog(List<String> paths) {
    if (paths.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final all = CategoryService.instance.categoryNames;
          bool allIn(String cat) =>
              paths.every((p) => CategoryService.instance.categoriesOf(p).contains(cat));
          return AlertDialog(
            title: Text(paths.length == 1
                ? 'Categorizar "${folderName(paths.first)}"'
                : 'Categorizar ${paths.length} carpetas'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva categoría'),
                      onPressed: () async {
                        final name = await _promptText(title: 'Nueva categoría', hint: 'Nombre');
                        if (name == null || name.trim().isEmpty) return;
                        await CategoryService.instance.createCategory(name.trim());
                        for (final p in paths) {
                          await CategoryService.instance.addFolderToCategory(p, name.trim());
                        }
                        setD(() {});
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                  if (all.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Todavía no creaste ninguna categoría.'),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final cat in all)
                          CheckboxListTile(
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(cat),
                            secondary: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 20),
                                  tooltip: 'Renombrar categoría',
                                  onPressed: () async {
                                    final newName =
                                        await _promptText(title: 'Renombrar categoría', initial: cat);
                                    if (newName == null || newName.trim().isEmpty) return;
                                    await CategoryService.instance.renameCategory(cat, newName.trim());
                                    setD(() {});
                                    if (mounted) setState(() {});
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                                  tooltip: 'Eliminar categoría',
                                  onPressed: () async {
                                    final ok = await _confirm(
                                        '¿Eliminar la categoría "$cat"? Las carpetas no se tocan, solo se quita este acceso rápido al mover.');
                                    if (ok != true) return;
                                    await CategoryService.instance.deleteCategory(cat);
                                    setD(() {});
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ],
                            ),
                            value: allIn(cat),
                            onChanged: (checked) async {
                              for (final p in paths) {
                                if (checked == true) {
                                  await CategoryService.instance.addFolderToCategory(p, cat);
                                } else {
                                  await CategoryService.instance.removeFolderFromCategory(p, cat);
                                }
                              }
                              setD(() {});
                              if (mounted) setState(() {});
                            },
                          ),
                      ],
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
}
