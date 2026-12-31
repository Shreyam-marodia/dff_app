package com.example.ddf_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.example.ddf_app.navigation.NavigationCameraMath
import com.example.ddf_app.navigation.NavigationCardFormatter
import com.example.ddf_app.navigation.NavigationPhase
import com.example.ddf_app.navigation.NavigationPhaseMachine
import com.example.ddf_app.navigation.NavigationSessionState
import com.example.ddf_app.navigation.ValhallaRouteClient
import com.example.ddf_app.navigation.ValhallaRouteErrorCode
import com.example.ddf_app.navigation.ValhallaRouteException
import com.example.ddf_app.navigation.ValhallaRouteRequest
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.navigation.android.navigation.ui.v5.NavigationView
import org.maplibre.navigation.android.navigation.ui.v5.NavigationViewOptions
import org.maplibre.navigation.android.navigation.ui.v5.OnNavigationReadyCallback
import org.maplibre.navigation.android.navigation.ui.v5.listeners.NavigationListener
import org.maplibre.navigation.android.navigation.ui.v5.voice.SpeechAnnouncement
import org.maplibre.navigation.android.navigation.ui.v5.voice.SpeechPlayer
import org.maplibre.navigation.core.navigation.MapLibreNavigationOptions
import org.maplibre.navigation.core.routeprogress.ProgressChangeListener
import org.maplibre.navigation.location.gms.GoogleLocationEngine
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.Future

