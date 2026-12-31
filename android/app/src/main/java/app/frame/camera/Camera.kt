package app.frame.camera

import android.annotation.SuppressLint
import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.RectF
import android.graphics.Shader
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics as C
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.graphics.ImageFormat
import android.os.Handler
import android.os.HandlerThread
import android.provider.MediaStore
import android.util.Log
import android.util.Range
import android.util.Rational
import android.util.Size
import androidx.activity.ComponentActivity
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraEffect
import androidx.camera.core.CameraSelector
import androidx.camera.core.DynamicRange
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.MirrorMode
import androidx.camera.core.Preview
import androidx.camera.core.UseCaseGroup
import androidx.camera.core.ViewPort
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.effects.OverlayEffect
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.MediaStoreOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.log2
import kotlin.math.pow
import kotlin.math.roundToInt

/** What the screen asks for. Sent whole each time, so nothing can drift apart. */
data class Wanted(
    val video: Boolean, val front: Boolean, val photo: String, val quality: String, val fps: Int,
    val steady: Boolean, val sound: Boolean, val sky: String, val ratioW: Int, val ratioH: Int,
    val nd: Double, val exposure: String, val shutter: Double, val iso: Double, val mono: Boolean, val flash: Int,
) {
    constructor(j: JSONObject) : this(
        j.getBoolean("video"), j.getBoolean("front"), j.getString("photo"), j.getString("quality"), j.getInt("fps"),
        j.getBoolean("steady"), j.getBoolean("sound"), j.getString("sky"), j.getInt("ratioW"), j.getInt("ratioH"),
        j.getDouble("nd"), j.getString("exposure"), j.getDouble("shutter"), j.getDouble("iso"), j.getBoolean("mono"), j.getInt("flash"))

    /** Changes to these need the camera to be set up again. */
    fun setup(rotation: Int): List<Any> =
        listOf(video, front, ratioW, ratioH, rotation) + if (video) listOf(quality, fps, steady, sky) else listOf(photo)
}

@OptIn(ExperimentalCamera2Interop::class)
class FrameCamera(private val activity: ComponentActivity, private val view: PreviewView, private val tell: (String, Any) -> Unit) {
    private val main = ContextCompat.getMainExecutor(activity)
    private val work = Executors.newSingleThreadExecutor()
    private val looking = Executors.newSingleThreadExecutor()
    private val effects = Handler(HandlerThread("sky").apply { start() }.looper)
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var imageCapture: ImageCapture? = null
    private var videoCapture: VideoCapture<Recorder>? = null
    private var recording: Recording? = null
    private var overlay: OverlayEffect? = null
    private var wanted: Wanted? = null
    private var bound: List<Any>? = null
    private var stampedReadout = 0L
    private val vision = Vision({ wanted?.front == true }) { main.execute { tell("signals", it) } }

    @Volatile private var liveShutter = 1.0 / 60
    @Volatile private var liveIso = 100.0
    /** Shutter × ISO that suits the scene, kept when leaving automatic exposure. */
    private var metered: Double? = null

    val isRecording get() = recording != null

    fun apply(w: Wanted) {
        val before = wanted
        if (isRecording && before != null) {
            // The movie is fixed once it starts. Light can still change.
            wanted = before.copy(nd = w.nd, exposure = w.exposure, shutter = w.shutter, iso = w.iso)
            light(before)
            return
        }
        wanted = w
        val p = provider
        if (p == null) {
            ProcessCameraProvider.getInstance(activity).let { f -> f.addListener({ provider = f.get(); bind() }, main) }
        } else if (bound != w.setup(rotation())) bind() else light(before)
    }

    private fun rotation() = view.display?.rotation ?: 0

    // ---------- Setting up

