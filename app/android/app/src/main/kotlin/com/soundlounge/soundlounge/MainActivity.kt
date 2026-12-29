package com.soundlounge.soundlounge

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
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
