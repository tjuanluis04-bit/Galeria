# Galería

App Flutter para Android que permite ver fotos y videos organizados por carpetas
y subcarpetas del celular, con gestión de archivos y edición avanzada incluida.

## Funciones incluidas

- Navegar por las carpetas reales del almacenamiento (`/storage/emulated/0`) y
  también por la tarjeta SD si el celular tiene una, con subcarpetas dentro de
  carpetas, ilimitado.
- Ver fotos a pantalla completa (con zoom) y reproducir videos, deslizando
  hacia los lados para pasar al siguiente/anterior sin volver a la grilla.
- Miniaturas reales de video (un fotograma real, no un ícono), con duración o
  tamaño superpuesto (elegible desde el menú de vista), cacheadas en memoria y
  generadas de a pocas a la vez para que no se trabe el scroll.
- Control de velocidad de reproducción de 0.25x a 10x, silenciar, ajustar
  brillo y volumen con un control deslizante, ajuste de aspecto
  (ajustar/rellenar/estirar), doble toque a los costados para retroceder o
  adelantar 10s, reproducción del siguiente video automática (con opción de
  repetir el actual en su lugar).
- Tamaño de fotos y videos (botón de info en cada miniatura, en el visor y en
  el reproductor).
- Casilla de selección circular en el visor (fotos y videos) para marcar
  varios mientras deslizás y moverlos todos juntos, además de la selección
  múltiple ya existente en la grilla (con "seleccionar todo").
- Mover, crear, renombrar y borrar carpetas y subcarpetas, con selección
  múltiple de carpetas y confirmación antes de borrar.
- Orden de fotos/videos y de carpetas por nombre, tamaño, duración o cantidad
  de archivos, ascendente o descendente.
- Filtro de contenido (todo / solo imágenes / solo videos) y columnas de
  grilla ajustables.
- Categorías propias para acceder rápido a ciertas carpetas al mover
  contenido (ej. "Amor", "Verde"), asignables desde el menú ⋮ de cada carpeta.
- Generador de mosaico ("contact sheet") de cualquier video: cantidad de
  imágenes, rango de tiempo, filas/columnas manuales, margen con o sin color,
  marca de tiempo por imagen, y detección de escenas (heurística que
  prioriza cambios de plano reales en vez de cortar por tiempo fijo).
- Todos los ajustes de vista y de reproducción se guardan en el celular y se
  recuerdan la próxima vez que abrís la app.

## Carpetas protegidas por el sistema (Android/data, Android/obb)

Desde Android 11, el sistema operativo bloquea el acceso a las carpetas de
datos de otras apps (`Android/data/<paquete>`, `Android/obb/<paquete>`) para
**cualquier app**, incluso con el permiso de "Administrar almacenamiento"
concedido. No es una limitación de esta app: es una restricción de privacidad
que Google impuso a nivel de sistema operativo, y no hay forma de saltársela
sin herramientas externas (root, ADB, o una app puente como Shizuku).

Se probó agregar soporte para Shizuku en una versión anterior, pero la
librería que permite usarlo desde Flutter (`shizuku_api`) trae dependencias
internas incompatibles con las versiones actuales de Android/Gradle, y
rompía la compilación de forma reiterada. Se decidió sacarla para mantener el
proyecto estable.

**Alternativa real que sí es compatible con Android moderno:** el sistema
operativo tiene su propio mecanismo pensado exactamente para este caso, el
**Storage Access Framework (SAF)**. Con SAF, la propia app le pide al sistema
que abra su selector de carpetas nativo; el usuario elige (por ejemplo)
`Android/data/com.whatsapp`, y desde ese momento la app queda autorizada a
leer/escribir ahí sin pedir el permiso de nuevo, sin instalar nada externo ni
usar ADB o root. Es el método que usan los administradores de archivos
"serios" en Android 11+.

Esto todavía no está integrado en este proyecto (para no repetir el mismo
problema de agregar una dependencia nueva sin poder probarla primero). Si
querés que lo agregue en una próxima vuelta, avisame y lo hacemos como un
cambio aparte, bien probado antes de entregarlo.

## Cómo compilar el APK con GitHub Actions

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
6. Pasa el APK a tu celular e instálalo (Android te pedirá permitir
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
  screens/gallery_screen.dart        -> navegador de carpetas + grilla
  screens/media_viewer_screen.dart   -> visor deslizable (fotos y videos)
  screens/mosaic_screen.dart         -> generador de mosaico de fotogramas
android_overrides/AndroidManifest.xml -> permisos, se copia sobre el generado
.github/workflows/build.yml         -> compila el APK en GitHub Actions
```

## Notas

- El proyecto no incluye la carpeta `android/` completa: GitHub Actions la
  genera automáticamente en cada build con `flutter create`, y luego le aplica
  los permisos personalizados y ajustes de versión de Android necesarios.
- El mosaico se genera enteramente en el celular, componiendo los fotogramas
  con Flutter. En videos muy largos o con muchas imágenes en el mosaico, la
  generación puede tardar unos segundos; se muestra una barra de progreso.
