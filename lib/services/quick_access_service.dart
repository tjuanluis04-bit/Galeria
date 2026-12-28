import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/file_utils.dart';

/// Categorías de acceso rápido para AGRUPAR carpetas y entrar directo a
/// verlas/moverlas/borrarlas, mostradas como una tira de pestañas en la
/// pantalla principal (Todas | [grupo] | +).
///
/// Es un sistema totalmente aparte del que se usa al mover contenido (esas
/// son "categorías para mover"; estas son "accesos rápidos"): tienen su
/// propio guardado y no se mezclan entre sí.
class QuickAccessService {
  QuickAccessService._();
  static final QuickAccessService instance = QuickAccessService._();

  static const _key = 'quick_access_groups_v1';

  SharedPreferences? _prefs;
  Map<String, List<String>> _data = {};

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_key);
    if (raw == null) return;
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
    await p.setString(_key, jsonEncode(_data));
  }

  List<String> get groupNames => _data.keys.toList();

  List<String> foldersIn(String group) => List.unmodifiable(_data[group] ?? const []);

  Future<void> createGroup(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _data.putIfAbsent(trimmed, () => []);
    await _save();
  }

  Future<void> renameGroup(String oldName, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == oldName || !_data.containsKey(oldName)) return;
    final reordered = <String, List<String>>{};
    for (final entry in _data.entries) {
      reordered[entry.key == oldName ? trimmed : entry.key] = entry.value;
    }
    _data = reordered;
    await _save();
  }

  Future<void> deleteGroup(String name) async {
    _data.remove(name);
    await _save();
  }

  Future<void> reorderGroups(List<String> newOrder) async {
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

  /// Agrega varias carpetas de una vez (lo que viene marcado del checklist).
  Future<void> addFolders(String group, Iterable<String> paths) async {
    final list = _data.putIfAbsent(group, () => []);
    for (final p in paths) {
      if (!list.contains(p)) list.add(p);
    }
    await _save();
  }

  Future<void> removeFolder(String group, String path) async {
    _data[group]?.remove(path);
    await _save();
  }

  /// Reordena las carpetas DENTRO de un grupo (arrastrar y soltar).
  Future<void> reorderFolders(String group, List<String> newOrder) async {
    _data[group] = newOrder;
    await _save();
  }

  /// Si se renombra o borra una carpeta desde la galería, hay que reflejarlo
  /// también aquí para que el acceso rápido no quede apuntando a un lugar
  /// que ya no existe.
  Future<void> renameFolder(String oldPath, String newPath) async {
    // Incluye las subcarpetas, sin dejar rutas repetidas.
    for (final name in _data.keys.toList()) {
      _data[name] = _data[name]!.map((p) => rebasePath(p, oldPath, newPath)).toSet().toList();
    }
    await _save();
  }

  Future<void> forgetFolder(String path) async {
    var changed = false;
    for (final list in _data.values) {
      if (list.remove(path)) changed = true;
    }
    if (changed) await _save();
  }
}
