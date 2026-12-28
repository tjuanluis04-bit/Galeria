package com.galeria.app.galeria_app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import android.media.MediaCodec
import android.media.MediaMetadataRetriever
import android.provider.DocumentsContract
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer

class MainActivity : FlutterActivity() {
    private val channelName = "com.galeria.app/highlight"
    private val mediaPool = java.util.concurrent.Executors.newFixedThreadPool(3)

    // Devuelve un fotograma como bytes, o lo guarda en outPath y devuelve la ruta.
    private fun encodeFrame(
        retriever: MediaMetadataRetriever, timeMs: Long, maxWidth: Int,
        quality: Int, png: Boolean, outPath: String?
    ): Any? {
        var bitmap = retriever.getFrameAtTime(timeMs * 1000L, MediaMetadataRetriever.OPTION_CLOSEST)
            ?: return null
        if (maxWidth > 0 && bitmap.width != maxWidth) {
            val height = Math.round(maxWidth.toFloat() / bitmap.width * bitmap.height).coerceAtLeast(1)
            bitmap = Bitmap.createScaledBitmap(bitmap, maxWidth, height, true)
        }
        return encode(bitmap, quality, png, outPath)
    }

    // Bytes comprimidos, o guarda en outPath y devuelve la ruta.
    private fun encode(bitmap: Bitmap, quality: Int, png: Boolean, outPath: String?): Any? {
        val format = if (png) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
        if (outPath == null) {
            val stream = java.io.ByteArrayOutputStream()
            bitmap.compress(format, quality, stream)
            return stream.toByteArray()
        }
        val temp = java.io.File("$outPath.tmp")
        temp.outputStream().use { bitmap.compress(format, quality, it) }
        return if (temp.renameTo(java.io.File(outPath))) outPath else null
    }

