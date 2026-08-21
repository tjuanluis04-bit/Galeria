import 'package:shared_preferences/shared_preferences.dart';

enum VideoIndicator { duration, size, off }

enum SortField { dateDefault, name, size, duration }

enum FolderSortField { name, size, fileCount }

enum ContentFilter { all, images, videos }

/// Ajustes de visualización y de reproducción, guardados en el dispositivo
/// (se recuerdan entre aperturas de la app, así no hay que volver a
/// configurarlos cada vez). Todo se mantiene también en memoria para no
/// tener que leer SharedPreferences constantemente.
class SettingsService {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  SharedPreferences? _prefs;

  // ---- Grilla / carpetas ----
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
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setInt('videoIndicator', videoIndicator.index);
    await p.setInt('sortField', sortField.index);
    await p.setBool('sortDescending', sortDescending);
    await p.setInt('contentFilter', contentFilter.index);
    await p.setInt('gridColumns', gridColumns);
    await p.setInt('folderSortField', folderSortField.index);
    await p.setBool('folderSortDescending', folderSortDescending);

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
  }

  Future<void> setVideoIndicator(VideoIndicator v) async {
    videoIndicator = v;
    await _save();
  }

  Future<void> setSort(SortField field, {bool? descending}) async {
    sortField = field;
    if (descending != null) sortDescending = descending;
    await _save();
  }

  Future<void> toggleSortDirection() async {
    sortDescending = !sortDescending;
    await _save();
  }

  Future<void> setContentFilter(ContentFilter f) async {
    contentFilter = f;
    await _save();
  }

  Future<void> setGridColumns(int columns) async {
    gridColumns = columns;
    await _save();
  }

  Future<void> setFolderSort(FolderSortField field, {bool? descending}) async {
    folderSortField = field;
    if (descending != null) folderSortDescending = descending;
    await _save();
  }

  Future<void> toggleFolderSortDirection() async {
    folderSortDescending = !folderSortDescending;
    await _save();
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
}
