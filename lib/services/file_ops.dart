import 'dart:io';

class FileOpResult {
  final bool success;
  final String? error;
  const FileOpResult({required this.success, this.error});
}

/// Capa única para crear y renombrar carpetas/archivos (mover y borrar: file_job.dart).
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
}
