package com.example.ddf_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.util.Log
import android.os.Handler
import android.os.Looper
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.offline.OfflineManager
import org.maplibre.android.offline.OfflineRegion
import org.maplibre.android.offline.OfflineRegionStatus
import org.maplibre.android.offline.OfflineTilePyramidRegionDefinition
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val navigationChannel = "wastekmc/navigation"
    private val navigationRequestCode = 721
    private var navigationResult: MethodChannel.Result? = null
    private var offlineRegion: OfflineRegion? = null
    private var offlineRegionKey: String? = null
    private var offlinePendingKey: String? = null
    private val offlineHandler = Handler(Looper.getMainLooper())
    private var offlineLastProgressAt = 0L
    private var offlineLastLoggedAt = 0L
    private var offlineLastCompletedResources = -1L
    private var offlineStallRetries = 0
    private var offlineStallCheck: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, navigationChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "clearOfflineRoute") {
                    val reason = (call.arguments as? Map<*, *>)?.get("reason") as? String
                        ?: "unspecified"
                    offlineRegion?.delete(object : OfflineRegion.OfflineRegionDeleteCallback {
                        override fun onDelete() {
                            Log.d("WKMC_NAV", "offline region deleted: reason=$reason")
                            offlineRegion = null
                            offlineRegionKey = null
                            offlinePendingKey = null
                            result.success(null)
                        }

                        override fun onError(error: String) {
                            Log.e("WKMC_NAV", "offline region delete failed: reason=$reason error=$error")
                            offlineRegion = null
                            offlineRegionKey = null
                            offlinePendingKey = null
                            result.success(null)
                        }
                    }) ?: result.success(null)
                    return@setMethodCallHandler
                }
                if (call.method == "prepareOfflineRoute") {
                    val args = call.arguments as? Map<*, *>
                    val minLat = (args?.get("minLat") as? Number)?.toDouble()
                    val minLon = (args?.get("minLon") as? Number)?.toDouble()
                    val maxLat = (args?.get("maxLat") as? Number)?.toDouble()
                    val maxLon = (args?.get("maxLon") as? Number)?.toDouble()
                    val styleUrl = args?.get("styleUrl") as? String
                    val regionKey = args?.get("regionKey") as? String
                    val stopId = args?.get("stopId") as? String
                    val geometryHash = args?.get("geometryHash") as? String
                    if (listOf(minLat, minLon, maxLat, maxLon).any { it == null } || styleUrl.isNullOrBlank() || regionKey.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENT", "Offline route bounds and style are required", null)
                        return@setMethodCallHandler
                    }
                    val bounds = LatLngBounds.Builder()
                        .include(LatLng(minLat!!, minLon!!))
                        .include(LatLng(maxLat!!, maxLon!!))
                        .build()
                    Log.d("WKMC_NAV", "offline region key: stop_id=$stopId geometry_hash=$geometryHash key=$regionKey zoom=14..18 padding_m=1000")
                    if (offlineRegionKey == regionKey && offlineRegion != null || offlinePendingKey == regionKey) {
                        Log.d("WKMC_NAV", "offline region reused: key=$regionKey")
                        result.success(mapOf("status" to "reused"))
                        return@setMethodCallHandler
                    }
                    if (offlinePendingKey != null) {
                        Log.d("WKMC_NAV", "offline region request deferred: another key is downloading")
                        result.success(mapOf("status" to "pending"))
                        return@setMethodCallHandler
                    }
                    val tileEstimate = estimateTileCount(bounds)
                    Log.d("WKMC_NAV", "offline region requested: bbox=$bounds tiles=$tileEstimate zoom=14..18")
                    if (tileEstimate > 2000) {
                        Log.d("WKMC_NAV", "offline region skipped: estimated tiles $tileEstimate exceeds cap 2000")
                        result.success(mapOf("status" to "skipped", "tiles" to tileEstimate))
                        return@setMethodCallHandler
                    }
                    deleteOfflineRegion(reason = "route changed") {
                        offlineStallRetries = 0
                        offlinePendingKey = regionKey
                        val definition = OfflineTilePyramidRegionDefinition(styleUrl, bounds, 14.0, 18.0, 1f)
                        OfflineManager.getInstance(this).createOfflineRegion(
                            definition,
                            "wastekmc-route".toByteArray(),
                            object : OfflineManager.CreateOfflineRegionCallback {
                                override fun onCreate(region: OfflineRegion) {
                                    offlineRegion = region
                                    offlineRegionKey = regionKey
                                    offlinePendingKey = null
                                    offlineLastProgressAt = System.currentTimeMillis()
                                    offlineLastLoggedAt = 0L
                                    offlineLastCompletedResources = -1L
                                    offlineStallCheck?.let(offlineHandler::removeCallbacks)
                                    val stallCheck = object : Runnable {
                                        override fun run() {
                                            if (offlineRegion !== region) return
                                            val now = System.currentTimeMillis()
                                            if (now - offlineLastProgressAt >= 20_000L) {
                                                if (offlineStallRetries == 0) {
                                                    offlineStallRetries = 1
                                                    Log.e("WKMC_NAV", "offline region stalled")
                                                    offlineLastProgressAt = now
                                                    region.setDownloadState(OfflineRegion.STATE_ACTIVE)
                                                } else {
                                                    Log.e("WKMC_NAV", "offline region failed: stalled after retry")
                                                    return
                                                }
                                            }
                                            offlineHandler.postDelayed(this, 1_000L)
                                        }
                                    }
                                    offlineStallCheck = stallCheck
                                    offlineHandler.postDelayed(stallCheck, 1_000L)
                                    region.setObserver(object : OfflineRegion.OfflineRegionObserver {
                                        override fun onStatusChanged(status: OfflineRegionStatus) {
                                            val now = System.currentTimeMillis()
                                            if (status.completedResourceCount != offlineLastCompletedResources) {
                                                offlineLastCompletedResources = status.completedResourceCount
                                                offlineLastProgressAt = now
                                            }
                                            if (now - offlineLastLoggedAt >= 1_000L || status.isComplete) {
                                                offlineLastLoggedAt = now
                                                Log.d("WKMC_NAV", "offline region progress: ${status.completedResourceCount}/${status.requiredResourceCount}")
                                            }
                                            if (status.isComplete) {
                                                offlineStallCheck?.let(offlineHandler::removeCallbacks)
                                                Log.d("WKMC_NAV", "offline region completed")
                                            }
                                        }

                                        override fun onError(error: org.maplibre.android.offline.OfflineRegionError) {
                                            offlineStallCheck?.let(offlineHandler::removeCallbacks)
                                            Log.e("WKMC_NAV", "offline region failed: ${error.message}")
                                        }

                                        override fun mapboxTileCountLimitExceeded(limit: Long) {
                                            offlineStallCheck?.let(offlineHandler::removeCallbacks)
                                            Log.e("WKMC_NAV", "offline region failed: tile limit $limit")
                                        }
                                    })
                                    region.setDownloadState(OfflineRegion.STATE_ACTIVE)
                                    result.success(mapOf("status" to "requested", "tiles" to tileEstimate))
                                }

                                override fun onError(error: String) {
                                    offlinePendingKey = null
                                    offlineStallCheck?.let(offlineHandler::removeCallbacks)
                                    Log.e("WKMC_NAV", "offline region failed: $error")
                                    result.success(mapOf("status" to "failed", "message" to error))
                                }
                            },
                        )
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "launchGoogleMaps") {
                    val args = call.arguments as? Map<*, *>
                    val lat = (args?.get("lat") as? Number)?.toDouble()
                    val lon = (args?.get("lon") as? Number)?.toDouble()
                    if (lat == null || lon == null) {
                        result.error("INVALID_ARGUMENT", "Latitude and longitude are required", null)
                        return@setMethodCallHandler
                    }
                    Log.d("WKMC_NAV", "google maps launch requested")
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW).apply {
                            data = Uri.parse("google.navigation:q=$lat,$lon&mode=d")
                            setPackage("com.google.android.apps.maps")
                        })
                        Log.d("WKMC_NAV", "google maps app launched")
                        result.success(mapOf("status" to "launched"))
                    } catch (error: ActivityNotFoundException) {
                        Log.d("WKMC_NAV", "google maps app not found, using web fallback")
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(
                            "https://www.google.com/maps/dir/?api=1&destination=$lat,$lon&travelmode=driving",
                        )))
                        result.success(mapOf("status" to "fallback"))
                    } catch (error: Exception) {
                        Log.e("WKMC_NAV", "google maps launch exception: ${error.message}", error)
                        result.error("GOOGLE_MAPS_ERROR", error.message, null)
                    }
                    return@setMethodCallHandler
                }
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
                    putExtra(TurnByTurnNavigationActivity.EXTRA_REGION_KEY, args?.get("regionKey") as? String)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ORIGIN_LAT, (args?.get("originLat") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ORIGIN_LON, (args?.get("originLon") as? Number)?.toDouble() ?: Double.NaN)
                    putExtra(TurnByTurnNavigationActivity.EXTRA_ORIGIN_SPEED_MPS, (args?.get("originSpeedMps") as? Number)?.toDouble() ?: 0.0)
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

    private fun deleteOfflineRegion(reason: String, after: () -> Unit) {
        val current = offlineRegion ?: run {
            after()
            return
        }
        current.delete(object : OfflineRegion.OfflineRegionDeleteCallback {
            override fun onDelete() {
                Log.d("WKMC_NAV", "offline region deleted: reason=$reason")
                offlineRegion = null
                after()
            }

            override fun onError(error: String) {
                Log.e("WKMC_NAV", "offline region delete failed: reason=$reason error=$error")
                offlineRegion = null
                after()
            }
        })
    }

    private fun estimateTileCount(bounds: LatLngBounds): Long {
        fun x(lon: Double, zoom: Int): Double = (lon + 180.0) / 360.0 * (1L shl zoom)
        fun y(lat: Double, zoom: Int): Double {
            val sinLat = kotlin.math.sin(Math.toRadians(lat)).coerceIn(-0.9999, 0.9999)
            return (0.5 - kotlin.math.ln((1 + sinLat) / (1 - sinLat)) / (4 * Math.PI)) * (1L shl zoom)
        }
        var total = 0L
        for (zoom in 14..18) {
            val width = (kotlin.math.floor(x(bounds.longitudeEast, zoom)) - kotlin.math.floor(x(bounds.longitudeWest, zoom)) + 1).toLong()
            val height = (kotlin.math.floor(y(bounds.latitudeSouth, zoom)) - kotlin.math.floor(y(bounds.latitudeNorth, zoom)) + 1).toLong()
            total += width.coerceAtLeast(0) * height.coerceAtLeast(0)
        }
        return total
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