    private fun bind() {
        val p = provider ?: return
        val w = wanted ?: return
        val side = if (w.front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
        val selector = listOf(side, CameraSelector.DEFAULT_BACK_CAMERA, CameraSelector.DEFAULT_FRONT_CAMERA)
            .firstOrNull { runCatching { p.hasCamera(it) }.getOrDefault(false) }
        if (selector == null) { tell("message", "No camera was found on this phone."); return }
        val info = p.getCameraInfo(selector)
        val turn = rotation()

        val preview = Preview.Builder().setTargetRotation(turn)
            .setResolutionSelector(shape(if (w.video) AspectRatio.RATIO_16_9 else AspectRatio.RATIO_4_3))
        Camera2Interop.Extender(preview).setSessionCaptureCallback(readout)
        val previewUse = preview.build().also { it.surfaceProvider = view.surfaceProvider }

        imageCapture = null
        videoCapture = null
        overlay?.close()
        overlay = null
        val shot = if (w.video) {
            val able = Recorder.getVideoCapabilities(info)
            val quality = qualities.firstOrNull { it.first == w.quality }?.second ?: Quality.FHD
            val recorder = Recorder.Builder().setExecutor(work).setQualitySelector(
                QualitySelector.from(quality, androidx.camera.video.FallbackStrategy.lowerQualityOrHigherThan(quality))).build()
            VideoCapture.Builder(recorder).setTargetRotation(turn).setMirrorMode(MirrorMode.MIRROR_MODE_ON_FRONT_ONLY).apply {
                if (Range(w.fps, w.fps) in info.supportedFrameRateRanges) setTargetFrameRate(Range(w.fps, w.fps))
                if (w.steady && able.isStabilizationSupported) setVideoStabilizationEnabled(true)
            }.build().also { videoCapture = it }
        } else {
            val size = w.photo.split("x").mapNotNull { it.toIntOrNull() }
            val choice = ResolutionSelector.Builder().setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
            if (size.size == 2) {
                choice.setResolutionStrategy(ResolutionStrategy(Size(size[0], size[1]), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
                if (size[0] * size[1] > 13_500_000) choice.setAllowedResolutionMode(ResolutionSelector.PREFER_HIGHER_RESOLUTION_OVER_CAPTURE_RATE)
            }
            ImageCapture.Builder().setTargetRotation(turn).setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY).setJpegQuality(96)
                .setResolutionSelector(choice.build()).build().also { imageCapture = it }
        }
        val analysis = ImageAnalysis.Builder().setTargetRotation(turn)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setResolutionSelector(shape(if (w.video) AspectRatio.RATIO_16_9 else AspectRatio.RATIO_4_3)).build()
            .also { it.setAnalyzer(looking, vision) }

        fun group(look: Boolean, sky: Boolean) = UseCaseGroup.Builder().addUseCase(previewUse).addUseCase(shot).apply {
            setViewPort(ViewPort.Builder(Rational(w.ratioW, w.ratioH), turn).build())
            if (look) addUseCase(analysis)
            if (sky) addEffect(skyEffect(w.sky).also { overlay = it })
        }.build()

        val sky = w.video && w.sky != "Off"
        p.unbindAll()
        // Older phones cannot run everything at once, so let go of extras before giving up.
        val made = listOf(true to sky, false to sky, false to false).distinct().firstNotNullOfOrNull { (look, useSky) ->
            runCatching { p.bindToLifecycle(activity, selector, group(look, useSky)) }
                .onFailure { Log.w("FRAME", "Setup refused", it); p.unbindAll() }.getOrNull()
        }
        camera = made
        if (made == null) { bound = null; tell("message", "This setting does not work on this phone. Try a smaller size."); return }
        bound = w.setup(turn)
        metered = null
        describe(made, selector == CameraSelector.DEFAULT_FRONT_CAMERA)
        light(null)
    }

    private fun shape(ratio: Int) = ResolutionSelector.Builder()
        .setAspectRatioStrategy(AspectRatioStrategy(ratio, AspectRatioStrategy.FALLBACK_RULE_AUTO)).build()

    private val qualities = listOf("4K" to Quality.UHD, "1080p" to Quality.FHD, "720p" to Quality.HD, "480p" to Quality.SD)

    private fun <T> read(key: C.Key<T>): T? = camera?.let { Camera2CameraInfo.from(it.cameraInfo).getCameraCharacteristic(key) }

    private fun canSetExposure() = read(C.REQUEST_AVAILABLE_CAPABILITIES)
        ?.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR) == true

    private fun canMono() = read(C.CONTROL_AVAILABLE_EFFECTS)?.contains(CameraMetadata.CONTROL_EFFECT_MODE_MONO) == true

    /** Tells the screen what this camera can do, so it only offers what works. */
    private fun describe(cam: Camera, front: Boolean) {
        val info = cam.cameraInfo
        val map = read(C.SCALER_STREAM_CONFIGURATION_MAP)
        val all = (map?.getOutputSizes(ImageFormat.JPEG).orEmpty().toList() + map?.getHighResolutionOutputSizes(ImageFormat.JPEG).orEmpty())
        val sizes = all.filter { it.width * 3 == it.height * 4 && it.width >= 1600 }.ifEmpty { all }
            .distinctBy { (it.width * it.height / 1e6).roundToInt() }.sortedBy { it.width * it.height }
        val video = Recorder.getVideoCapabilities(info).getSupportedQualities(DynamicRange.SDR)
        val rates = listOf(24, 25, 30, 60).filter { Range(it, it) in info.supportedFrameRateRanges }.ifEmpty { listOf(30) }
        val ev = info.exposureState
        val zoom = info.zoomState.value
        tell("caps", JSONObject().apply {
            put("front", front)
            put("sizes", JSONArray(sizes.takeLast(4).map { "${it.width}x${it.height}" }))
            put("qualities", JSONArray(qualities.filter { it.second in video }.map { it.first }))
            put("rates", JSONArray(rates))
            put("flash", info.hasFlashUnit())
            put("manual", canSetExposure())
            put("mono", canMono())
            put("steady", Recorder.getVideoCapabilities(info).isStabilizationSupported)
            put("darkest", if (ev.isExposureCompensationSupported) -ev.exposureCompensationRange.lower * ev.exposureCompensationStep.toDouble() else 0.0)
            put("minZoom", (zoom?.minZoomRatio ?: 1f).toDouble())
            put("maxZoom", (zoom?.maxZoomRatio ?: 1f).toDouble())
            read(C.SENSOR_INFO_SENSITIVITY_RANGE)?.let { put("isoLo", it.lower); put("isoHi", it.upper) }
            read(C.SENSOR_INFO_EXPOSURE_TIME_RANGE)?.let { put("shMin", it.lower / 1e9); put("shMax", it.upper / 1e9) }
        })
    }

    // ---------- Light

    private val readout = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(s: CameraCaptureSession, r: CaptureRequest, result: TotalCaptureResult) {
            liveShutter = (result.get(CaptureResult.SENSOR_EXPOSURE_TIME) ?: return) / 1e9
            liveIso = (result.get(CaptureResult.SENSOR_SENSITIVITY) ?: return).toDouble()
            val now = System.currentTimeMillis()
            if (now - stampedReadout < 300) return
            stampedReadout = now
            val o = JSONObject().put("shutter", liveShutter).put("iso", liveIso)
            main.execute { tell("read", o) }
        }
    }

