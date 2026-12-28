import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/file_utils.dart';

enum VideoIndicator { duration, size, off }

enum SortField { dateDefault, name, size, duration }

enum FolderSortField { name, size, fileCount, modified }

enum ContentFilter { all, images, videos, favorites }

/// Ajustes de visualización y de reproducción, guardados en el dispositivo
/// (se recuerdan entre aperturas de la app, así no hay que volver a
/// configurarlos cada vez). Todo se mantiene también en memoria para no
/// tener que leer SharedPreferences constantemente.
class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  SharedPreferences? _prefs;

  // ---- Cuadrícula / carpetas ----
  VideoIndicator videoIndicator = VideoIndicator.duration;
  SortField sortField = SortField.dateDefault;
  bool sortDescending = true; // true = más reciente/grande/largo arriba
  ContentFilter contentFilter = ContentFilter.all;
  int gridColumns = 3;
  FolderSortField folderSortField = FolderSortField.name;
  bool folderSortDescending = false;

  // ---- Reproductor de video ----
  int videoFitIndex = 0; // 0=ajustar, 1=rellenar, 2=estirar
  bool videoLoop = false;
  bool videoMuted = false;
  double videoVolume = 1.0;
  double videoSpeed = 1.0;
  double videoBrightness = -1; // -1 = sin override, usar el brillo del sistema

  // ---- Mosaico ----
  double mosaicGutter = 4;
  int mosaicGutterColorIndex = 0;
  bool mosaicManualGrid = false;
  int mosaicCols = 3;
  int mosaicRows = 3;
  int mosaicTileCount = 9;
  bool mosaicSceneDetection = false;
  bool mosaicShowTimestamps = false;

  // ---- Presentación de imágenes (slideshow) ----
  double slideshowSeconds = 3;

  // ---- Velocidad al mantener presionados los laterales del video ----
  double holdSpeed = 2.0;

  // ---- Ajustes de vista: generales o solo para una carpeta ----
  // Los campos de arriba (sortField, contentFilter, gridColumns...) siempre
  // tienen los valores ACTIVOS de la carpeta que se está viendo. Los
  // generales se guardan aparte en _globalView, y las carpetas con ajustes
  // propios en _folderOverrides.
  Map<String, dynamic> _globalView = {};
  Map<String, Map<String, dynamic>> _folderOverrides = {};
  String? _activePath;
  bool applyToFolderOnly = false;

  Map<String, dynamic> _viewSnapshot() => {
        'sort': sortField.index,
        'sortDesc': sortDescending,
        'filter': contentFilter.index,
        'cols': gridColumns,
        'fSort': folderSortField.index,
        'fSortDesc': folderSortDescending,
      };

  T _enumAt<T>(List<T> values, dynamic i, T fallback) {
    if (i is int && i >= 0 && i < values.length) return values[i];
    return fallback;
  }

  void _applyView(Map<String, dynamic> m) {
    sortField = _enumAt(SortField.values, m['sort'], SortField.dateDefault);
    sortDescending = (m['sortDesc'] as bool?) ?? true;
    contentFilter = _enumAt(ContentFilter.values, m['filter'], ContentFilter.all);
    gridColumns = (m['cols'] as int?) ?? 3;
    folderSortField = _enumAt(FolderSortField.values, m['fSort'], FolderSortField.name);
    folderSortDescending = (m['fSortDesc'] as bool?) ?? false;
  }

  /// Activa los ajustes de vista de esa carpeta (los propios si los tiene,
  /// si no los generales). Se llama cada vez que se carga una carpeta.
  void activateFor(String path) {
    _activePath = path;
    final o = _folderOverrides[path];
    if (o != null) {
      _applyView(o);
      applyToFolderOnly = true;
    } else {
      _applyView(_globalView);
      applyToFolderOnly = false;
    }
  }

  /// Cambia el alcance del menú de vista: solo esta carpeta o todas.
  Future<void> setApplyToFolderOnly(bool value) async {
    applyToFolderOnly = value;
    final path = _activePath;
    if (path != null) {
      if (value) {
        _folderOverrides[path] = _viewSnapshot();
      } else {
        _folderOverrides.remove(path);
        _applyView(_globalView);
      }
    }
    await _save();
  }

  Future<void> _saveView() async {
    final path = _activePath;
    if (applyToFolderOnly && path != null) {
      _folderOverrides[path] = _viewSnapshot();
    } else {
      if (path != null) _folderOverrides.remove(path);
      _globalView = _viewSnapshot();
    }
    await _save();
  }

  /// Al renombrar o mover una carpeta, sus ajustes de vista propios (y los de
  /// sus subcarpetas) siguen a la nueva ruta.
  Future<void> moveFolder(String from, String to) async {
    if (from == to) return;
    final moved = <String, Map<String, dynamic>>{};
    _folderOverrides.removeWhere((path, view) {
      final target = rebasePath(path, from, to);
      if (target != path) moved[target] = view;
      // También se quitan restos de una carpeta anterior con el nombre nuevo.
      return target != path || path == to || path.startsWith('$to/');
    });
    _folderOverrides.addAll(moved);
    final active = _activePath;
    if (active != null) _activePath = rebasePath(active, from, to);
    await _save();
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final p = _prefs!;
    videoIndicator = VideoIndicator.values[p.getInt('videoIndicator') ?? 0];
    sortField = SortField.values[p.getInt('sortField') ?? 0];
    sortDescending = p.getBool('sortDescending') ?? true;
    contentFilter = ContentFilter.values[p.getInt('contentFilter') ?? 0];
    gridColumns = p.getInt('gridColumns') ?? 3;
    folderSortField = FolderSortField.values[p.getInt('folderSortField') ?? 0];
    folderSortDescending = p.getBool('folderSortDescending') ?? false;

    videoFitIndex = p.getInt('videoFitIndex') ?? 0;
    videoLoop = p.getBool('videoLoop') ?? false;
    videoMuted = p.getBool('videoMuted') ?? false;
    videoVolume = p.getDouble('videoVolume') ?? 1.0;
    videoSpeed = p.getDouble('videoSpeed') ?? 1.0;
    videoBrightness = p.getDouble('videoBrightness') ?? -1;

    mosaicGutter = p.getDouble('mosaicGutter') ?? 4;
    mosaicGutterColorIndex = p.getInt('mosaicGutterColorIndex') ?? 0;
    mosaicManualGrid = p.getBool('mosaicManualGrid') ?? false;
    mosaicCols = p.getInt('mosaicCols') ?? 3;
    mosaicRows = p.getInt('mosaicRows') ?? 3;
    mosaicTileCount = p.getInt('mosaicTileCount') ?? 9;
    mosaicSceneDetection = p.getBool('mosaicSceneDetection') ?? false;
    mosaicShowTimestamps = p.getBool('mosaicShowTimestamps') ?? false;

    slideshowSeconds = p.getDouble('slideshowSeconds') ?? 3;
    holdSpeed = p.getDouble('holdSpeed') ?? 2.0;

    final raw = p.getString('folderOverrides');
    if (raw != null) {
      try {
        final d = jsonDecode(raw) as Map<String, dynamic>;
        _folderOverrides = d.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      } catch (_) {
        _folderOverrides = {};
      }
    }
    // Lo que se acaba de leer de disco son los ajustes generales.
    _globalView = _viewSnapshot();
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setInt('videoIndicator', videoIndicator.index);
    // Los ajustes de vista que se guardan aquí son siempre los GENERALES
    // (los de una carpeta con ajustes propios van aparte, en folderOverrides).
    final g = _globalView.isEmpty ? _viewSnapshot() : _globalView;
    await p.setInt('sortField', (g['sort'] as int?) ?? 0);
    await p.setBool('sortDescending', (g['sortDesc'] as bool?) ?? true);
    await p.setInt('contentFilter', (g['filter'] as int?) ?? 0);
    await p.setInt('gridColumns', (g['cols'] as int?) ?? 3);
    await p.setInt('folderSortField', (g['fSort'] as int?) ?? 0);
    await p.setBool('folderSortDescending', (g['fSortDesc'] as bool?) ?? false);
    await p.setString('folderOverrides', jsonEncode(_folderOverrides));

    await p.setInt('videoFitIndex', videoFitIndex);
    await p.setBool('videoLoop', videoLoop);
    await p.setBool('videoMuted', videoMuted);
    await p.setDouble('videoVolume', videoVolume);
    await p.setDouble('videoSpeed', videoSpeed);
    await p.setDouble('videoBrightness', videoBrightness);

    await p.setDouble('mosaicGutter', mosaicGutter);
    await p.setInt('mosaicGutterColorIndex', mosaicGutterColorIndex);
    await p.setBool('mosaicManualGrid', mosaicManualGrid);
    await p.setInt('mosaicCols', mosaicCols);
    await p.setInt('mosaicRows', mosaicRows);
    await p.setInt('mosaicTileCount', mosaicTileCount);
    await p.setBool('mosaicSceneDetection', mosaicSceneDetection);
    await p.setBool('mosaicShowTimestamps', mosaicShowTimestamps);

    await p.setDouble('slideshowSeconds', slideshowSeconds);
    await p.setDouble('holdSpeed', holdSpeed);
  }

  Future<void> setVideoIndicator(VideoIndicator v) async {
    videoIndicator = v;
    await _save();
  }

  Future<void> setSort(SortField field, {bool? descending}) async {
    sortField = field;
    if (descending != null) sortDescending = descending;
    await _saveView();
  }

  Future<void> toggleSortDirection() async {
    sortDescending = !sortDescending;
    await _saveView();
  }

  Future<void> setContentFilter(ContentFilter f) async {
    contentFilter = f;
    await _saveView();
  }

  Future<void> setGridColumns(int columns) async {
    gridColumns = columns;
    await _saveView();
  }

  Future<void> setFolderSort(FolderSortField field, {bool? descending}) async {
    folderSortField = field;
    if (descending != null) folderSortDescending = descending;
    await _saveView();
  }

  Future<void> toggleFolderSortDirection() async {
    folderSortDescending = !folderSortDescending;
    await _saveView();
  }

  Future<void> setVideoPlayerPrefs({
    int? fitIndex,
    bool? loop,
    bool? muted,
    double? volume,
    double? speed,
    double? brightness,
  }) async {
    if (fitIndex != null) videoFitIndex = fitIndex;
    if (loop != null) videoLoop = loop;
    if (muted != null) videoMuted = muted;
    if (volume != null) videoVolume = volume;
    if (speed != null) videoSpeed = speed;
    if (brightness != null) videoBrightness = brightness;
    await _save();
  }

  Future<void> setMosaicPrefs({
    double? gutter,
    int? gutterColorIndex,
    bool? manualGrid,
    int? cols,
    int? rows,
    int? tileCount,
    bool? sceneDetection,
    bool? showTimestamps,
  }) async {
    if (gutter != null) mosaicGutter = gutter;
    if (gutterColorIndex != null) mosaicGutterColorIndex = gutterColorIndex;
    if (manualGrid != null) mosaicManualGrid = manualGrid;
    if (cols != null) mosaicCols = cols;
    if (rows != null) mosaicRows = rows;
    if (tileCount != null) mosaicTileCount = tileCount;
    if (sceneDetection != null) mosaicSceneDetection = sceneDetection;
    if (showTimestamps != null) mosaicShowTimestamps = showTimestamps;
    await _save();
  }

  Future<void> setSlideshowSeconds(double seconds) async {
    slideshowSeconds = seconds;
    await _save();
  }

  Future<void> setHoldSpeed(double speed) async {
    holdSpeed = speed;
    await _save();
  }
}
