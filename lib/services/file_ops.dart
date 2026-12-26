import 'dart:io';

class FileOpResult {
  final bool success;
  final String? error;
  const FileOpResult({required this.success, this.error});
}

/// Capa única para crear, renombrar, mover y borrar carpetas/archivos.
///
/// Funciona en todo el almacenamiento accesible gracias al permiso
/// "Administrar almacenamiento". Algunas carpetas protegidas del sistema
/// (como Android/data de otras apps) quedan fuera del alcance de esta capa:
/// eso lo impone Android mismo a partir de la versión 11, no algo que esta
/// app pueda evitar sin herramientas externas (ver README).
class FileOps {
  static Future<FileOpResult> createDir(String path) async {
    try {
      await Directory(path).create(recursive: true);
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<FileOpResult> renameDir(String oldPath, String newPath) async {
    try {
      await Directory(oldPath).rename(newPath);
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<FileOpResult> renameFile(String oldPath, String newPath) async {
    try {
      await File(oldPath).rename(newPath);
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<FileOpResult> deleteDir(String path) async {
    try {
      await Directory(path).delete(recursive: true);
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<FileOpResult> deleteFile(String path) async {
    try {
      await File(path).delete();
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<FileOpResult> moveFile(String srcPath, String destPath) async {
    try {
      try {
        await File(srcPath).rename(destPath);
      } catch (_) {
        await File(srcPath).copy(destPath);
        await File(srcPath).delete();
      }
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  /// Mueve una carpeta entera (con todo su contenido) a otra ubicación.
  static Future<FileOpResult> moveDir(String srcPath, String destPath) async {
    try {
      try {
        await Directory(srcPath).rename(destPath);
      } catch (_) {
        await _copyDirRecursive(Directory(srcPath), Directory(destPath));
        await Directory(srcPath).delete(recursive: true);
      }
      return const FileOpResult(success: true);
    } catch (e) {
      return FileOpResult(success: false, error: e.toString());
    }
  }

  static Future<void> _copyDirRecursive(Directory src, Directory dest) async {
    await dest.create(recursive: true);
    await for (final entity in src.list(followLinks: false)) {
      final name = entity.path.split(Platform.pathSeparator).last;
      final newPath = '${dest.path}/$name';
      if (entity is Directory) {
        await _copyDirRecursive(entity, Directory(newPath));
      } else if (entity is File) {
        await entity.copy(newPath);
      }
    }
  }
}
