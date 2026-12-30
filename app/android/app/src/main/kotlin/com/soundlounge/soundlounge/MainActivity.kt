package com.soundlounge.soundlounge

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.SoundPool
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    companion object {
        /** Never on the thread that draws. Two, so that a long download does not hold up the song that is to play. */
        private val worker = Executors.newFixedThreadPool(2)

        /** Stopped, perhaps before their turn came. */
        private val stopped = ConcurrentHashMap.newKeySet<Int>()
        private const val RENEW_AFTER = 14L * 24 * 60 * 60 * 1000
    }

    /** Unpacks yt-dlp the first time. The one that came with the app is old by then, so the newest is fetched as well. */
    private fun prepareYtDlp(newer: Boolean): Boolean = synchronized(worker) { prepareAlone(newer) }

    private fun prepareAlone(newer: Boolean): Boolean {
        val tool = YoutubeDL.getInstance()
        tool.init(applicationContext)
        val notes = getSharedPreferences("ytdlp", MODE_PRIVATE)
        val age = System.currentTimeMillis() - notes.getLong("looked", 0)
        if (!newer && age in 0 until RENEW_AFTER) return false
        return try {
            val status = tool.updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.STABLE)
            notes.edit().putLong("looked", System.currentTimeMillis()).apply()
            status == YoutubeDL.UpdateStatus.DONE
        } catch (e: Throwable) {
            false // the one that is here may well still do
        }
    }

    private fun listenForDownloads(channel: MethodChannel) = channel.setMethodCallHandler { call, result ->
        when (call.method) {
            "prepare" -> worker.execute {
                try {
                    val other = prepareYtDlp(call.arguments as Boolean)
                    runOnUiThread { result.success(other) }
                } catch (e: Throwable) {
                    runOnUiThread { result.error("start", e.message, null) }
                }
            }
            "run" -> {
                val run = call.argument<Int>("run")!!
                val args = call.argument<List<String>>("args")!!
                worker.execute {
                    try {
                        if (run in stopped) throw InterruptedException("stopped")
                        val request = YoutubeDLRequest(args.last()).addCommands(args.dropLast(1))
                        YoutubeDL.getInstance().execute(request, "$run") { _, _, line ->
                            runOnUiThread { channel.invokeMethod("line", mapOf("run" to run, "line" to line)) }
                        }
                        runOnUiThread { result.success(null) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("run", e.message ?: e.javaClass.simpleName, null) }
                    }
                }
            }
            "stop" -> {
                stopped.add(call.arguments as Int)
                YoutubeDL.getInstance().destroyProcessById("${call.arguments}")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** What the wheel and the buttons feel like, and the sound of the wheel. */
    private val vibrator by lazy { getSystemService(Context.VIBRATOR_SERVICE) as Vibrator }
    private var pool: SoundPool? = null
    private var ticks = listOf<Int>()

    /** A click of the phone's own can be made weaker. Where there is none a plain buzz is, or else a shorter one. */
    private fun buzz(press: Boolean, strength: Float) {
        if (!vibrator.hasVibrator() || strength <= 0) return
        val click = VibrationEffect.Composition.PRIMITIVE_CLICK
        val full = if (press) 30 else 20
        val shorter = (8 + (full - 8) * strength).toLong()
        val effect = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && vibrator.areAllPrimitivesSupported(click) ->
                VibrationEffect.startComposition().addPrimitive(click, strength).compose()
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && vibrator.hasAmplitudeControl() ->
                // The weakest of these cannot be felt at all, so it starts a little higher.
                VibrationEffect.createOneShot(full.toLong(), (25 + 230 * strength).toInt().coerceIn(1, 255))
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                VibrationEffect.createOneShot(shorter, VibrationEffect.DEFAULT_AMPLITUDE)
            else -> null
        }
        // Not as a touch: many phones have the vibration for touches off, and this one has a setting of its own.
        when {
            effect == null -> @Suppress("DEPRECATION") vibrator.vibrate(shorter)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_MEDIA))
            else -> @Suppress("DEPRECATION") vibrator.vibrate(
                effect, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build()
            )
        }
    }

    /** The first tick only fetches the sounds. */
    private fun tick(take: Int, volume: Float) {
        val pool = this.pool ?: SoundPool.Builder()
            .setMaxStreams(4)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .build().also { made ->
                this.pool = made
                val loader = FlutterInjector.instance().flutterLoader()
                ticks = (1..3).map { n ->
                    assets.openFd(loader.getLookupKeyForAsset("assets/wheel_phone_$n.wav")).use { made.load(it, 1) }
                }
            }
        if (ticks.isNotEmpty()) pool.play(ticks[take % ticks.size], volume, volume, 1, 0, 1f)
    }

    private fun listenForFeel(channel: MethodChannel) = channel.setMethodCallHandler { call, result ->
        try {
            when (call.method) {
                "buzz" -> buzz(call.argument<String>("what") == "press", call.argument<Double>("strength")!!.toFloat())
                "wheel" -> tick(call.argument<Int>("take")!!, call.argument<Double>("volume")!!.toFloat())
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("feel", e.message, null)
        }
    }

    override fun onDestroy() {
        pool?.release()
        pool = null
        super.onDestroy()
    }

    /**
     * A web page stops its sound once its window is out of sight. This view lies in the same window, hears of that too,
     * and tells the web views that they are still seen, so that a song YouTube's player plays goes on.
     */
    private inner class StillSeen : View(this@MainActivity) {
        override fun onWindowVisibilityChanged(visibility: Int) {
            super.onWindowVisibilityChanged(visibility)
            if (visibility != VISIBLE) handler?.post { if (!isDestroyed) wake(window.decorView) }
        }

        private fun wake(view: View) {
            if (view is WebView) view.dispatchWindowVisibilityChanged(VISIBLE)
            else if (view is ViewGroup) for (i in 0 until view.childCount) wake(view.getChildAt(i))
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        addContentView(StillSeen(), ViewGroup.LayoutParams(0, 0))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        listenForFeel(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "phonl/feel"))
        listenForDownloads(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "phonl/ytdlp"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "phonl/remove").setMethodCallHandler { call, result ->
            if (call.method != "remove") return@setMethodCallHandler result.notImplemented()
            try {
                startActivity(Intent(Intent.ACTION_DELETE, Uri.fromParts("package", packageName, null)))
                result.success(null)
            } catch (e: ActivityNotFoundException) {
                result.error("none", "nothing removes apps here", null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "phonl/update").setMethodCallHandler { call, result ->
            if (call.method != "install") return@setMethodCallHandler result.notImplemented()
            try {
                // The provider hands out nothing but the folder of the update, see res/xml/update_paths.xml.
                val file = FileProvider.getUriForFile(this, "$packageName.update", File(call.arguments as String))
                startActivity(
                    Intent(Intent.ACTION_VIEW)
                        .setDataAndType(file, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                )
                result.success(null)
            } catch (e: ActivityNotFoundException) {
                result.error("none", "nothing installs apps here", null)
            } catch (e: IllegalArgumentException) {
                result.error("place", "not the folder of the update", null)
            }
        }
    }
}
