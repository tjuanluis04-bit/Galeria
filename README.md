# Galería

App Flutter para Android que permite ver fotos y videos organizados por carpetas
y subcarpetas del teléfono, con gestión de archivos y edición avanzada incluida.

## Funciones incluidas

- Navegar por las carpetas reales del almacenamiento (`/storage/emulated/0`) y
  también por la tarjeta SD si el teléfono tiene una, con subcarpetas dentro de
  carpetas, ilimitado.
- Ver fotos a pantalla completa (con zoom) y reproducir videos, deslizando
  hacia los lados para pasar al siguiente/anterior sin volver a la cuadrícula.
- Miniaturas reales de video (un fotograma real, no un ícono), con duración o
  tamaño superpuesto (elegible desde el menú de vista), cacheadas en memoria y
  generadas de a pocas a la vez para que no se congele el desplazamiento.
- Control de velocidad de reproducción de 0.25x a 10x, silenciar, ajustar
  brillo y volumen con un control deslizante, ajuste de aspecto
  (ajustar/rellenar/estirar), doble toque a los costados para retroceder o
  adelantar 10s, reproducción del siguiente video automática (con opción de
  repetir el actual en su lugar).
- Tamaño de fotos y videos (botón de info en cada miniatura, en el visor y en
  el reproductor).
- Casilla de selección circular en el visor (fotos y videos) para marcar
  varios mientras deslizas y moverlos todos juntos, además de la selección
  múltiple ya existente en la cuadrícula (con "seleccionar todo").
- Mover, crear, renombrar y borrar carpetas y subcarpetas, con selección
  múltiple de carpetas y confirmación antes de borrar.
- Orden de fotos/videos y de carpetas por nombre, tamaño, duración o cantidad
  de archivos, ascendente o descendente.
- Filtro de contenido (todo / solo imágenes / solo videos) y columnas de
  cuadrícula ajustables.
- Categorías propias para acceder rápido a ciertas carpetas al mover
  contenido (ej. "Amor", "Verde"), asignables desde el menú ⋮ de cada carpeta.
- Generador de mosaico ("contact sheet") de cualquier video: cantidad de
  imágenes, rango de tiempo, filas/columnas manuales, margen con o sin color,
  marca de tiempo por imagen, y detección de escenas (heurística que
  prioriza cambios de plano reales en vez de cortar por tiempo fijo).
- Todos los ajustes de vista y de reproducción se guardan en el teléfono y se
  recuerdan la próxima vez que abres la app.
- Navegación por toques laterales en el visor: un toque cerca del borde
  izquierdo/derecho de una foto o video pasa al anterior/siguiente, sin
  necesidad de deslizar. En video convive con el doble-toque de avance/
  retroceso de 10s en la misma zona.
- Selección por arrastre en la cuadrícula: mantén presionada una foto/video y,
  sin soltar el dedo, desliza sobre otras para ir marcándolas en lote (igual
  que seleccionar texto arrastrando el cursor). El botón de mover ya
  existente mueve todo lo marcado así.
- Zoom interactivo (pellizcar con dos dedos) en fotos y videos, con un botón
  de "Restablecer zoom" que aparece automáticamente apenas se altera el
  encuadre original.

## Carpetas protegidas por el sistema (Android/data, Android/obb)

Desde Android 11, el sistema operativo bloquea el acceso a las carpetas de
datos de otras apps (`Android/data/<paquete>`, `Android/obb/<paquete>`) para
**cualquier app**, incluso con el permiso de "Administrar almacenamiento"
concedido. No es una limitación de esta app: es una restricción de privacidad
que Google impuso a nivel de sistema operativo.

Se probó agregar soporte para Shizuku en una versión anterior, pero la
librería que permite usarlo desde Flutter (`shizuku_api`) trae dependencias
internas incompatibles con las versiones actuales de Android/Gradle, y
rompía la compilación de forma reiterada. Se decidió sacarla para mantener el
proyecto estable.

**Corrección importante:** en una respuesta anterior se mencionó que el
**Storage Access Framework (SAF)** podía ser una alternativa a Shizuku para
esto. Eso fue un error — se investigó más a fondo y el propio selector de
carpetas de SAF (`ACTION_OPEN_DOCUMENT_TREE`) **bloquea explícitamente** la
selección de `Android/data`, `Android/obb` y sus subcarpetas desde Android 11
en adelante, exactamente igual que el resto de las APIs de archivos. Es una
restricción impuesta a nivel del selector del sistema operativo, no algo que
dependa de qué librería se use.

En resumen: **no existe ninguna forma, sin root ni ADB, de que una app normal
navegue el contenido de `Android/data` de otras apps en Android 11+.** Esto
incluye a los administradores de archivos más conocidos (Google Files,
administradores de fabricantes, etc.), que tampoco pueden entrar ahí salvo
con permisos especiales de sistema que no están disponibles para apps de
terceros. El resto del almacenamiento (DCIM, Pictures, Download, carpetas
propias, tarjeta SD, etc.) funciona con normalidad.