    // Foto reducida y derecha. Con cover, side es el lado corto; si no, el largo.
    private fun decodeImage(path: String, side: Int, cover: Boolean): Bitmap? {
        fun scale(w: Int, h: Int): Float {
            val wanted = side.toFloat() / (if (cover) minOf(w, h) else maxOf(w, h))
            return minOf(1f, wanted, side * 4f / maxOf(w, h))
        }
        if (Build.VERSION.SDK_INT >= 28) {
            val source = ImageDecoder.createSource(java.io.File(path))
            return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                val s = scale(info.size.width, info.size.height)
                decoder.setTargetSize(
                    Math.round(info.size.width * s).coerceAtLeast(1),
                    Math.round(info.size.height * s).coerceAtLeast(1)
                )
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        }
        // Android 7 y 8: BitmapFactory y la orientación EXIF a mano.
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val s = scale(bounds.outWidth, bounds.outHeight)
        var sample = 1
        while (sample * 2 * s <= 1f) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val bitmap = BitmapFactory.decodeFile(path, options) ?: return null
        val orientation = try {
            ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
        } catch (e: Exception) { 1 }
        val degrees = when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        if (degrees == 0f) return bitmap
        val matrix = Matrix().apply { postRotate(degrees) }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.galeria.app/system")
            .setMethodCallHandler { call, result ->
                if (call.method != "openSystemFiles") {
                    result.notImplemented()
                } else if (openSystemFiles()) {
                    result.success(true)
                } else {
                    result.error("NO_FILES_APP", "No hay app Archivos disponible", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.galeria.app/media")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                if (path == null || call.method !in listOf("frame", "duration", "image")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val timeMs = call.argument<Number>("timeMs")?.toLong() ?: 0L
                val maxWidth = call.argument<Int>("maxWidth") ?: 0
                val quality = call.argument<Int>("quality") ?: 100
                val png = call.argument<Boolean>("png") ?: false
                val outPath = call.argument<String>("outPath")
                val side = call.argument<Int>("side") ?: 512
                val cover = call.argument<Boolean>("cover") ?: true
                mediaPool.execute {
                    var value: Any? = null
                    if (call.method == "image") {
                        try {
                            value = decodeImage(path, side, cover)?.let { encode(it, quality, png, outPath) }
                        } catch (e: Throwable) {
                            value = null
                        }
                    } else {
                        val retriever = MediaMetadataRetriever()
                        try {
                            retriever.setDataSource(path)
                            value = if (call.method == "duration") {
                                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                            } else {
                                encodeFrame(retriever, timeMs, maxWidth, quality, png, outPath)
                            }
                        } catch (e: Throwable) {
                            value = null
                        } finally {
                            try { retriever.release() } catch (e: Exception) {}
                        }
                    }
                    Handler(Looper.getMainLooper()).post { result.success(value) }
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            if (call.method != "generate") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val sourcePath = call.argument<String>("sourcePath")
            val outputPath = call.argument<String>("outputPath")
            @Suppress("UNCHECKED_CAST")
            val rawSegments = call.argument<List<Map<String, Any>>>("segments")

            if (sourcePath == null || outputPath == null || rawSegments == null || rawSegments.isEmpty()) {
                result.error("BAD_ARGS", "Faltan parámetros para generar el highlight", null)
                return@setMethodCallHandler
            }

            val ranges = rawSegments.map { seg ->
                val startMs = (seg["startMs"] as Number).toLong()
                val endMs = (seg["endMs"] as Number).toLong()
                Pair(startMs * 1000L, endMs * 1000L) // a microsegundos
            }

            // El trabajo pesado va en un hilo aparte para no trabar la
            // interfaz; la respuesta a Flutter se manda de vuelta en el hilo
            // principal, que es lo que espera el canal de método.
            Thread {
                try {
                    generateHighlight(sourcePath, outputPath, ranges)
                    Handler(Looper.getMainLooper()).post { result.success(outputPath) }
                } catch (e: Exception) {
                    Handler(Looper.getMainLooper()).post {
                        result.error("HIGHLIGHT_ERROR", e.message ?: e.toString(), null)
                    }
                }
            }.start()
        }
    }

    /**
     * Corta varios tramos de un video y los une en un archivo nuevo, SIN
     * volver a codificar el video (copia los fotogramas comprimidos tal cual
     * vienen de un lado al otro). Por eso es rápido y no necesita ninguna
     * librería externa: solo usa MediaExtractor/MediaMuxer, que Android trae
     * de fábrica desde siempre.
     *
     * Limitación esperada de este método (no es un error): como no se
     * recodifica, cada tramo de video tiene que empezar en el fotograma
     * clave más cercano al tiempo pedido, no en el milisegundo exacto. En la
     * práctica la diferencia es de una fracción de segundo.
     */
    /** Abre la app "Archivos" de Android (en muchos equipos deja ver Android/data). */
    private fun openSystemFiles(): Boolean {
        try {
            val uri = DocumentsContract.buildRootUri("com.android.externalstorage.documents", "primary")
            startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "vnd.android.document/root"))
            return true
        } catch (_: Exception) {
        }
        for (pkg in listOf("com.google.android.documentsui", "com.android.documentsui")) {
            try {
                startActivity(Intent().setClassName(pkg, "com.android.documentsui.files.FilesActivity"))
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun generateHighlight(sourcePath: String, outputPath: String, ranges: List<Pair<Long, Long>>) {
        val videoExtractor = MediaExtractor()
        videoExtractor.setDataSource(sourcePath)
        val audioExtractor = MediaExtractor()
        audioExtractor.setDataSource(sourcePath)

        var videoTrack = -1
        var videoFormat: MediaFormat? = null
        for (i in 0 until videoExtractor.trackCount) {
            val format = videoExtractor.getTrackFormat(i)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("video/")) {
                videoTrack = i
                videoFormat = format
                break
            }
        }
        if (videoTrack == -1 || videoFormat == null) {
            throw Exception("Este video no tiene una pista de video que se pueda leer")
        }

        var audioTrack = -1
        var audioFormat: MediaFormat? = null
        for (i in 0 until audioExtractor.trackCount) {
            val format = audioExtractor.getTrackFormat(i)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("audio/")) {
                audioTrack = i
                audioFormat = format
                break
            }
        }

        videoExtractor.selectTrack(videoTrack)
        if (audioTrack != -1) audioExtractor.selectTrack(audioTrack)

        val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        // Sin esto, los videos grabados en vertical salen acostados.
        try {
            val retriever = MediaMetadataRetriever()
            retriever.setDataSource(sourcePath)
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            retriever.release()
            muxer.setOrientationHint(rotation)
        } catch (_: Exception) {
        }
        val muxerVideoTrack = muxer.addTrack(videoFormat)
        val muxerAudioTrack = if (audioTrack != -1 && audioFormat != null) muxer.addTrack(audioFormat) else -1
        muxer.start()

        val buffer = ByteBuffer.allocate(4 * 1024 * 1024)
        val bufferInfo = MediaCodec.BufferInfo()
        var cumulativeOffsetUs = 0L
        var wroteAnySample = false

        try {
            for ((startUs, endUs) in ranges) {
                val segmentDurationUs = (endUs - startUs).coerceAtLeast(1)

                // ---- Video de este tramo ----
                // Se busca el fotograma clave ANTERIOR (no el "más cercano"): así
                // el tramo nunca arranca después de lo pedido ni deja un hueco.
                videoExtractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                var firstVideoTimeUs = -1L
                var segmentEndUs = cumulativeOffsetUs
                while (true) {
                    if (videoExtractor.sampleTrackIndex != videoTrack) {
                        if (!videoExtractor.advance()) break else continue
                    }
                    val sampleTime = videoExtractor.sampleTime
                    if (sampleTime < 0 || sampleTime > endUs) break
                    if (firstVideoTimeUs < 0) firstVideoTimeUs = sampleTime
                    buffer.clear()
                    val size = videoExtractor.readSampleData(buffer, 0)
                    if (size < 0) break
                    bufferInfo.offset = 0
                    bufferInfo.size = size
                    bufferInfo.flags = videoExtractor.sampleFlags
                    bufferInfo.presentationTimeUs = cumulativeOffsetUs + (sampleTime - firstVideoTimeUs)
                    muxer.writeSampleData(muxerVideoTrack, buffer, bufferInfo)
                    wroteAnySample = true
                    if (bufferInfo.presentationTimeUs > segmentEndUs) segmentEndUs = bufferInfo.presentationTimeUs
                    if (!videoExtractor.advance()) break
                }

                // ---- Audio de este tramo (si el video tiene) ----
                if (audioTrack != -1 && muxerAudioTrack != -1) {
                    // El audio arranca en el MISMO punto en que realmente arrancó
                    // el video de este tramo (que puede ser un poco antes de lo
                    // pedido por el fotograma clave): así imagen y sonido no se
                    // desfasan en cada escena.
                    val audioStartUs = if (firstVideoTimeUs >= 0) firstVideoTimeUs else startUs
                    audioExtractor.seekTo(audioStartUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                    while (true) {
                        if (audioExtractor.sampleTrackIndex != audioTrack) {
                            if (!audioExtractor.advance()) break else continue
                        }
                        val sampleTime = audioExtractor.sampleTime
                        if (sampleTime < 0 || sampleTime > endUs) break
                        if (sampleTime < audioStartUs) {
                            if (!audioExtractor.advance()) break else continue
                        }
                        buffer.clear()
                        val size = audioExtractor.readSampleData(buffer, 0)
                        if (size < 0) break
                        bufferInfo.offset = 0
                        bufferInfo.size = size
                        bufferInfo.flags = audioExtractor.sampleFlags
                        bufferInfo.presentationTimeUs = cumulativeOffsetUs + (sampleTime - audioStartUs)
                        muxer.writeSampleData(muxerAudioTrack, buffer, bufferInfo)
                        if (bufferInfo.presentationTimeUs > segmentEndUs) segmentEndUs = bufferInfo.presentationTimeUs
                        if (!audioExtractor.advance()) break
                    }
                }

                // La siguiente escena arranca justo DESPUÉS de lo que realmente se
                // escribió (no de lo que se pidió): antes se usaba la duración
                // pedida y, si el fotograma clave caía distinto, quedaba un
                // hueco (el video se congelaba unos segundos) o un solapamiento.
                if (segmentEndUs > cumulativeOffsetUs) {
                    cumulativeOffsetUs = segmentEndUs + 33_333L
                }
            }
        } finally {
            // Importante: stop()/release() se protegen cada uno por separado.
            // Si el bloque de arriba ya falló con un error real, un error
            // SECUNDARIO aquí (por ejemplo si el muxer nunca llegó a recibir
            // ningún fotograma) NO debe tapar el mensaje del error original,
            // que es justo lo que pasaba antes ("Error during stop(), muxer
            // would have stopped already").
            try {
                muxer.stop()
            } catch (_: Exception) {
            }
            try {
                muxer.release()
            } catch (_: Exception) {
            }
            try {
                videoExtractor.release()
            } catch (_: Exception) {
            }
            try {
                audioExtractor.release()
            } catch (_: Exception) {
            }
        }

        if (!wroteAnySample) {
            throw Exception(
                "No se pudo extraer ningún fotograma de los tramos pedidos. " +
                    "Puede que el video sea muy corto para la configuración elegida."
            )
        }
    }
}
