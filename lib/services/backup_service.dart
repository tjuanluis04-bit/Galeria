import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart' show rootStoragePath;

/// Respaldo en JSON (dentro de Download) de todo lo que la app guarda:
/// favoritos, categorías, accesos rápidos y ajustes.
class BackupService {
  static const _folder = '$rootStoragePath/Download';
  static const _prefix = 'galeria_respaldo_';

  static Future<String> exportData() async {
    final prefs = await SharedPreferences.getInstance();
    final data = {for (final key in prefs.getKeys()) key: prefs.get(key)};
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    await Directory(_folder).create(recursive: true);
    final file = File('$_folder/$_prefix$stamp.json');
    await file.writeAsString(jsonEncode({'app': 'galeria', 'version': 1, 'data': data}));
    return file.path;
  }

  /// Respaldos disponibles, el más reciente primero.
  static Future<List<File>> list() async {
    final files = <File>[];
    await for (final entry in Directory(_folder).list()) {
      final name = entry.path.split('/').last;
      if (entry is File && name.startsWith(_prefix) && name.endsWith('.json')) files.add(entry);
    }
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  /// Reemplaza los datos actuales por los del respaldo (los que incluya).
  static Future<void> importData(File file) async {
    final json = jsonDecode(await file.readAsString());
    if (json is! Map || json['app'] != 'galeria' || json['data'] is! Map) {
      throw const FormatException('El archivo no es un respaldo de Galería');
    }
    final prefs = await SharedPreferences.getInstance();
    for (final entry in (json['data'] as Map).entries) {
      final key = entry.key as String;
      final value = entry.value;
      if (value is bool) {
        await prefs.setBool(key, value);
      } else if (value is int) {
        await prefs.setInt(key, value);
      } else if (value is double) {
        await prefs.setDouble(key, value);
      } else if (value is String) {
        await prefs.setString(key, value);
      } else if (value is List) {
        await prefs.setStringList(key, value.cast<String>());
      }
    }
  }
}
