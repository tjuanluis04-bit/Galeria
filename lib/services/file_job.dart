import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../utils/file_utils.dart';

class JobResult {
  /// Lo que se completó: ruta original -> ruta final (vacía al eliminar).
  final done = <String, String>{};
  int errors = 0;
}

class _Cancelled implements Exception {}

/// Mueve o elimina varios archivos y carpetas, con progreso y cancelación.
/// Nunca reemplaza algo existente: si el nombre se repite, agrega (2), (3)…
class FileJob extends ChangeNotifier {
  int _total = 0, _index = 0;
  double _part = 0;
  String _name = '';
  bool cancelled = false;
  String? reason;

  double? get value => _total == 0 ? null : ((_index + _part) / _total).clamp(0.0, 1.0);
  String get label => _total == 0 ? '' : '${_index + 1} de $_total · $_name';

  void cancel() {
    cancelled = true;
    notifyListeners();
  }

  void _check() {
    if (cancelled) throw _Cancelled();
  }

  void _progress(double part) {
    _part = part;
    notifyListeners();
  }

  Future<JobResult> _run(List<String> paths, Future<String?> Function(String) action) async {
    final result = JobResult();
    _total = paths.length;
    for (var i = 0; i < paths.length && !cancelled; i++) {
      _index = i;
      _name = folderName(paths[i]);
      _progress(0);
      try {
        final target = await action(paths[i]);
        if (target != null) result.done[paths[i]] = target;
      } on _Cancelled {
        break;
      } catch (_) {
        result.errors++;
      }
    }
    return result;
  }

  Future<JobResult> delete(List<String> paths) => _run(paths, (path) async {
        if (await FileSystemEntity.isDirectory(path)) {
          final files = await Directory(path)
              .list(recursive: true, followLinks: false)
              .where((e) => e is! Directory)
              .toList();
          for (var i = 0; i < files.length; i++) {
            _check();
            await files[i].delete();
            _progress((i + 1) / files.length);
          }
          _check();
          await Directory(path).delete(recursive: true);
        } else {
          await File(path).delete();
        }
        return '';
      });

  Future<JobResult> move(List<String> paths, String destDir) => _run(paths, (src) async {
        if (parentPath(src) == destDir) return null; // ya está ahí
        final isDir = await FileSystemEntity.isDirectory(src);
        if (isDir && (destDir == src || destDir.startsWith('$src/'))) {
          reason = 'No se puede mover una carpeta dentro de sí misma.';
          throw const FileSystemException('destino no válido');
        }
        final target = await _freePath(destDir, folderName(src), isDir);
        try {
          if (isDir) {
            await Directory(src).rename(target);
          } else {
            await File(src).rename(target);
          }
        } on FileSystemException {
          // Otra unidad de almacenamiento (por ejemplo, la SD): copiar y borrar.
          await _copy(src, target, isDir);
          if (isDir) {
            await Directory(src).delete(recursive: true);
          } else {
            await File(src).delete();
          }
        }
        return target;
      });

  static Future<String> _freePath(String dir, String name, bool isDir) async {
    final dot = isDir ? -1 : name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var path = '$dir/$name';
    for (var n = 2; await FileSystemEntity.type(path) != FileSystemEntityType.notFound; n++) {
      path = '$dir/$base ($n)$ext';
    }
    return path;
  }

  /// [target] no existe todavía, así que si algo falla o se cancela se puede
  /// borrar la copia a medias sin tocar nada anterior. El origen queda intacto.
  Future<void> _copy(String src, String target, bool isDir) async {
    final entries = isDir
        ? await Directory(src).list(recursive: true, followLinks: false).toList()
        : <FileSystemEntity>[File(src)];
    var total = 0, copied = 0;
    for (final e in entries) {
      _check();
      if (e is File) total += await e.length();
    }
    try {
      if (isDir) await Directory(target).create();
      for (final e in entries) {
        _check();
        final to = '$target${e.path.substring(src.length)}';
        if (e is Directory) {
          await Directory(to).create(recursive: true);
        } else if (e is File) {
          await File(to).parent.create(recursive: true);
          final input = await e.open();
          RandomAccessFile? output;
          try {
            output = await File(to).open(mode: FileMode.write);
            final buffer = Uint8List(1 << 20);
            int n;
            while ((n = await input.readInto(buffer)) > 0) {
              _check();
              await output.writeFrom(buffer, 0, n);
              copied += n;
              _progress(total == 0 ? 1.0 : copied / total);
            }
          } finally {
            await output?.close();
            await input.close();
          }
          if (await File(to).length() != await e.length()) {
            throw const FileSystemException('Copia incompleta');
          }
          try {
            await File(to).setLastModified(await e.lastModified());
          } catch (_) {}
        }
      }
    } catch (_) {
      try {
        if (isDir) {
          await Directory(target).delete(recursive: true);
        } else {
          await File(target).delete();
        }
      } catch (_) {}
      rethrow;
    }
  }
}