## Highlight reel (video resumen)

Genera un video nuevo (de verdad, no una imagen) uniendo varias escenas
cortas repartidas a lo largo del video original. Se accede desde el ícono
🎬 en el visor de video, a la izquierda del ícono de mosaico.

A diferencia de todo lo demás en la app, esto usa código nativo de Android
(`MediaExtractor`/`MediaMuxer`, las clases que Android trae de fábrica para
cortar/unir video sin volver a codificarlo) en vez de un paquete de Flutter.
Se decidió así después de que `ffmpeg_kit_flutter` — la alternativa
"estándar" para esto — resultó estar retirada y sin poder instalarse. Al no
depender de ninguna librería externa, no debería traer los problemas de
compilación que tuvimos con otros paquetes en este proyecto.

**Es la primera vez en este proyecto que se toca código nativo Kotlin propio
(`android_overrides/MainActivity.kt`)**, así que a diferencia del resto de
la app, esta función concreta no viene ya probada por el uso repetido a lo
largo de la conversación. Si al generar un highlight aparece un error,
compártelo tal cual aparece en pantalla para poder ajustarlo.

Limitación esperada (no es un error): como no se recodifica el video, cada
escena empieza en el fotograma clave más cercano al tiempo pedido, no en el
milisegundo exacto — la diferencia es de una fracción de segundo.



1. Crea un repositorio nuevo en GitHub (puede ser privado).
2. Sube TODO el contenido de esta carpeta (`galeria_app/`) a la raíz de ese
   repositorio (respeta la estructura de carpetas, incluida `.github/workflows/`).
3. Entra a la pestaña **Actions** del repositorio en GitHub. Si Actions está
   desactivado, actívalo.
4. El workflow **"Build APK"** se ejecuta automáticamente al hacer push a la
   rama `main`. También puedes lanzarlo manualmente desde Actions → Build APK
   → "Run workflow".
5. Cuando termine (en verde ✅), entra a esa ejecución y baja hasta
   **Artifacts**: ahí aparece `galeria-apk` para descargar. Es un .zip que
   contiene `app-release.apk`.
6. Pasa el APK a tu teléfono e instálalo (Android te pedirá permitir
   "instalar apps de fuentes desconocidas" la primera vez).

### Comandos equivalentes en tu propia PC (opcional)

Si en algún momento tienes Flutter instalado localmente, también puedes hacer:

```bash
flutter create --platforms=android --org com.galeria.app .
cp android_overrides/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
flutter pub get
flutter build apk --release
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`.

## Permisos

La primera vez que abras la app te pedirá el permiso "Acceso a todos los
archivos" (Administrar almacenamiento). Es necesario para poder leer, mover,
crear y borrar carpetas en cualquier ubicación del almacenamiento normal, no
solo en el álbum de fotos del sistema (con la excepción de Android/data y
Android/obb, explicada arriba).

## Estructura del proyecto

```
lib/
  main.dart                          -> punto de entrada, pide permisos
  utils/file_utils.dart              -> helpers (tamaños, extensiones, rutas)
  services/file_ops.dart             -> crear/mover/renombrar/borrar
  services/settings_service.dart     -> ajustes persistentes (orden, filtro,
                                         video, mosaico, etc.)
  services/category_service.dart     -> categorías de carpetas para mover
  services/folder_stats.dart         -> conteo/tamaño de cada carpeta
  services/storage_roots.dart        -> detección de tarjeta SD
  services/thumbnail_cache.dart      -> miniaturas reales de video + duración,
                                         cacheadas y con límite de concurrencia
  widgets/video_tile_thumbnail.dart  -> miniatura de video con indicador
  widgets/move_picker_sheet.dart     -> selector de carpeta destino (con
                                         categorías) al mover
  screens/gallery_screen.dart        -> navegador de carpetas + cuadrícula
  screens/gallery/                   -> partes de gallery_screen
  screens/viewer/                    -> partes del visor
  services/backup_service.dart       -> exportar/importar datos
  services/video_frames.dart         -> fotogramas y duración (nativo)
  screens/media_viewer_screen.dart   -> visor deslizable (fotos y videos)
  screens/mosaic_screen.dart         -> generador de mosaico de fotogramas
android_overrides/AndroidManifest.xml -> permisos, se copia sobre el generado
.github/workflows/build.yml         -> compila el APK en GitHub Actions
```

## Notas

- El proyecto no incluye la carpeta `android/` completa: GitHub Actions la
  genera automáticamente en cada build con `flutter create`, y luego le aplica
  los permisos personalizados y ajustes de versión de Android necesarios.
- El mosaico se genera enteramente en el teléfono, componiendo los fotogramas
  con Flutter. En videos muy largos o con muchas imágenes en el mosaico, la
  generación puede tardar unos segundos; se muestra una barra de progreso.