    private fun light(before: Wanted?) {
        val cam = camera ?: return
        val w = wanted ?: return
        imageCapture?.flashMode = if (w.exposure != "auto") ImageCapture.FLASH_MODE_OFF else when (w.flash) {
            1 -> ImageCapture.FLASH_MODE_AUTO
            2 -> ImageCapture.FLASH_MODE_ON
            else -> ImageCapture.FLASH_MODE_OFF
        }
        val control = Camera2CameraControl.from(cam.cameraControl)
        val options = CaptureRequestOptions.Builder()
        if (w.mono && canMono()) options.setCaptureRequestOption(CaptureRequest.CONTROL_EFFECT_MODE, CameraMetadata.CONTROL_EFFECT_MODE_MONO)

        if (w.exposure == "auto" || !canSetExposure()) {
            metered = null
            control.setCaptureRequestOptions(options.build())
            val e = cam.cameraInfo.exposureState
            if (e.isExposureCompensationSupported) {
                val steps = (-w.nd / e.exposureCompensationStep.toDouble()).roundToInt()
                cam.cameraControl.setExposureCompensationIndex(e.exposureCompensationRange.clamp(steps))
            }
            return
        }
        if (metered == null) metered = liveShutter * liveIso * 2.0.pow(if (before?.exposure == "auto") before.nd else 0.0)
        val isoRange = read(C.SENSOR_INFO_SENSITIVITY_RANGE) ?: return
        val timeRange = read(C.SENSOR_INFO_EXPOSURE_TIME_RANGE) ?: return
        val hand = w.exposure == "manual"
        val start = if (hand) w.shutter else 1.0 / (2 * w.fps)
        val target = (if (hand) w.shutter * w.iso else metered!!) / 2.0.pow(w.nd)
        val slowest = minOf(timeRange.upper / 1e9, if (w.video) 1.0 / w.fps else 0.25)
        val iso = (target / start).coerceIn(isoRange.lower.toDouble(), isoRange.upper.toDouble())
        val shutter = (target / iso).coerceIn(timeRange.lower / 1e9, slowest)
        options.setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
        options.setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, iso.roundToInt())
        options.setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, (shutter * 1e9).toLong())
        options.setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, (maxOf(shutter, if (w.video) 1.0 / w.fps else 1.0 / 30) * 1e9).toLong())
        control.setCaptureRequestOptions(options.build())
        tell("missing", log2(shutter * iso / target))
    }

    /** Film mode holds one brightness. This reads the scene afresh. */
    fun meterAgain() {
        val w = wanted ?: return
        wanted = w.copy(exposure = "auto", nd = 0.0)
        light(null)
        view.postDelayed({
            metered = liveShutter * liveIso
            // Keep any choice made while waiting.
            if (wanted?.exposure == "auto") wanted = w
            light(null)
        }, 900)
    }

    fun focus(x: Float, y: Float) {
        val cam = camera ?: return
        val point = view.meteringPointFactory.createPoint(x * view.width, y * view.height)
        cam.cameraControl.startFocusAndMetering(FocusMeteringAction.Builder(point).build())
    }

    fun zoom(ratio: Float) {
        val z = camera?.cameraInfo?.zoomState?.value ?: return
        camera?.cameraControl?.setZoomRatio(ratio.coerceIn(z.minZoomRatio, z.maxZoomRatio))
    }

    // ---------- Photos

    private fun name() = "FRAME_" + SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())

    fun takePhoto() {
        val capture = imageCapture ?: return tell("photo", "The camera is not ready yet.")
        val w = wanted ?: return
        val mono = w.mono && !canMono()
        val file = File(activity.cacheDir, name() + ".jpg")
        val options = ImageCapture.OutputFileOptions.Builder(file)
            .setMetadata(ImageCapture.Metadata().apply { isReversedHorizontal = w.front }).build()
        capture.takePicture(options, work, object : ImageCapture.OnImageSavedCallback {
            override fun onCaptureStarted() { main.execute { tell("shutter", "") } }

            override fun onImageSaved(output: ImageCapture.OutputFileResults) {
                val problem = runCatching {
                    if (w.sky != "Off" || mono) finish(file, w.sky, mono)
                    val row = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                        put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg")
                        put(MediaStore.MediaColumns.RELATIVE_PATH, "Pictures/FRAME")
                    }
                    val store = activity.contentResolver
                    val uri = checkNotNull(store.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, row))
                    try {
                        checkNotNull(store.openOutputStream(uri)).use { out -> file.inputStream().use { it.copyTo(out) } }
                    } catch (e: Exception) {
                        store.delete(uri, null, null)
                        throw e
                    }
                }.exceptionOrNull()
                file.delete()
                if (problem != null) Log.e("FRAME", "Photo not saved", problem)
                main.execute { tell("photo", if (problem == null) "" else "The photo could not be saved. Check free storage.") }
            }

            override fun onError(e: ImageCaptureException) {
                Log.e("FRAME", "Photo failed", e)
                file.delete()
                main.execute { tell("photo", "The photo could not be taken. Try again.") }
            }
        })
    }

    /** Darkens the sky, or removes colour on phones whose camera cannot. */
    private fun finish(file: File, sky: String, mono: Boolean) {
        val exif = ExifInterface(file)
        val source = checkNotNull(BitmapFactory.decodeFile(file.path))
        val turned = Matrix().apply { if (exif.isFlipped) postScale(-1f, 1f); postRotate(exif.rotationDegrees.toFloat()) }
        val up = if (turned.isIdentity) source else Bitmap.createBitmap(source, 0, 0, source.width, source.height, turned, true)
        val made = if (up.isMutable && up !== source) up else up.copy(Bitmap.Config.ARGB_8888, true)
        val canvas = Canvas(made)
        if (mono) {
            val grey = Paint().apply { colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0f) }) }
            canvas.drawBitmap(up.copy(Bitmap.Config.ARGB_8888, false), 0f, 0f, grey)
        }
        if (sky != "Off") darken(canvas, RectF(0f, 0f, made.width.toFloat(), made.height.toFloat()), 0, sky)
        val keep = KEEP.associateWith { exif.getAttribute(it) }
        file.outputStream().use { made.compress(Bitmap.CompressFormat.JPEG, 96, it) }
        ExifInterface(file).apply {
            keep.forEach { (tag, value) -> if (value != null) setAttribute(tag, value) }
            saveAttributes()
        }
    }

    // ---------- Sky filter

    /** Three stops darker at the top. `turn` is how far the picture still has to be turned to stand upright. */
    private fun darken(canvas: Canvas, r: RectF, turn: Int, sky: String) {
        val (from, to) = if (sky == "Soft") 0.05f to 0.65f else 0.34f to 0.44f
        val dark = Color.argb(156, 0, 0, 0)
        fun line(x0: Float, y0: Float, x1: Float, y1: Float): Shader {
            fun mix(a: Float, b: Float, k: Float) = a + (b - a) * k
            return LinearGradient(mix(x0, x1, from), mix(y0, y1, from), mix(x0, x1, to), mix(y0, y1, to), dark, Color.TRANSPARENT, Shader.TileMode.CLAMP)
        }
        val paint = Paint(Paint.DITHER_FLAG)
        paint.shader = when (turn) {
            90 -> line(r.left, 0f, r.right, 0f)
            180 -> line(0f, r.bottom, 0f, r.top)
            270 -> line(r.right, 0f, r.left, 0f)
            else -> line(0f, r.top, 0f, r.bottom)
        }
        canvas.drawRect(r, paint)
    }

    private fun skyEffect(sky: String) = OverlayEffect(CameraEffect.VIDEO_CAPTURE, 0, effects) { Log.e("FRAME", "Sky filter", it) }.apply {
        setOnDrawListener { frame ->
            frame.overlayCanvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
            darken(frame.overlayCanvas, RectF(frame.cropRect), frame.rotationDegrees, sky)
            true
        }
    }

    // ---------- Video

    @SuppressLint("MissingPermission")
    fun startVideo(sound: Boolean) {
        val capture = videoCapture ?: return tell("video", "The camera is not ready yet.")
        if (recording != null) return
        val row = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name() + ".mp4")
            put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "Movies/FRAME")
        }
        val out = MediaStoreOutputOptions.Builder(activity.contentResolver, MediaStore.Video.Media.EXTERNAL_CONTENT_URI).setContentValues(row).build()
        val pending = capture.output.prepareRecording(activity, out)
        if (sound) pending.withAudioEnabled()
        recording = pending.start(main) { event ->
            if (event is VideoRecordEvent.Finalize) {
                recording = null
                // Stopping by leaving the app still gives a good file.
                val good = !event.hasError() || event.error == VideoRecordEvent.Finalize.ERROR_SOURCE_INACTIVE
                if (!good) Log.e("FRAME", "Video failed ${event.error}", event.cause)
                tell("video", if (good) "" else "The video could not be saved. Check free storage.")
            }
        }
    }

    fun stopVideo() { recording?.stop() }

    private companion object {
        val KEEP = listOf(ExifInterface.TAG_DATETIME, ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_MAKE, ExifInterface.TAG_MODEL,
            ExifInterface.TAG_EXPOSURE_TIME, ExifInterface.TAG_F_NUMBER, ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY, ExifInterface.TAG_FOCAL_LENGTH)
    }
}
