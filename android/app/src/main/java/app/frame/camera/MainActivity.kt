package app.frame.camera

import android.Manifest.permission.CAMERA
import android.Manifest.permission.RECORD_AUDIO
import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.graphics.Color
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.view.PreviewView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.webkit.WebViewAssetLoader
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.roundToInt

/** The camera picture at the back, with the FRAME screens drawn over it. */
class MainActivity : ComponentActivity(), SensorEventListener {
    private lateinit var web: WebView
    private lateinit var preview: PreviewView
    private lateinit var camera: FrameCamera
    private var ready = false
    private var insets = JSONObject()
    private var toldLean = 0L

    private val ask = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { tellAccess(true) }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        preview = PreviewView(this).apply {
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
            scaleType = PreviewView.ScaleType.FILL_CENTER
        }
        camera = FrameCamera(this, preview, ::tell)
        val assets = WebViewAssetLoader.Builder().addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this)).build()
        web = WebView(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            isVerticalScrollBarEnabled = false
            overScrollMode = WebView.OVER_SCROLL_NEVER
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.textZoom = 100
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(v: WebView, r: WebResourceRequest) = assets.shouldInterceptRequest(r.url)
                override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest) = true
            }
            addJavascriptInterface(Bridge(), "Phone")
        }
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(preview, FrameLayout.LayoutParams(1, 1))
            addView(web, FrameLayout.LayoutParams(-1, -1))
        }
        setContentView(root)
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, i ->
            val s = i.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val d = resources.displayMetrics.density
            insets = JSONObject().put("t", s.top / d).put("b", s.bottom / d).put("l", s.left / d).put("r", s.right / d)
            tell("insets", insets)
            WindowInsetsCompat.CONSUMED
        }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                web.evaluateJavascript("window.goBack?.()") { if (it != "true") moveTaskToBack(true) }
            }
        })
        web.loadUrl("https://appassets.androidplatform.net/assets/index.html")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        tellMode()
    }

    override fun onResume() {
        super.onResume()
        val sensors = getSystemService(SensorManager::class.java)
        sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)?.let { sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
        if (ready) tellAccess(false)
    }

    override fun onPause() {
        super.onPause()
        getSystemService(SensorManager::class.java).unregisterListener(this)
        camera.stopVideo()
        tell("paused", "")
    }

    // ---------- To the screen

    private fun tell(name: String, value: Any) {
        if (!ready) return
        val text = if (value is String) JSONObject.quote(value) else value.toString()
        web.evaluateJavascript("window.on_$name?.($text)", null)
    }

    private fun has(p: String) = checkSelfPermission(p) == PERMISSION_GRANTED

    private fun tellAccess(asked: Boolean) =
        tell("access", JSONObject().put("camera", has(CAMERA)).put("sound", has(RECORD_AUDIO)).put("asked", asked))

    private fun tellMode() {
        when (intent?.action) {
            "app.frame.camera.VIDEO" -> tell("mode", "video")
            "app.frame.camera.PHOTO" -> tell("mode", "photo")
        }
    }

    // ---------- From the screen

    private inner class Bridge {
        private fun run(work: () -> Unit) = runOnUiThread { if (!isDestroyed) work() }

        @JavascriptInterface fun ready() = run { ready = true; tell("insets", insets); tellAccess(false); tellMode() }
        @JavascriptInterface fun allow() = run { ask.launch(arrayOf(CAMERA, RECORD_AUDIO)) }
        @JavascriptInterface fun settings() = run {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
        }

        /** Where the picture sits, in screen units, with everything the camera needs to know. */
        @JavascriptInterface fun apply(text: String) = run {
            if (!has(CAMERA)) return@run
            val j = JSONObject(text)
            val d = resources.displayMetrics.density
            val spot = FrameLayout.LayoutParams((j.getDouble("w") * d).roundToInt(), (j.getDouble("h") * d).roundToInt())
            spot.leftMargin = (j.getDouble("x") * d).roundToInt()
            spot.topMargin = (j.getDouble("y") * d).roundToInt()
            val old = preview.layoutParams as FrameLayout.LayoutParams
            if (old.width != spot.width || old.height != spot.height || old.leftMargin != spot.leftMargin || old.topMargin != spot.topMargin) {
                preview.layoutParams = spot
            }
            val w = Wanted(j)
            preview.post { camera.apply(w) }
        }

        @JavascriptInterface fun photo() = run { camera.takePhoto() }
        @JavascriptInterface fun record(on: Boolean, sound: Boolean) = run {
            // Hold the orientation, so the movie and the screen agree.
            requestedOrientation = if (on) ActivityInfo.SCREEN_ORIENTATION_LOCKED else ActivityInfo.SCREEN_ORIENTATION_USER
            if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            if (on) camera.startVideo(sound && has(RECORD_AUDIO)) else camera.stopVideo()
        }
        @JavascriptInterface fun focus(x: Float, y: Float) = run { camera.focus(x, y) }
        @JavascriptInterface fun zoom(z: Float) = run { camera.zoom(z) }
        @JavascriptInterface fun meter() = run { camera.meterAgain() }
        @JavascriptInterface fun tick() = run { web.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) }
    }

    /** The volume keys work as a shutter button. */
    override fun onKeyDown(code: Int, event: KeyEvent): Boolean {
        if (code != KeyEvent.KEYCODE_VOLUME_DOWN && code != KeyEvent.KEYCODE_VOLUME_UP) return super.onKeyDown(code, event)
        if (event.repeatCount == 0) tell("key", "")
        return true
    }

    // ---------- Level line

    override fun onSensorChanged(e: SensorEvent) {
        val now = System.currentTimeMillis()
        if (now - toldLean < 100) return
        toldLean = now
        val (x, y, z) = e.values
        if (hypot(x, y) < 4 || abs(z) > 8.5) { tell("lean", 99); return }
        val angle = Math.toDegrees(atan2(x.toDouble(), y.toDouble()))
        tell("lean", angle - (angle / 90).roundToInt() * 90)
    }

    override fun onAccuracyChanged(s: Sensor?, a: Int) = Unit
}