class TurnByTurnNavigationActivity : AppCompatActivity(), NavigationListener, OnNavigationReadyCallback {
    companion object {
        const val EXTRA_STOP_ID = "stopId"
        const val EXTRA_ORIGIN_LAT = "originLat"
        const val EXTRA_ORIGIN_LON = "originLon"
        const val EXTRA_ORIGIN_SPEED_MPS = "originSpeedMps"
        const val EXTRA_DEST_LAT = "destLat"
        const val EXTRA_DEST_LON = "destLon"
        const val EXTRA_STYLE_URL = "styleUrl"
        const val EXTRA_ROUTING_BASE_URL = "routingBaseUrl"
        const val EXTRA_REGION_KEY = "regionKey"
        const val EXTRA_RESULT = "navigationResult"
        private const val DEFAULT_STYLE_URL = "https://tiles.openfreemap.org/styles/liberty"
        private const val DEFAULT_ROUTING_BASE_URL = "https://valhalla1.openstreetmap.de"
        private const val TAG = "WKMC_NAV"
        private const val STYLE_TIMEOUT_MS = 10_000L
        private const val STARTUP_TIMEOUT_MS = 20_000L
        private const val STATE_ROUTE_JSON = "wkmc.routeJson"
        private const val STATE_STOP_ID = "wkmc.stopId"
        private const val STATE_ORIGIN_LAT = "wkmc.originLat"
        const val STATE_ORIGIN_LON = "wkmc.originLon"
        private const val STATE_DEST_LAT = "wkmc.destLat"
        private const val STATE_DEST_LON = "wkmc.destLon"
        private const val STATE_STYLE_URL = "wkmc.styleUrl"
        private const val STATE_ROUTING_BASE_URL = "wkmc.routingBaseUrl"
        private const val STATE_ROUTE_KEY = "wkmc.routeKey"
        private const val ROUTE_LAYER_ID = "mapbox-navigation-route-layer"
        private const val ROUTE_SOURCE_ID = "mapbox-navigation-route-source"
        private const val ROUTE_SHIELD_LAYER_ID = "mapbox-navigation-route-shield-layer"
        private const val WAYPOINT_SOURCE_ID = "mapbox-navigation-waypoint-source"
        private const val WAYPOINT_LAYER_ID = "mapbox-navigation-waypoint-layer"
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val routeClient = ValhallaRouteClient()
    private var navigationView: NavigationView? = null
    private var finished = false
    private var navigationViewCreated = false
    private var readinessCallbackReceived = false
    private var startupTimeoutRunnable: Runnable? = null
    private var routeFuture: Future<*>? = null
    private var pendingRoute: org.maplibre.navigation.core.models.DirectionsRoute? = null
    private var styleUrl = DEFAULT_STYLE_URL
    private var routingBaseUrl = DEFAULT_ROUTING_BASE_URL
    private var styleLoaded = false
    private var styleTimeoutRunnable: Runnable? = null
    private var failureCode: ValhallaRouteErrorCode? = null
    private var failureMessage: String? = null
    private var navigationRoot: FrameLayout? = null
    private var attributionView: TextView? = null
    private var statusText: TextView? = null
    private var routeCard: TextView? = null
    private var preparingProgress: ProgressBar? = null
    private var controlPanel: LinearLayout? = null
    private var actionRow: LinearLayout? = null
    private var preparationTitle: TextView? = null
    private var etaValue: TextView? = null
    private var distanceValue: TextView? = null
    private var speedValue: TextView? = null
    private var navShellConfigured = false
    private var stopId = ""
    private var originLat = Double.NaN
    private var originLon = Double.NaN
    private var originSpeedMps = 0.0
    private var destLat = Double.NaN
    private var destLon = Double.NaN
    private var bottomSystemInset = 0
    private var destroyed = false
    private var routeLoading = false
    private var navigationStarted = false
    private var navigationStartRequested = false
    private var previewSessionStarted = false
    private var driverStartedNavigation = false
    private var routeKey = ""
    private var progressListenerAdded = false
    private var progressListenerAddCount = 0
    private var progressListenerRemoveCount = 0
    private var firstLocationDiagnosticLogged = false
    private var sessionLocationUpdateCount = 0
    private var speechPlayer: SpeechPlayer? = null
    private var routeRequestCancelledByUser = false
    private val progressChangeListener = ProgressChangeListener { location, progress ->
        sessionLocationUpdateCount++
        mainHandler.post {
            previewSessionStarted = true
            navigationStartRequested = false
            if (!firstLocationDiagnosticLogged) {
                firstLocationDiagnosticLogged = true
                Log.d(TAG, "route source feature count checkpoint: first location update")
                navigationView?.let { logNavigationLayers(it, "first location update") }
            }
            if (driverStartedNavigation) {
                updateProgressCard(
                    location.speedMetersPerSeconds?.toDouble() ?: Double.NaN,
                    progress.distanceRemaining,
                    progress.durationRemaining,
                )
            } else {
                updateNavigationStatus()
            }
        }
    }

    private class MutableSpeechPlayer(context: android.content.Context) : SpeechPlayer {
        private var muted = true
        private val tts = TextToSpeech(context) { }

        override fun play(announcement: SpeechAnnouncement) {
            if (!muted) {
                tts.speak(announcement.announcement(), TextToSpeech.QUEUE_FLUSH, null, "wkmc-navigation")
            }
        }

        override fun isMuted(): Boolean = muted

        override fun setMuted(muted: Boolean) {
            this.muted = muted
            if (muted) tts.stop()
        }

        override fun onOffRoute() = Unit

        override fun onDestroy() {
            tts.shutdown()
        }
    }

    private fun Int.dp(): Int = (this * resources.displayMetrics.density).toInt()

    private fun isDarkMode(): Boolean =
        (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    private fun formatMetric(value: String, label: String): SpannableString {
        val text = "$value\n$label"
        val muted = if (isDarkMode()) Color.parseColor("#B0BEB6") else Color.parseColor("#54625A")
        return SpannableString(text).apply {
            setSpan(StyleSpan(Typeface.BOLD), 0, value.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(RelativeSizeSpan(1.12f), 0, value.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(RelativeSizeSpan(0.70f), value.length + 1, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(ForegroundColorSpan(muted), value.length + 1, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    private fun roundedBackground(fillColor: Int, radiusDp: Int, strokeColor: Int? = null): GradientDrawable =
        GradientDrawable().apply {
            setColor(fillColor)
            cornerRadius = radiusDp.dp().toFloat()
            if (strokeColor != null) setStroke(1.dp(), strokeColor)
        }

    private fun measureTopBannerBottom(container: View): Int {
        if (container !is ViewGroup || container.height <= 0 || container.width <= 0) return 0
        var maxBottom = 0
        val rootLoc = IntArray(2)
        container.getLocationOnScreen(rootLoc)
        fun walk(v: View) {
            if (v.visibility != View.VISIBLE || v.alpha <= 0.1f || v.height <= 0 || v.width <= 0) return
            if (v !== container && v.width >= container.width * 0.7 && v.height < container.height / 3) {
                val loc = IntArray(2)
                v.getLocationOnScreen(loc)
                val relTop = loc[1] - rootLoc[1]
                val relBottom = relTop + v.height
                if (relTop <= 24.dp() && relBottom > maxBottom) {
                    maxBottom = relBottom
                }
            }
            if (v is ViewGroup) {
                for (i in 0 until v.childCount) walk(v.getChildAt(i))
            }
        }
        walk(container)
        return maxBottom
    }

    private fun measureBottomOverlayHeight(container: View): Int {
        if (container !is ViewGroup || container.height <= 0) return 0
        var maxHeight = 0
        val rootLoc = IntArray(2)
        container.getLocationOnScreen(rootLoc)
        fun walk(v: View) {
            if (v.visibility != View.VISIBLE || v.alpha <= 0.1f || v.height <= 0 || v.width <= 0) return
            val isFullHeightView = v.height >= container.height * 0.6
            if (!isFullHeightView && v.height <= container.height / 2) {
                val loc = IntArray(2)
                v.getLocationOnScreen(loc)
                val relTop = loc[1] - rootLoc[1]
                val relBottom = relTop + v.height
                if (relBottom >= container.height - 24.dp() && relTop > container.height / 2) {
                    val occupied = container.height - relTop
                    if (occupied > maxHeight) maxHeight = occupied
                }
            }
            if (v is ViewGroup) {
                for (i in 0 until v.childCount) walk(v.getChildAt(i))
            }
        }
        walk(container)
        return maxHeight
    }

    private fun updateAttributionPosition(panelHeight: Int) {
        val attribution = attributionView ?: return
        val params = attribution.layoutParams as? FrameLayout.LayoutParams ?: return
        if (driverStartedNavigation) {
            positionActiveTopOverlays()
            return
        }
        val extraGap = if (panelHeight > 0) panelHeight + 8.dp() else 0
        val targetBottom = 12.dp() + extraGap
        if (params.gravity != (Gravity.BOTTOM or Gravity.START) || params.bottomMargin != targetBottom) {
            params.gravity = Gravity.BOTTOM or Gravity.START
            params.setMargins(12.dp(), 0, 0, targetBottom)
            attribution.layoutParams = params
        }
    }

    private fun positionActiveTopOverlays() {
        if (!driverStartedNavigation) return
        val navView = navigationView ?: return
        val bannerBottom = measureTopBannerBottom(navView)
        val topOffset = if (bannerBottom > 0) bannerBottom + 10.dp() else 12.dp()
        controlPanel?.let { panel ->
            val params = panel.layoutParams as? FrameLayout.LayoutParams ?: return@let
            val desiredGravity = Gravity.TOP or Gravity.END
            if (params.gravity != desiredGravity || params.topMargin != topOffset || params.width != -2) {
                params.width = -2
                params.height = -2
                params.gravity = desiredGravity
                params.setMargins(0, topOffset, 10.dp(), 0)
                panel.layoutParams = params
            }
        }
        attributionView?.let { attribution ->
            val params = attribution.layoutParams as? FrameLayout.LayoutParams ?: return@let
            val desiredGravity = Gravity.TOP or Gravity.START
            if (params.gravity != desiredGravity || params.topMargin != topOffset) {
                params.gravity = desiredGravity
                params.setMargins(10.dp(), topOffset, 0, 0)
                attribution.layoutParams = params
            }
        }
    }

    private fun applyMapViewportPadding() {
        val navView = navigationView ?: return
        if (navView.height <= 0) return
        val map = navView.retrieveNavigationmapLibreMap()?.retrieveMap() ?: return
        val maxPad = navView.height / 3
        val topPad: Int
        val bottomPad: Int
        if (driverStartedNavigation) {
            val bannerBottom = measureTopBannerBottom(navView)
            val measuredBottom = measureBottomOverlayHeight(navView)
            topPad = bannerBottom.coerceIn(0, maxPad)
            bottomPad = maxOf(measuredBottom + 24.dp(), 160.dp()).coerceAtMost(maxPad)
        } else {
            val prepHeight = controlPanel?.height ?: 0
            topPad = 16.dp().coerceAtMost(maxPad)
            bottomPad = (prepHeight + 28.dp()).coerceAtMost(maxPad)
        }
        runCatching {
            val current = map.padding
            if (current == null || current.size < 4 || current[1] != topPad || current[3] != bottomPad) {
                map.setPadding(0, topPad, 0, bottomPad)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        Log.d(TAG, "onCreate: initializing MapLibre")
        MapLibre.getInstance(this)
        super.onCreate(savedInstanceState)
        stopId = savedInstanceState?.getString(STATE_STOP_ID)
            ?: intent.getStringExtra(EXTRA_STOP_ID).orEmpty()
        styleUrl = savedInstanceState?.getString(STATE_STYLE_URL)
            ?: intent.getStringExtra(EXTRA_STYLE_URL).takeUnless { it.isNullOrBlank() }
            ?: DEFAULT_STYLE_URL
        routingBaseUrl = savedInstanceState?.getString(STATE_ROUTING_BASE_URL)
            ?: intent.getStringExtra(EXTRA_ROUTING_BASE_URL).takeUnless { it.isNullOrBlank() }
            ?: DEFAULT_ROUTING_BASE_URL
        routeKey = savedInstanceState?.getString(STATE_ROUTE_KEY)
            ?: intent.getStringExtra(EXTRA_REGION_KEY).orEmpty()
        originLat = savedInstanceState?.getDouble(STATE_ORIGIN_LAT, Double.NaN)
            ?: intent.getDoubleExtra(EXTRA_ORIGIN_LAT, Double.NaN)
        originLon = savedInstanceState?.getDouble(STATE_ORIGIN_LON, Double.NaN)
            ?: intent.getDoubleExtra(EXTRA_ORIGIN_LON, Double.NaN)
        originSpeedMps = savedInstanceState?.getDouble("wkmc.originSpeedMps", 0.0)
            ?: intent.getDoubleExtra(EXTRA_ORIGIN_SPEED_MPS, 0.0)
        destLat = savedInstanceState?.getDouble(STATE_DEST_LAT, Double.NaN)
            ?: intent.getDoubleExtra(EXTRA_DEST_LAT, Double.NaN)
        destLon = savedInstanceState?.getDouble(STATE_DEST_LON, Double.NaN)
            ?: intent.getDoubleExtra(EXTRA_DEST_LON, Double.NaN)

        savedInstanceState?.getString(STATE_ROUTE_JSON)?.let { routeJson ->
            try {
                pendingRoute = org.maplibre.navigation.core.models.DirectionsRoute.fromJson(routeJson)
                Log.d(TAG, "route reused: stop_id=$stopId key=$routeKey")
            } catch (error: Exception) {
                Log.e(TAG, "route restore exception: ${error.message}", error)
            }
        }

        if (!hasLocationPermission()) {
            Log.e(TAG, "location permission missing")
            finishWithError(ValhallaRouteErrorCode.PERMISSION, "Location permission is required for navigation")
            return
        }
        val restoringActivity = savedInstanceState != null
        Log.d(TAG, "creating NavigationView: restoredActivity=$restoringActivity existingView=${navigationView != null}")
        val dark = isDarkMode()
        val root = FrameLayout(this).apply {
            setBackgroundColor(if (dark) Color.parseColor("#0F1512") else Color.parseColor("#F4F7F5"))
        }
        navigationRoot = root
        val view = navigationView ?: (layoutInflater.inflate(R.layout.wkmc_navigation_view, root, false) as NavigationView).also {
            navigationView = it
        }
        view.onCreate(savedInstanceState)
        navigationViewCreated = true
        Log.d(TAG, "calling NavigationView.onCreate")
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        view.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            if (driverStartedNavigation) positionActiveTopOverlays()
            applyMapViewportPadding()
        }
        val attribution = TextView(this).apply {
            text = "© OpenFreeMap contributors"
            setTextColor(if (dark) Color.parseColor("#DDE5E0") else Color.DKGRAY)
            background = roundedBackground(
                if (dark) Color.parseColor("#CC141B17") else Color.parseColor("#E6FFFFFF"),
                8,
            )
            setPadding(8.dp(), 4.dp(), 8.dp(), 4.dp())
            textSize = 10f
        }
        val attributionParams = FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.START).apply {
            setMargins(12.dp(), 0, 0, 12.dp())
        }
        attributionView = attribution
        root.addView(attribution, attributionParams)
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            val cutouts = insets.getInsets(WindowInsetsCompat.Type.displayCutout())
            val left = maxOf(bars.left, cutouts.left)
            val top = maxOf(bars.top, cutouts.top)
            val right = maxOf(bars.right, cutouts.right)
            val bottom = maxOf(bars.bottom, cutouts.bottom)
            bottomSystemInset = bottom
            root.setPadding(left, top, right, bottom)
            root.post {
                if (driverStartedNavigation) {
                    positionActiveTopOverlays()
                } else {
                    updateAttributionPosition(controlPanel?.height ?: 0)
                }
                applyMapViewportPadding()
            }
            Log.d(TAG, "applied system bar insets: left=$left, top=$top, right=$right, bottom=$bottom")
            insets
        }
        setContentView(root)
        ViewCompat.requestApplyInsets(root)
        showPreparationNavigationView()
        scheduleStartupTimeout()
        root.post {
            Log.d(TAG, "calling NavigationView.initialize")
            val viewHeightDp = (view.height.takeIf { it > 0 } ?: root.height).toDouble() /
                resources.displayMetrics.density.toDouble()
            val lookahead = NavigationCameraMath.lookaheadMeters(originSpeedMps)
            val zoom = NavigationCameraMath.zoom(originLat, viewHeightDp, lookahead)
            Log.d(TAG, "camera speed=${originSpeedMps}m/s lookahead=${lookahead}m zoom=${zoom} viewHeightDp=${viewHeightDp}")
            val initialCamera = CameraPosition.Builder()
                .target(org.maplibre.android.geometry.LatLng(originLat, originLon))
                .zoom(zoom)
                .build()
            view.initialize(this, initialCamera)
            if (pendingRoute == null) fetchRouteAndStart() else updateNavigationStatus()
        }
    }

    override fun onStart() {
        super.onStart()
        if (navigationViewCreated) navigationView?.onStart()
    }

    override fun onResume() {
        super.onResume()
        if (navigationViewCreated) navigationView?.onResume()
    }

    override fun onPause() {
        if (navigationViewCreated) navigationView?.onPause()
        super.onPause()
    }

    override fun onStop() {
        if (navigationViewCreated) navigationView?.onStop()
        super.onStop()
    }

    override fun onLowMemory() {
        if (navigationViewCreated) navigationView?.onLowMemory()
        super.onLowMemory()
    }

    private fun fetchRouteAndStart() {
        routeLoading = true
        updateNavigationStatus()
        Log.d(TAG, "validating navigation coordinates")
        if (listOf(originLat, originLon, destLat, destLon).any { it.isNaN() }) {
            Log.e(TAG, "navigation coordinates are missing")
            finishWithError(ValhallaRouteErrorCode.PARSE, "Navigation coordinates are missing")
            return
        }
        routeFuture = executor.submit {
            try {
                Log.d(TAG, "fetching Valhalla route from $routingBaseUrl")
                val parsed = routeClient.fetch(
                    routingBaseUrl,
                    ValhallaRouteRequest(originLat, originLon, destLat, destLon),
                )
                mainHandler.post {
                    routeLoading = false
                    pendingRoute = parsed.route
                    if (routeKey.isBlank()) routeKey = routeKeyForRoute(stopId, parsed.route)
                    if (readinessCallbackReceived) {
                        startupTimeoutRunnable?.let(mainHandler::removeCallbacks)
                    }
                    Log.d(TAG, "route fetched: stop_id=$stopId key=$routeKey")
                    Log.d(TAG, "route parsed; waiting for map style")
                    updateNavigationStatus()
                    loadStyleIfReady()
                }
            } catch (error: ValhallaRouteException) {
                routeLoading = false
                Log.e(TAG, "Valhalla route failed: ${error.message}", error)
                finishWithError(error.code, error.message)
            } catch (error: Exception) {
                routeLoading = false
                Log.e(TAG, "unexpected route failure: ${error.message}", error)
                finishWithError(ValhallaRouteErrorCode.NETWORK, error.message ?: "Route request failed")
            }
        }
    }

    override fun onNavigationReady(ready: Boolean) {
        Log.d(TAG, "readiness callback received (isRunning=$ready)")
        readinessCallbackReceived = true
        if (pendingRoute != null) {
            startupTimeoutRunnable?.let(mainHandler::removeCallbacks)
        }
        updateNavigationStatus()
        loadStyleIfReady()
    }

    private fun showPreparationNavigationView() {
        val root = navigationRoot ?: return
        if (controlPanel != null) return
        navShellConfigured = false
        val dark = isDarkMode()
        val surface = if (dark) Color.parseColor("#F018201B") else Color.parseColor("#F5FFFFFF")
        val primaryText = if (dark) Color.parseColor("#F1F5F3") else Color.parseColor("#111A15")
        val secondaryText = if (dark) Color.parseColor("#B0BEB6") else Color.parseColor("#54625A")
        val outline = if (dark) Color.parseColor("#35433B") else Color.parseColor("#D5DED9")
        val brandGreen = Color.parseColor("#176B45")

        preparationTitle = TextView(this).apply {
            text = "Preparing navigation…"
            textSize = 18f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(primaryText)
        }
        statusText = TextView(this).apply {
            text = "Getting route…"
            textSize = 13f
            setTextColor(secondaryText)
            setPadding(0, 2.dp(), 0, 8.dp())
        }
        preparingProgress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = true
            layoutParams = LinearLayout.LayoutParams(-1, 4.dp()).apply {
                setMargins(0, 0, 0, 8.dp())
            }
        }
        routeCard = TextView(this).apply {
            textSize = 14f
            setTextColor(primaryText)
            setPadding(0, 0, 0, 12.dp())
        }
        val bubbleRow = LinearLayout(this).apply {
            tag = "navigation_bubbles"
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            addView(
                bubble("--", "ETA").also { etaValue = it },
                LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = 6.dp() },
            )
            addView(
                bubble("--", "Distance").also { distanceValue = it },
                LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = 6.dp() },
            )
            addView(
                bubble("--", "Speed").also { speedValue = it },
                LinearLayout.LayoutParams(0, -2, 1f),
            )
        }
        val cancelBtn = Button(this).apply {
            tag = "cancel"
            text = "Cancel"
            isAllCaps = false
            textSize = 14f
            setTextColor(primaryText)
            background = roundedBackground(Color.TRANSPARENT, 12, outline)
            setPadding(16.dp(), 10.dp(), 16.dp(), 10.dp())
            setOnClickListener {
                Log.d(TAG, "preparation cancel source: Cancel button tap")
                Log.d(TAG, "navigation preparation cancelled")
                routeRequestCancelledByUser = true
                navigationView?.stopNavigation()
                speechPlayer?.onDestroy()
                routeClient.cancel()
                routeFuture?.cancel(true)
                finishOnce(hashMapOf("status" to "cancelled", "code" to "CANCELLED"))
            }
        }
        val startBtn = Button(this).apply {
            tag = "start_navigation"
            text = "Start"
            isAllCaps = false
            textSize = 15f
            isEnabled = false
            alpha = 0.5f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = roundedBackground(brandGreen, 12)
            setPadding(20.dp(), 10.dp(), 20.dp(), 10.dp())
            setOnClickListener {
                Log.d(TAG, "Start tapped: revealing prepared navigation view")
                driverStartedNavigation = true
                speechPlayer?.setMuted(false)
                navigationStarted = true
                showNavigationBubbleShell()
                updateNavigationStatus()
                Log.d(TAG, "Start calls: speechPlayer.setMuted(false), showNavigationBubbleShell(), updateNavigationStatus()")
            }
        }
        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(cancelBtn, LinearLayout.LayoutParams(0, 46.dp(), 1f).apply { marginEnd = 8.dp() })
            addView(startBtn, LinearLayout.LayoutParams(0, 46.dp(), 1.4f))
        }
        actionRow = buttons

        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBackground(surface, 20, outline)
            elevation = 10.dp().toFloat()
            setPadding(16.dp(), 14.dp(), 16.dp(), 14.dp())
            addView(preparationTitle)
            addView(statusText)
            addView(preparingProgress)
            addView(routeCard)
            addView(bubbleRow)
            addView(buttons)
            addOnLayoutChangeListener { view, _, _, _, _, _, _, _, _ ->
                if (!driverStartedNavigation) {
                    updateAttributionPosition(view.height)
                    applyMapViewportPadding()
                }
            }
        }
        controlPanel = panel
        val panelParams = FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            setMargins(12.dp(), 0, 12.dp(), 12.dp())
        }
        root.addView(panel, panelParams)
        panel.post {
            updateAttributionPosition(panel.height)
            applyMapViewportPadding()
        }
        updateNavigationStatus()
    }

    private fun bubble(value: String, label: String): TextView {
        val dark = isDarkMode()
        return TextView(this).apply {
            text = formatMetric(value, label)
            textSize = 12f
            gravity = Gravity.CENTER
            setTextColor(if (dark) Color.parseColor("#F1F5F3") else Color.parseColor("#111A15"))
            background = roundedBackground(
                if (dark) Color.parseColor("#222C26") else Color.parseColor("#F2F6F4"),
                10,
                if (dark) Color.parseColor("#35433B") else Color.parseColor("#DCE4DF"),
            )
            setPadding(8.dp(), 6.dp(), 8.dp(), 6.dp())
        }
    }

    private fun updateNavigationStatus() {
        val view = navigationView
        val drawnFeatureCount = if (previewSessionStarted && view != null) {
            runCatching { routeSourceFeatureCount(view) }.getOrDefault(0)
        } else {
            0
        }
        val ready = drawnFeatureCount > 0 && !driverStartedNavigation
        val status = when {
            failureCode != null -> failureMessage ?: "Navigation failed"
            pendingRoute == null || routeLoading -> "Getting route…"
            !styleLoaded -> "Loading map…"
            !previewSessionStarted -> "Drawing route…"
            drawnFeatureCount == 0 -> "Drawing route…"
            !driverStartedNavigation -> "Ready to drive"
            else -> "Navigating"
        }
        preparationTitle?.text = when {
            failureCode != null -> "Navigation unavailable"
            ready -> "Route ready"
            driverStartedNavigation -> "Navigating"
            else -> "Preparing navigation…"
        }
        statusText?.text = status
        preparingProgress?.visibility =
            if (!ready && !driverStartedNavigation && failureCode == null) View.VISIBLE else View.GONE
        routeCard?.text = pendingRoute?.let {
            "${NavigationCardFormatter.distanceKm(it.distance)}  •  ${NavigationCardFormatter.durationMinutes(it.duration)}"
        } ?: "Calculating distance and ETA…"
        controlPanel?.findViewWithTag<Button>("start_navigation")?.apply {
            if (!driverStartedNavigation) {
                isEnabled = ready
                alpha = if (ready) 1f else 0.5f
                visibility = View.VISIBLE
            }
        }
        if (pendingRoute != null && readinessCallbackReceived && styleLoaded && !previewSessionStarted) {
            maybeStartNavigation()
        }
    }

    private fun routeSourceFeatureCount(view: NavigationView): Int {
        val map = view.retrieveNavigationmapLibreMap()?.retrieveMap() ?: return 0
        val style = map.style ?: return 0
        return style.getSourceAs<GeoJsonSource>(ROUTE_SOURCE_ID)
            ?.querySourceFeatures(Expression.literal(true))?.size ?: 0
    }

    private fun loadStyleIfReady() {
        if (!readinessCallbackReceived || pendingRoute == null || styleLoaded) return
        val view = navigationView ?: return
        if (pendingRoute == null) return
        Log.d(TAG, "loading navigation style day/night: $styleUrl")
        executor.execute {
            try {
                checkStyleEndpoint(styleUrl)
                mainHandler.post { applyStyle(view) }
            } catch (error: ValhallaRouteException) {
                finishWithError(error.code, error.message)
            } catch (error: Exception) {
                Log.e(TAG, "style load exception: ${error.message}", error)
                finishWithError(ValhallaRouteErrorCode.NETWORK, error.message ?: "Map style request failed")
            }
        }
    }

    private fun maybeStartNavigation() {
        if (previewSessionStarted || navigationStartRequested) return
        val view = navigationView ?: return
        val route = pendingRoute ?: return
        if (!readinessCallbackReceived || !styleLoaded) {
            updateNavigationStatus()
            return
        }
        navigationStartRequested = true
        Log.d(TAG, "preview session start requested")
        logNavigationLayers(view, "before preview session")
        startNavigation(view, route)
    }

    private fun checkStyleEndpoint(url: String) {
        val connection = try {
            URL(url).openConnection() as HttpURLConnection
        } catch (error: UnknownHostException) {
            val message = "Unable to resolve map style host '${URL(url).host}': ${error.message}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        }
        try {
            connection.requestMethod = "GET"
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            val status = connection.responseCode
            if (status !in 200..299) {
                val message = "Map style server '$url' returned HTTP $status"
                Log.e(TAG, message)
                throw ValhallaRouteException(ValhallaRouteErrorCode.SERVER, message)
            }
            Log.d(TAG, "map style endpoint available: HTTP $status")
        } catch (error: ValhallaRouteException) {
            throw error
        } catch (error: UnknownHostException) {
            val message = "Unable to resolve map style host '${URL(url).host}': ${error.message}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } catch (error: SocketTimeoutException) {
            val message = "Map style request to '$url' timed out after 10 seconds"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } catch (error: Exception) {
            val message = "Map style request to '$url' failed: ${error.message ?: "network error"}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } finally {
            connection.disconnect()
        }
    }

    private fun applyStyle(
        view: NavigationView,
    ) {
        val map = view.retrieveNavigationmapLibreMap()?.retrieveMap()
        if (map == null) {
            finishWithError(ValhallaRouteErrorCode.NOT_READY, "Map style failed: Navigation map is unavailable")
            return
        }
        styleLoaded = false
        Log.d(TAG, "style set: $styleUrl")
        Log.d(TAG, "requesting map style: $styleUrl")
        try {
            map.setStyle(styleUrl) {
                try {
                    Log.d(TAG, "map style loaded: $styleUrl")
                    styleLoaded = true
                    styleTimeoutRunnable?.let(mainHandler::removeCallbacks)
                    Log.d(TAG, "style set (day/night): $styleUrl")
                    Log.d(TAG, "style reload route handling: SDK NavigationMapRoute redraw is in effect")
                    Log.d(TAG, "style loaded; awaiting prepared preview session")
                    applyMapViewportPadding()
                    waitForRouteSourceBeforeSession(view, 1)
                } catch (error: Exception) {
                    Log.e(TAG, "style load exception: ${error.message}", error)
                    finishWithError(ValhallaRouteErrorCode.NETWORK, error.message ?: "Map style failed")
                }
            }
        } catch (error: Exception) {
            Log.e(TAG, "navigation start exception: ${error.message}", error)
            finishWithError(ValhallaRouteErrorCode.NOT_READY, error.message ?: "Navigation start failed")
        }
        val timeout = Runnable {
            if (!styleLoaded) {
                val host = runCatching { java.net.URL(styleUrl).host }.getOrDefault(styleUrl)
                val message = "Map style request to '$styleUrl' failed or timed out after ${STYLE_TIMEOUT_MS / 1000} seconds (host: $host)"
                Log.e(TAG, message)
                Log.e(TAG, "style failed: $message")
                finishWithError(ValhallaRouteErrorCode.NETWORK, message)
            }
        }
        styleTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, STYLE_TIMEOUT_MS)
    }

    private fun waitForRouteSourceBeforeSession(view: NavigationView, attempt: Int) {
        val map = view.retrieveNavigationmapLibreMap()?.retrieveMap()
        val sourceReady = map?.style?.getSource(ROUTE_SOURCE_ID) != null
        if (sourceReady) {
            Log.d(TAG, "route source ready before session start: attempt=$attempt")
            updateNavigationStatus()
        } else if (attempt >= 50) {
            Log.d(TAG, "route source not ready after 2.5 s")
            updateNavigationStatus()
        } else {
            mainHandler.postDelayed({
                waitForRouteSourceBeforeSession(view, attempt + 1)
            }, 50L)
        }
    }

    private fun startNavigation(
        view: NavigationView,
        route: org.maplibre.navigation.core.models.DirectionsRoute,
    ) {
        try {
            if (progressListenerAdded) {
                Log.d(TAG, "progress listener already registered; refusing duplicate add")
                return
            }
            progressListenerAdded = true
            progressListenerAddCount++
            Log.d(TAG, "progress listener added: count=$progressListenerAddCount")
            val options = NavigationViewOptions.builder()
                .directionsRoute(route)
                .lightThemeResId(R.style.WkmcNavigationViewLight)
                .darkThemeResId(R.style.WkmcNavigationViewDark)
                .navigationOptions(MapLibreNavigationOptions())
                .navigationListener(this)
                .progressChangeListener(progressChangeListener)
                .speechPlayer((speechPlayer ?: MutableSpeechPlayer(this).also { speechPlayer = it }).apply { setMuted(true) })
                .locationEngine(GoogleLocationEngine(this, Looper.getMainLooper()))
                .build()
            val optionSummary = NavigationSessionState.summary(route)
            Log.d(TAG, "session route set (options): steps=${optionSummary.stepCount} pointCount=${optionSummary.pointCount}")
            logRouteShape("decoded/options", route)
            Log.d(TAG, "navigation view start requested with style URL: $styleUrl")
            Log.d(TAG, "starting turn-by-turn navigation")
            view.startNavigation(options)
            previewSessionStarted = true
            Log.d(TAG, "navigation started")
            val session = view.retrieveMapLibreNavigation()
            val sessionRoute = session?.route
            if (sessionRoute != null) {
                val summary = NavigationSessionState.summary(sessionRoute)
                Log.d(TAG, "session route set: steps=${summary.stepCount} pointCount=${summary.pointCount}")
                logRouteShape("library session", sessionRoute)
            } else {
                Log.e(TAG, "session route set: missing")
            }
            view.post { applyMapViewportPadding() }
        } catch (error: Exception) {
            removeProgressListenerIfNeeded("start failure")
            Log.e(TAG, "navigation start exception: ${error.message}", error)
            finishWithError(ValhallaRouteErrorCode.NOT_READY, error.message ?: "Navigation start failed")
        }
    }

    private fun showNavigationBubbleShell() {
        if (navShellConfigured) return
        val panel = controlPanel ?: return
        val bubbles = panel.findViewWithTag<LinearLayout>("navigation_bubbles") ?: return
        val endBtn = panel.findViewWithTag<Button>("cancel")
        val startBtn = panel.findViewWithTag<Button>("start_navigation")

        preparationTitle?.visibility = View.GONE
        statusText?.visibility = View.GONE
        preparingProgress?.visibility = View.GONE
        routeCard?.visibility = View.GONE
        startBtn?.visibility = View.GONE
        actionRow?.visibility = View.GONE

        val cardWidth = 96.dp()
        panel.orientation = LinearLayout.VERTICAL
        panel.gravity = Gravity.CENTER_HORIZONTAL
        panel.setPadding(8.dp(), 8.dp(), 8.dp(), 8.dp())
        panel.background = roundedBackground(
            if (isDarkMode()) Color.parseColor("#E618201B") else Color.parseColor("#F0FFFFFF"),
            16,
            if (isDarkMode()) Color.parseColor("#35433B") else Color.parseColor("#D5DED9"),
        )

        bubbles.orientation = LinearLayout.VERTICAL
        bubbles.gravity = Gravity.CENTER_HORIZONTAL
        bubbles.visibility = View.VISIBLE
        bubbles.layoutParams = LinearLayout.LayoutParams(-2, -2)

        etaValue?.layoutParams = LinearLayout.LayoutParams(cardWidth, -2).apply { bottomMargin = 4.dp() }
        distanceValue?.layoutParams = LinearLayout.LayoutParams(cardWidth, -2).apply { bottomMargin = 4.dp() }
        speedValue?.layoutParams = LinearLayout.LayoutParams(cardWidth, -2).apply { bottomMargin = 6.dp() }

        endBtn?.apply {
            text = "End"
            textSize = 13f
            setTextColor(Color.WHITE)
            background = roundedBackground(Color.parseColor("#C62828"), 10)
            setPadding(8.dp(), 6.dp(), 8.dp(), 6.dp())
            visibility = View.VISIBLE
            if (parent !== panel) {
                (parent as? LinearLayout)?.removeView(this)
                panel.addView(this, LinearLayout.LayoutParams(cardWidth, 36.dp()))
            }
        }

        etaValue?.text = formatMetric("--", "ETA")
        distanceValue?.text = formatMetric("--", "Distance")
        speedValue?.text = formatMetric("--", "Speed")
        navShellConfigured = true
        positionActiveTopOverlays()
        navigationView?.post {
            positionActiveTopOverlays()
            applyMapViewportPadding()
        }
    }

    private fun updateProgressCard(speedMps: Double, distanceMeters: Double, durationSeconds: Double) {
        if (!navShellConfigured) showNavigationBubbleShell()
        etaValue?.text = formatMetric(
            NavigationCardFormatter.etaClock(System.currentTimeMillis(), durationSeconds),
            "ETA",
        )
        distanceValue?.text = formatMetric(
            NavigationCardFormatter.distanceKm(distanceMeters),
            "Distance",
        )
        speedValue?.text = formatMetric(
            if (speedMps.isNaN()) "--" else NavigationCardFormatter.speedKmh(speedMps),
            "Speed",
        )
        positionActiveTopOverlays()
        applyMapViewportPadding()
    }

    private fun drawRouteAfterSession(
        view: NavigationView,
        route: org.maplibre.navigation.core.models.DirectionsRoute,
        reason: String,
    ) {
        if (route.geometry.isBlank()) {
            Log.e(TAG, "route line missing")
            return
        }
        val sessionRoute = view.retrieveMapLibreNavigation()?.route
        if (sessionRoute == null) {
            Log.e(TAG, "library route call skipped: session route missing")
            return
        }
        Log.d(TAG, "library route call: reason=$reason pointCount=${NavigationSessionState.encodedPolylinePointCount(sessionRoute.geometry)}")
        view.drawRoute(route)
        confirmRouteDrawn(view, reason)
    }

    private fun confirmRouteDrawn(view: NavigationView, stage: String) {
        mainHandler.postDelayed({
            val state = logNavigationLayers(view, "$stage route confirmation")
            if (state.featureCount > 0 && state.visible) {
                Log.d(TAG, "route line added: pointCount=${state.pointCount} featureCount=${state.featureCount}")
            } else {
                Log.d(TAG, "route not yet drawn after library route call: featureCount=${state.featureCount} visible=${state.visible}")
                awaitRouteDrawn(view, 1)
            }
            updateNavigationStatus()
        }, 100L)
    }

    private fun awaitRouteDrawn(view: NavigationView, attempt: Int) {
        if (destroyed || attempt > 200) return
        mainHandler.postDelayed({
            val count = runCatching { routeSourceFeatureCount(view) }.getOrDefault(0)
            if (count > 0) {
                val state = logNavigationLayers(view, "after route call")
                if (state.featureCount > 0 && state.visible) {
                    Log.d(TAG, "route line added: pointCount=${state.pointCount} featureCount=${state.featureCount}")
                }
                updateNavigationStatus()
            } else {
                awaitRouteDrawn(view, attempt + 1)
            }
        }, 100L)
    }

    private data class RouteLayerState(
        val visible: Boolean,
        val featureCount: Int,
        val pointCount: Int,
    )

    private fun logNavigationLayers(view: NavigationView, stage: String): RouteLayerState {
        return try {
            val map = view.retrieveNavigationmapLibreMap()?.retrieveMap()
                ?: return RouteLayerState(false, 0, 0)
            val style = map.style ?: return RouteLayerState(false, 0, 0)
            val layerIds = style.layers.map { it.id }
            val relevant = layerIds.filter { id ->
                id.contains("route", ignoreCase = true) ||
                    id.contains("offline", ignoreCase = true) ||
                    id.contains("label", ignoreCase = true) ||
                    id == ROUTE_SOURCE_ID || id == ROUTE_LAYER_ID
            }
            val routeLayer = style.getLayer(ROUTE_LAYER_ID)
            val routeLine = routeLayer as? LineLayer
            val visibilityValue = readLayerProperty("visibility") { routeLine?.visibility?.toString() }
            val visible = visibilityValue == "visible" || visibilityValue.contains("visible")
            val opacity = readLayerProperty("opacity") { routeLine?.lineOpacity?.toString() }
            val width = readLayerProperty("width") { routeLine?.lineWidth?.toString() }
            val routeIndex = style.layers.indexOfFirst { it.id == ROUTE_LAYER_ID }
            val routeSource = style.getSourceAs<GeoJsonSource>(ROUTE_SOURCE_ID)
            val styleSource = style.getSource(ROUTE_SOURCE_ID)
            val sourceListIds = style.sources.map { it.id }
            val sourceInStyleList = sourceListIds.contains(ROUTE_SOURCE_ID)
            val sameSourceObject = routeSource != null && routeSource === styleSource
            val featureCount = try {
                routeSource
                    ?.querySourceFeatures(Expression.literal(true))?.size ?: 0
            } catch (error: Throwable) {
                Log.e(TAG, "layer property unreadable: route source feature count: ${error.message}", error)
                0
            }
            val pointCount = pendingRoute?.let { NavigationSessionState.encodedPolylinePointCount(it.geometry) } ?: 0
            Log.d(TAG, "navigation layers after $stage: relevant=$relevant allCount=${layerIds.size}")
            Log.d(TAG, "route source read: id=$ROUTE_SOURCE_ID sourceObjectPresent=${routeSource != null} styleSourcePresent=${styleSource != null} sourceInStyleList=$sourceInStyleList sameSourceObject=$sameSourceObject sourceListIds=$sourceListIds")
            Log.d(TAG, "route layer=$ROUTE_LAYER_ID source=$ROUTE_SOURCE_ID shield=$ROUTE_SHIELD_LAYER_ID waypointSource=$WAYPOINT_SOURCE_ID waypointLayer=$WAYPOINT_LAYER_ID visible=$visible visibilityValue=$visibilityValue opacity=$opacity width=$width zOrder=$routeIndex featureCount=$featureCount locationUpdates=$sessionLocationUpdateCount")
            Log.d(TAG, "navigation camera pitch=${map.cameraPosition.tilt}")
            if (routeLine != null && visible && featureCount > 0) {
                Log.d(TAG, "route drawn in navigation view")
            }
            RouteLayerState(visible, featureCount, pointCount)
        } catch (error: Throwable) {
            Log.e(TAG, "layer property unreadable: diagnostic: ${error.message}", error)
            RouteLayerState(false, 0, 0)
        }
    }

    private fun readLayerProperty(name: String, read: () -> Any?): String = try {
        NavigationSessionState.safeLayerProperty(read())
    } catch (error: Throwable) {
        Log.e(TAG, "layer property unreadable: $name: ${error.message}", error)
        "unreadable"
    }

    private fun logRouteShape(label: String, route: org.maplibre.navigation.core.models.DirectionsRoute?) {
        if (route == null) {
            Log.d(TAG, "route object $label: missing")
            return
        }
        val pointCount = NavigationSessionState.encodedPolylinePointCount(route.geometry)
        val steps = route.legs.flatMap { it.steps }
        val stepsWithGeometry = steps.count { it.geometry.isNotBlank() }
        val stepsWithManeuver = steps.count { it.maneuver != null }
        Log.d(TAG, "route object $label: geometryPointCount=$pointCount legs=${route.legs.size} steps=${steps.size} stepsWithGeometry=$stepsWithGeometry stepsWithManeuver=$stepsWithManeuver geometryNonEmpty=${route.geometry.isNotBlank()} profile=${route.routeOptions?.profile ?: "null"}")
    }

    private fun routeKeyForRoute(stopId: String, route: org.maplibre.navigation.core.models.DirectionsRoute): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(route.geometry.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        return "$stopId:$digest"
    }

    private fun removeProgressListenerIfNeeded(source: String) {
        if (!progressListenerAdded) return
        navigationView?.retrieveMapLibreNavigation()?.removeProgressChangeListener(progressChangeListener)
        progressListenerAdded = false
        firstLocationDiagnosticLogged = false
        sessionLocationUpdateCount = 0
        progressListenerRemoveCount++
        Log.d(TAG, "progress listener removed: count=$progressListenerRemoveCount source=$source")
    }

    private fun hasLocationPermission(): Boolean =
        ActivityCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED ||
            ActivityCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun finishWithError(code: ValhallaRouteErrorCode, message: String) {
        Log.e(TAG, "navigation failure code=$code message=$message")
        if (destroyed) return
        mainHandler.post {
            if (destroyed) return@post
            showFailureOnScreen(code, message)
        }
    }

    private fun showFailureOnScreen(code: ValhallaRouteErrorCode, message: String) {
        if (finished) return
        failureCode = code
        failureMessage = message
        val dark = isDarkMode()
        val bg = if (dark) Color.parseColor("#0F1512") else Color.parseColor("#F4F7F5")
        val primaryText = if (dark) Color.parseColor("#F1F5F3") else Color.parseColor("#111A15")
        val secondaryText = if (dark) Color.parseColor("#B0BEB6") else Color.parseColor("#54625A")
        val outline = if (dark) Color.parseColor("#35433B") else Color.parseColor("#D5DED9")
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24.dp(), 48.dp(), 24.dp(), 24.dp())
            setBackgroundColor(bg)
        }
        content.addView(TextView(this).apply {
            text = "Navigation failed"
            textSize = 24f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(primaryText)
        })
        content.addView(TextView(this).apply {
            text = "[$code]\n$message"
            textSize = 15f
            setTextColor(secondaryText)
            setPadding(0, 16.dp(), 0, 24.dp())
        })
        content.addView(
            Button(this).apply {
                text = "Retry"
                isAllCaps = false
                setTextColor(Color.WHITE)
                background = roundedBackground(Color.parseColor("#176B45"), 14)
                setOnClickListener { retryNavigation() }
            },
            LinearLayout.LayoutParams(-1, 48.dp()).apply { bottomMargin = 10.dp() },
        )
        content.addView(
            Button(this).apply {
                text = "Back to app"
                isAllCaps = false
                setTextColor(primaryText)
                background = roundedBackground(Color.TRANSPARENT, 14, outline)
                setOnClickListener {
                    finishOnce(hashMapOf(
                        "status" to "error",
                        "code" to (failureCode ?: ValhallaRouteErrorCode.NETWORK).name,
                        "message" to (failureMessage ?: "Navigation failed"),
                    ))
                }
            },
            LinearLayout.LayoutParams(-1, 48.dp()),
        )
        setContentView(ScrollView(this).apply {
            setBackgroundColor(bg)
            addView(content)
        })
    }

    private fun retryNavigation() {
        Log.d(TAG, "retry requested")
        failureCode = null
        failureMessage = null
        finished = false
        navigationStarted = false
        navigationStartRequested = false
        previewSessionStarted = false
        driverStartedNavigation = false
        navShellConfigured = false
        speechPlayer?.setMuted(true)
        styleLoaded = false
        styleTimeoutRunnable?.let(mainHandler::removeCallbacks)
        scheduleStartupTimeout()
        navigationRoot?.let { root ->
            controlPanel?.let(root::removeView)
            controlPanel = null
            actionRow = null
            showPreparationNavigationView()
            updateAttributionPosition(0)
            setContentView(root)
            ViewCompat.requestApplyInsets(root)
        }
        updateNavigationStatus()
        if (pendingRoute == null) {
            fetchRouteAndStart()
        } else {
            loadStyleIfReady()
        }
    }

    private fun scheduleStartupTimeout() {
        startupTimeoutRunnable?.let(mainHandler::removeCallbacks)
        startupTimeoutRunnable = Runnable {
            if ((!readinessCallbackReceived || pendingRoute == null) && !finished && !destroyed) {
                routeClient.cancel()
                routeFuture?.cancel(true)
                finishWithError(
                    ValhallaRouteErrorCode.TIMEOUT,
                    "Navigation startup did not receive both the readiness callback and parsed route within ${STARTUP_TIMEOUT_MS / 1000} seconds",
                )
            }
        }
        mainHandler.postDelayed(startupTimeoutRunnable!!, STARTUP_TIMEOUT_MS)
    }

    private fun finishOnce(result: HashMap<String, String>) {
        if (finished) return
        finished = true
        setResult(Activity.RESULT_OK, Intent().putExtra(EXTRA_RESULT, result))
        finish()
    }

    override fun onCancelNavigation() {
        Log.d(TAG, "navigation cancelled")
        removeProgressListenerIfNeeded("navigation cancelled")
        finishOnce(hashMapOf("status" to "cancelled", "code" to "CANCELLED"))
    }

    override fun onNavigationFinished() {
        Log.d(TAG, "navigation finished")
        removeProgressListenerIfNeeded("navigation finished")
        finishOnce(hashMapOf("status" to "success", "code" to "COMPLETED"))
    }

    override fun onNavigationRunning() {
        previewSessionStarted = true
        navigationStartRequested = false
        Log.d(TAG, "navigation session running")
        if (driverStartedNavigation) {
            showNavigationBubbleShell()
            positionActiveTopOverlays()
            applyMapViewportPadding()
        }
        updateNavigationStatus()
    }

    @Deprecated("Use OnBackInvokedDispatcher in new code")
    override fun onBackPressed() {
        Log.d(TAG, "back pressed")
        if (failureCode != null) {
            finishOnce(hashMapOf(
                "status" to "error",
                "code" to failureCode!!.name,
                "message" to (failureMessage ?: "Navigation failed"),
            ))
            return
        }
        Log.d(TAG, "preparation cancel source: back gesture")
        navigationView?.stopNavigation()
        removeProgressListenerIfNeeded("back gesture")
        finishOnce(hashMapOf("status" to "cancelled", "code" to "CANCELLED"))
    }

    override fun onDestroy() {
        Log.d(TAG, "onDestroy")
        destroyed = true
        styleTimeoutRunnable?.let(mainHandler::removeCallbacks)
        startupTimeoutRunnable?.let(mainHandler::removeCallbacks)
        if (routeRequestCancelledByUser) {
            routeClient.cancel()
            routeFuture?.cancel(true)
        } else {
            Log.d(TAG, "lifecycle/configuration change: route request retained")
        }
        navigationView?.stopNavigation()
        removeProgressListenerIfNeeded("activity destroyed")
        speechPlayer?.onDestroy()
        speechPlayer = null
        if (navigationViewCreated) navigationView?.onDestroy()
        navigationViewCreated = false
        if (routeRequestCancelledByUser) executor.shutdownNow()
        super.onDestroy()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        Log.d(TAG, "saving route and stop details for configuration change")
        pendingRoute?.let { outState.putString(STATE_ROUTE_JSON, it.toJson()) }
        outState.putString(STATE_ROUTE_KEY, routeKey)
        outState.putString(STATE_STOP_ID, stopId)
        outState.putDouble(STATE_ORIGIN_LAT, originLat)
        outState.putDouble(STATE_ORIGIN_LON, originLon)
        outState.putDouble("wkmc.originSpeedMps", originSpeedMps)
        outState.putDouble(STATE_DEST_LAT, destLat)
        outState.putDouble(STATE_DEST_LON, destLon)
        outState.putString(STATE_STYLE_URL, styleUrl)
        outState.putString(STATE_ROUTING_BASE_URL, routingBaseUrl)
        super.onSaveInstanceState(outState)
    }
}