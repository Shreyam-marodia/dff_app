package com.example.ddf_app

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val navigationChannel = "wastekmc/navigation"
    private val navigationRequestCode = 721
    private var navigationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, navigationChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "startTurnByTurnNavigation") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (navigationResult != null) {
                    result.error("ALREADY_RUNNING", "Turn-by-turn navigation is already open", null)
                    return@setMethodCallHandler
                }
                val args = call.arguments as? Map<*, *>
                val intent = Intent(this, TurnByTurnNavigationActivity::class.java).apply {
                    putExtra(TurnByTurnNavigationActivity.EXTRA_STOP_ID, args?.get("stopId") as? String)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ORIGIN_LAT, (args?.get("originLat") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ORIGIN_LON, (args?.get("originLon") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_DEST_LAT, (args?.get("destLat") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_DEST_LON, (args?.get("destLon") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_STYLE_URL, args?.get("styleUrl") as? String)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ROUTING_BASE_URL, args?.get("routingBaseUrl") as? String)
                }
                navigationResult = result
                try {
                    startActivityForResult(intent, navigationRequestCode)
                } catch (error: Exception) {
                    navigationResult = null
                    result.error("ERROR", error.message ?: "Unable to open navigation", null)
                }
            }
    }

    @Deprecated("Use Activity Result APIs in new code")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != navigationRequestCode) return
        val pending = navigationResult ?: return
        navigationResult = null
        val result = data?.getSerializableExtra(TurnByTurnNavigationActivity.EXTRA_RESULT)
            as? HashMap<*, *>
        if (result == null) {
            pending.success(hashMapOf("status" to "cancelled", "code" to "CANCELLED"))
        } else {
            pending.success(result)
        }
    }
}
