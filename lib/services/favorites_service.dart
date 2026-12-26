import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Fotos y videos marcados como favoritos (con el corazón del visor).
/// Se guardan por ruta de archivo.
class FavoritesService {
  FavoritesService._();
  static final FavoritesService instance = FavoritesService._();

  static const _key = 'favorites_v1';
  SharedPreferences? _prefs;
  Set<String> _paths = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_key);
    if (raw != null) {
      try {
        _paths = Set<String>.from(jsonDecode(raw) as List);
      } catch (_) {
        _paths = {};
      }
    }
    _loaded = true;
  }

  Future<void> _save() async {
    await _prefs?.setString(_key, jsonEncode(_paths.toList()));
  }

  bool isFavorite(String path) => _paths.contains(path);

  Future<bool> toggle(String path) async {
    final nowFav = !_paths.contains(path);
    if (nowFav) {
      _paths.add(path);
    } else {
      _paths.remove(path);
    }
    await _save();
    return nowFav;
  }

  /// Si se renombra el archivo, el favorito lo sigue.
  Future<void> rename(String oldPath, String newPath) async {
    if (_paths.remove(oldPath)) {
      _paths.add(newPath);
      await _save();
    }
  }

  Future<void> forget(String path) async {
    if (_paths.remove(path)) await _save();
  }
}
