import 'dart:io';

/// Formatos RAW que Android sabe decodificar.
const List<String> rawExtensions = [
  '.dng', '.cr2', '.nef', '.nrw', '.arw', '.rw2', '.orf', '.raf', '.pef', '.srw'
];

const List<String> imageExtensions = [
  '.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic', '.heif', '.avif', ...rawExtensions
];

bool isRawImage(String path) {
  final p = path.toLowerCase();
  return rawExtensions.any((e) => p.endsWith(e));
}

const List<String> videoExtensions = [
  '.mp4', '.mov', '.mkv', '.avi', '.3gp', '.webm', '.m4v'
];

bool isImageFile(String path) {
  final p = path.toLowerCase();
  return imageExtensions.any((e) => p.endsWith(e));
}

bool isVideoFile(String path) {
  final p = path.toLowerCase();
  return videoExtensions.any((e) => p.endsWith(e));
}

bool isMediaFile(String path) => isImageFile(path) || isVideoFile(path);

/// Formatea bytes a una unidad legible (B, KB, MB, GB, TB).
String formatBytes(int bytes, {int decimals = 1}) {
  if (bytes <= 0) return '0 B';
  const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < suffixes.length - 1) {
    value /= 1024;
    i++;
  }
  return '${value.toStringAsFixed(i == 0 ? 0 : decimals)} ${suffixes[i]}';
}

/// Devuelve el nombre de la última carpeta o archivo de una ruta.
String folderName(String path) {
  final sep = Platform.pathSeparator;
  final trimmed = path.endsWith(sep) ? path.substring(0, path.length - 1) : path;
  final parts = trimmed.split(sep).where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? trimmed : parts.last;
}

/// Si [path] es [from] o está dentro de ella, devuelve la ruta equivalente
/// en [to]; si no, la devuelve igual.
String rebasePath(String path, String from, String to) =>
    path == from || path.startsWith('$from/') ? '$to${path.substring(from.length)}' : path;

/// Devuelve la ruta de la carpeta padre.
String parentPath(String path) {
  final sep = Platform.pathSeparator;
  final trimmed = path.endsWith(sep) ? path.substring(0, path.length - 1) : path;
  final idx = trimmed.lastIndexOf(sep);
  if (idx <= 0) return sep;
  return trimmed.substring(0, idx);
}

/// Caracteres que no se pueden usar en nombres de archivos/carpetas en
/// Android (el almacenamiento emulado los rechaza con "Operation not
/// permitted"). Se agregan también % y $ porque en este dispositivo
/// provocaron el mismo error. Se validan ANTES de intentar renombrar, para
/// dar un mensaje claro en vez de un error técnico confuso.
const List<String> _illegalNameChars = ['"', '*', '/', ':', '<', '>', '?', '\\', '|', '%', '\$'];

/// Devuelve un mensaje de error si el nombre no es válido, o null si sirve.
String? validateName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'El nombre no puede estar vacío';
  if (trimmed == '.' || trimmed == '..') return 'Nombre no válido';
  final found = _illegalNameChars.where((c) => trimmed.contains(c)).toList();
  if (found.isNotEmpty) {
    return 'No se permite: ${found.join('  ')}\n'
        'Android no admite estos caracteres en nombres: '
        '${_illegalNameChars.join(' ')}';
  }
  return null;
}

/// Alternativa para nombres con símbolos que Android rechaza: los cambia por
/// gemelos visuales (｜ ＊ ％ ＄ …) que sí se pueden guardar.
String toSafeName(String name) {
  const map = {
    '"': '＂', '*': '＊', '/': '／', ':': '：', '<': '＜', '>': '＞',
    '?': '？', '\\': '＼', '|': '｜', '%': '％', '\$': '＄',
  };
  return name.split('').map((c) => map[c] ?? c).join();
}
