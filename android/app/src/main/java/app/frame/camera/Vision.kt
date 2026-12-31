package app.frame.camera

import android.graphics.Rect
import androidx.annotation.OptIn
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import com.google.mlkit.vision.objects.ObjectDetection
import com.google.mlkit.vision.objects.defaults.ObjectDetectorOptions
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.max

/** Looks at the picture about once a second, entirely on the phone. */
class Vision(private val isFront: () -> Boolean, private val onResult: (JSONObject) -> Unit) : ImageAnalysis.Analyzer {
    private val labels = ImageLabeling.getClient(ImageLabelerOptions.Builder().setConfidenceThreshold(0.5f).build())
    private val faces = FaceDetection.getClient()
    private val objects = ObjectDetection.getClient(
        ObjectDetectorOptions.Builder().setDetectorMode(ObjectDetectorOptions.SINGLE_IMAGE_MODE).build())
    private var last = 0L

    /** Runs on a background thread, so waiting for each detector is fine. */
    @OptIn(ExperimentalGetImage::class)
    override fun analyze(proxy: ImageProxy) {
        proxy.use {
            val now = System.currentTimeMillis()
            val media = it.image
            if (now - last < 700 || media == null) return
            last = now
            val turn = it.imageInfo.rotationDegrees
            val image = InputImage.fromMediaImage(media, turn)
            val crop = upright(it.cropRect, it.width, it.height, turn)
            val out = JSONObject()
            val names = JSONObject()
            runCatching { Tasks.await(labels.process(image)).forEach { l -> names.put(l.text, l.confidence.toDouble()) } }
            out.put("labels", names)
            out.put("faces", boxes(crop) { Tasks.await(faces.process(image)).map { f -> f.boundingBox } })
            out.put("objects", boxes(crop) { Tasks.await(objects.process(image)).map { o -> o.boundingBox } })
            stats(it, out)
            onResult(out)
        }
    }

    private fun boxes(crop: Rect, find: () -> List<Rect>): JSONArray {
        val out = JSONArray()
        runCatching(find).getOrDefault(emptyList()).forEach { r ->
            val w = r.width().toDouble() / crop.width()
            val left = (r.left - crop.left).toDouble() / crop.width()
            out.put(JSONArray(listOf(if (isFront()) 1 - left - w else left,
                (r.top - crop.top).toDouble() / crop.height(), w, r.height().toDouble() / crop.height())))
        }
        return out
    }

    /** The visible part of the sensor picture, after turning it the right way up. */
    private fun upright(r: Rect, w: Int, h: Int, turn: Int) = when (turn) {
        90 -> Rect(h - r.bottom, r.left, h - r.top, r.right)
        180 -> Rect(w - r.right, h - r.bottom, w - r.left, h - r.top)
        270 -> Rect(r.top, w - r.right, r.bottom, w - r.left)
        else -> r
    }

    /** Brightness, left-right symmetry and slanted lines, from a 64 by 64 grey copy. */
    private fun stats(p: ImageProxy, out: JSONObject) {
        val n = 64
        val plane = p.planes[0]
        val c = p.cropRect
        val g = Array(n) { DoubleArray(n) }
        for (y in 0 until n) for (x in 0 until n) {
            // Sample so that x and y are already upright.
            val (u, v) = when (p.imageInfo.rotationDegrees) {
                90 -> y to n - 1 - x
                180 -> n - 1 - x to n - 1 - y
                270 -> n - 1 - y to x
                else -> x to y
            }
            val px = c.left + (u * 2 + 1) * c.width() / (2 * n)
            val py = c.top + (v * 2 + 1) * c.height() / (2 * n)
            g[y][x] = (plane.buffer.get(py * plane.rowStride + px * plane.pixelStride).toInt() and 255).toDouble()
        }
        val mean = g.sumOf { it.sum() } / (n * n)
        var mirror = 0.0; var spread = 0.0; var slant = 0.0; var energy = 0.0
        for (y in 0 until n) for (x in 0 until n) {
            val a = g[y][x] - mean
            mirror += a * (g[y][n - 1 - x] - mean)
            spread += a * a
            if (x == 0 || y == 0 || x == n - 1 || y == n - 1) continue
            val gx = g[y][x + 1] - g[y][x - 1]
            val gy = g[y + 1][x] - g[y - 1][x]
            val e = gx * gx + gy * gy
            if (e > 400) { energy += e; slant += abs(2 * gx * gy) }
        }
        out.put("bright", mean / 255)
        out.put("sym", if (spread / (n * n) > 150) max(0.0, mirror / spread) else 0.0)
        out.put("diag", if (energy > 0) slant / energy else 0.0)
    }
}
