package com.muse.asmrtracker

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var pendingExport: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "asmr/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "openTrial" -> {
                        val url = call.argument<String>("url") ?: "https://asmr-300.com/works"
                        try {
                            startActivity(Intent(this@MainActivity, TrialActivity::class.java)
                                .putExtra("url", url))
                            result.success(true)
                        } catch (e: Exception) { result.success(false) }
                    }
                    "docsDir" -> result.success(filesDir.absolutePath)
                    "exportFile" -> {
                        pending = result
                        pendingExport = call.argument<String>("content") ?: ""
                        val name = call.argument<String>("name") ?: "gallog-export.json"
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/json"
                            putExtra(Intent.EXTRA_TITLE, name)
                        }
                        try { startActivityForResult(i, 4101) }
                        catch (e: Exception) { pending = null; result.success(false) }
                    }
                    "importFile" -> {
                        pending = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        try { startActivityForResult(i, 4102) }
                        catch (e: Exception) { pending = null; result.success(null) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val res = pending ?: return
        pending = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            res.success(if (requestCode == 4101) false else null)
            return
        }
        try {
            if (requestCode == 4101) {
                contentResolver.openOutputStream(data.data!!)?.use {
                    it.write((pendingExport ?: "").toByteArray(Charsets.UTF_8))
                }
                res.success(true)
            } else {
                val text = contentResolver.openInputStream(data.data!!)
                    ?.bufferedReader(Charsets.UTF_8)?.readText()
                res.success(text)
            }
        } catch (e: Exception) {
            res.success(if (requestCode == 4101) false else null)
        }
        pendingExport = null
    }
}
