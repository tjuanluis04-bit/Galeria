import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/file_utils.dart';

/// Guarda a qué "categorías" (etiquetas no reales, solo de acceso rápido)
/// pertenece cada carpeta. Se usa únicamente para filtrar la lista de
/// carpetas al momento de mover algo, no cambia nada del sistema de archivos.
class CategoryService {
  CategoryService._();
  static final CategoryService instance = CategoryService._();

  SharedPreferences? _prefs;

  /// categoría -> lista de rutas de carpetas
  Map<String, List<String>> _data = {};

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString('folderCategories');
    if (raw == null) {
      _data = {};
      return;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _data = decoded.map((k, v) => MapEntry(k, List<String>.from(v as List)));
    } catch (_) {
      _data = {};
    }
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString('folderCategories', jsonEncode(_data));
  }

  List<String> get categoryNames => _data.keys.toList();

  List<String> foldersIn(String category) => List.unmodifiable(_data[category] ?? const []);

  List<String> categoriesOf(String folderPath) {
    return _data.entries.where((e) => e.value.contains(folderPath)).map((e) => e.key).toList();
  }

  Future<void> createCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _data.putIfAbsent(trimmed, () => []);
    await _save();
  }

  Future<void> renameCategory(String oldName, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == oldName || !_data.containsKey(oldName)) return;
    final reordered = <String, List<String>>{};
    for (final entry in _data.entries) {
      reordered[entry.key == oldName ? trimmed : entry.key] = entry.value;
    }
    _data = reordered;
    await _save();
  }

  /// Aplica un nuevo orden a las categorías (para "arrastrar y soltar" en la
  /// pantalla de editarlas). Los nombres que no vengan en la lista se dejan
  /// al final, por si acaso.
  Future<void> reorderCategories(List<String> newOrder) async {
    final reordered = <String, List<String>>{};
    for (final name in newOrder) {
      final list = _data[name];
      if (list != null) reordered[name] = list;
    }
    for (final entry in _data.entries) {
      reordered.putIfAbsent(entry.key, () => entry.value);
    }
    _data = reordered;
    await _save();
  }

  Future<void> addFolderToCategory(String folderPath, String category) async {
    final list = _data.putIfAbsent(category, () => []);
    if (!list.contains(folderPath)) list.add(folderPath);
    await _save();
  }

  Future<void> removeFolderFromCategory(String folderPath, String category) async {
    _data[category]?.remove(folderPath);
    await _save();
  }

  /// Reordena las carpetas DENTRO de una categoría (arrastrar y soltar).
  Future<void> reorderFoldersInCategory(String category, List<String> newOrder) async {
    _data[category] = newOrder;
    await _save();
  }

  Future<void> deleteCategory(String category) async {
    _data.remove(category);
    await _save();
  }

  /// Quita todas las referencias a una carpeta (por ejemplo, si se borra o
  /// se renombra) de todas las categorías.
  Future<void> forgetFolder(String folderPath) async {
    for (final list in _data.values) {
      list.remove(folderPath);
    }
    await _save();
  }

  Future<void> renameFolder(String oldPath, String newPath) async {
    // Incluye las subcarpetas, sin dejar rutas repetidas.
    for (final name in _data.keys.toList()) {
      _data[name] = _data[name]!.map((p) => rebasePath(p, oldPath, newPath)).toSet().toList();
    }
    await _save();
  }
}
