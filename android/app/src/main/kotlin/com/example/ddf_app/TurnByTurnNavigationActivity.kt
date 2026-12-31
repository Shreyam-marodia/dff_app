package com.example.ddf_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.Button
import android.widget.ScrollView
import android.widget.TextView
import android.widget.ProgressBar
import android.speech.tts.TextToSpeech
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import org.maplibre.navigation.android.navigation.ui.v5.NavigationView
import org.maplibre.navigation.android.navigation.ui.v5.NavigationViewOptions
import org.maplibre.navigation.android.navigation.ui.v5.OnNavigationReadyCallback
import org.maplibre.navigation.android.navigation.ui.v5.listeners.NavigationListener
import org.maplibre.navigation.android.navigation.ui.v5.voice.SpeechAnnouncement
import org.maplibre.navigation.android.navigation.ui.v5.voice.SpeechPlayer
import org.maplibre.android.MapLibre
import org.maplibre.navigation.core.navigation.MapLibreNavigationOptions
import org.maplibre.navigation.core.routeprogress.ProgressChangeListener
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.expressions.Expression
import com.example.ddf_app.navigation.NavigationCameraMath
import com.example.ddf_app.navigation.NavigationCardFormatter
import com.example.ddf_app.navigation.NavigationPhase
import com.example.ddf_app.navigation.NavigationPhaseMachine
import com.example.ddf_app.navigation.NavigationSessionState
import org.maplibre.navigation.location.gms.GoogleLocationEngine
import com.example.ddf_app.navigation.ValhallaRouteClient
import com.example.ddf_app.navigation.ValhallaRouteErrorCode
import com.example.ddf_app.navigation.ValhallaRouteException
import com.example.ddf_app.navigation.ValhallaRouteRequest
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.net.URL
import java.security.MessageDigest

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
        private const val STATE_ORIGIN_LON = "wkmc.originLon"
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
    private var statusText: TextView? = null
    private var routeCard: TextView? = null
    private var preparingProgress: ProgressBar? = null
    private var controlPanel: LinearLayout? = null
    private var preparationTitle: TextView? = null
    private var etaValue: TextView? = null
    private var distanceValue: TextView? = null
    private var speedValue: TextView? = null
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
        val root = FrameLayout(this)
        navigationRoot = root
        val view = navigationView ?: (layoutInflater.inflate(R.layout.wkmc_navigation_view, root, false) as NavigationView).also {
            navigationView = it
        }
        view.onCreate(savedInstanceState)
        navigationViewCreated = true
        Log.d(TAG, "calling NavigationView.onCreate")
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        val attribution = TextView(this).apply {
            text = "© OpenFreeMap contributors"
            setTextColor(Color.DKGRAY)
            setBackgroundColor(Color.WHITE)
            setPadding(12, 6, 12, 6)
            textSize = 11f
        }
        val attributionParams = FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.START)
        attributionParams.setMargins(12, 0, 0, 12)
        root.addView(attribution, attributionParams)
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            bottomSystemInset = bars.bottom
            root.setPadding(root.paddingLeft, bars.top, root.paddingRight, root.paddingBottom)
            controlPanel?.setPadding(controlPanel?.paddingLeft ?: 0, controlPanel?.paddingTop ?: 0,
                controlPanel?.paddingRight ?: 0, bars.bottom + (controlPanel?.paddingBottom ?: 0))
            Log.d(TAG, "applied system bar insets: top=${bars.top}, bottom=${bars.bottom}")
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
        statusText = TextView(this).apply {
            text = "Preparing route"
            textSize = 16f
            setTextColor(Color.DKGRAY)
            setPadding(20, 14, 20, 14)
        }
        preparationTitle = TextView(this).apply {
            text = "Preparing navigation…"
            textSize = 24f
            setTextColor(Color.BLACK)
            setPadding(20, 14, 20, 14)
        }
        preparingProgress = ProgressBar(this)
        routeCard = TextView(this).apply {
            setTextColor(Color.DKGRAY)
            setPadding(20, 14, 20, 14)
        }
        val bubbleRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            addView(bubble("--", "ETA").also { etaValue = it })
            addView(bubble("--", "Distance").also { distanceValue = it })
            addView(bubble("--", "Speed").also { speedValue = it })
        }
        bubbleRow.tag = "navigation_bubbles"
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.WHITE)
            setPadding(32, 32, 32, bottomSystemInset + 32)
            addView(preparationTitle)
            addView(statusText)
            addView(preparingProgress)
            addView(routeCard)
            addView(bubbleRow)
            addView(Button(context).apply {
                tag = "start_navigation"
                text = "Start"
                isEnabled = false
                setOnClickListener {
                    Log.d(TAG, "Start tapped: revealing prepared navigation view")
                    driverStartedNavigation = true
                    speechPlayer?.setMuted(false)
                    navigationStarted = true
                    showNavigationBubbleShell()
                    updateNavigationStatus()
                    Log.d(TAG, "Start calls: speechPlayer.setMuted(false), showNavigationBubbleShell(), updateNavigationStatus()")
                }
            })
            addView(Button(context).apply {
                tag = "cancel"
                text = "Cancel"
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
            })
        }
        controlPanel = panel
        root.addView(panel, FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
        updateNavigationStatus()
    }

    private fun bubble(value: String, label: String): TextView = TextView(this).apply {
        text = "$value\n$label"
        textSize = 14f
        gravity = Gravity.CENTER
        setTextColor(Color.BLACK)
        background = GradientDrawable().apply {
            setColor(Color.WHITE)
            cornerRadius = 28f
            setStroke(1, Color.LTGRAY)
        }
        setPadding(18, 12, 18, 12)
        (layoutParams as? LinearLayout.LayoutParams)?.setMargins(4, 4, 4, 4)
    }

    private fun updateNavigationStatus() {
        val view = navigationView
        val drawnFeatureCount = if (previewSessionStarted && view != null) {
            runCatching { routeSourceFeatureCount(view) }.getOrDefault(0)
        } else {
            0
        }
        val status = when {
            failureCode != null -> failureMessage ?: "Navigation failed"
            pendingRoute == null || routeLoading -> "Preparing route"
            !styleLoaded -> "Loading map"
            !previewSessionStarted -> "Preparing navigation…"
            drawnFeatureCount == 0 -> "Preparing navigation…"
            !driverStartedNavigation -> "Ready"
            else -> "Navigating"
        }
        val stage = when {
            failureCode != null -> "error"
            pendingRoute == null || routeLoading -> "route not yet parsed"
            !styleLoaded -> "style not yet loaded"
            !previewSessionStarted -> "session not yet started"
            drawnFeatureCount == 0 -> "route not yet drawn"
            else -> "ready"
        }
        statusText?.text = if (status == "Ready" || status == "Navigating") status else "$status · $stage"
        routeCard?.text = pendingRoute?.let {
            "Total route: ${NavigationCardFormatter.distanceKm(it.distance)}\n" +
                "Duration: ${NavigationCardFormatter.durationMinutes(it.duration)}"
        } ?: "Route details will appear here"
        controlPanel?.findViewWithTag<Button>("start_navigation")?.apply {
            isEnabled = drawnFeatureCount > 0 && !driverStartedNavigation
            visibility = if (drawnFeatureCount > 0 && !driverStartedNavigation) View.VISIBLE else View.GONE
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
        } catch (error: Exception) {
            removeProgressListenerIfNeeded("start failure")
            Log.e(TAG, "navigation start exception: ${error.message}", error)
            finishWithError(ValhallaRouteErrorCode.NOT_READY, error.message ?: "Navigation start failed")
        }
    }

    private fun showNavigationBubbleShell() {
        statusText?.text = "Navigating"
        etaValue?.text = "--\nETA"
        distanceValue?.text = "--\nDistance"
        speedValue?.text = "--\nSpeed"
        preparingProgress?.visibility = View.GONE
        routeCard?.visibility = View.GONE
        controlPanel?.findViewWithTag<View>("navigation_bubbles")?.visibility = View.VISIBLE
        controlPanel?.findViewWithTag<Button>("cancel")?.apply {
            text = "End"
            visibility = View.VISIBLE
        }
        controlPanel?.let { panel ->
            panel.gravity = Gravity.BOTTOM
            panel.setPadding(24, 16, 24, bottomSystemInset + 16)
            val params = panel.layoutParams as? FrameLayout.LayoutParams
            params?.apply {
                width = -1
                height = -2
                gravity = Gravity.BOTTOM
                setMargins(16, 0, 16, 24)
                panel.layoutParams = this
            }
        }
    }

    private fun updateProgressCard(speedMps: Double, distanceMeters: Double, durationSeconds: Double) {
        showNavigationBubbleShell()
        etaValue?.text = "${NavigationCardFormatter.etaClock(System.currentTimeMillis(), durationSeconds)}\nETA"
        distanceValue?.text = "${NavigationCardFormatter.distanceKm(distanceMeters)}\nDistance"
        speedValue?.text = if (speedMps.isNaN()) "--\nSpeed" else "${NavigationCardFormatter.speedKmh(speedMps)}\nSpeed"
        routeCard?.text = "${NavigationCardFormatter.distanceKm(distanceMeters)} remaining\n" +
            "ETA ${NavigationCardFormatter.etaClock(System.currentTimeMillis(), durationSeconds)}  • " +
            "${NavigationCardFormatter.durationMinutes(durationSeconds)}  • " +
            NavigationCardFormatter.speedKmh(speedMps)
        controlPanel?.let { panel ->
            panel.gravity = Gravity.BOTTOM
            panel.setPadding(24, 16, 24, bottomSystemInset + 16)
            preparingProgress?.visibility = View.GONE
            panel.findViewWithTag<Button>("cancel")?.apply {
                text = "End"
                visibility = View.VISIBLE
            }
            panel.findViewWithTag<View>("navigation_bubbles")?.visibility = View.VISIBLE
            routeCard?.visibility = View.GONE
            val params = panel.layoutParams as? FrameLayout.LayoutParams
            params?.apply {
                width = -1
                height = -2
                gravity = Gravity.BOTTOM
                setMargins(16, 0, 16, 24)
                panel.layoutParams = this
            }
        }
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
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32, 48, 32, 32)
            setBackgroundColor(Color.WHITE)
        }
        content.addView(TextView(this).apply {
            text = "Navigation failed"
            textSize = 24f
            setTextColor(Color.BLACK)
        })
        content.addView(TextView(this).apply {
            text = "[$code]\\n$message"
            textSize = 16f
            setTextColor(Color.DKGRAY)
            setPadding(0, 24, 0, 24)
        })
        content.addView(Button(this).apply {
            text = "Retry"
            setOnClickListener { retryNavigation() }
        })
        content.addView(Button(this).apply {
            text = "Back to app"
            setOnClickListener {
                finishOnce(hashMapOf(
                    "status" to "error",
                    "code" to (failureCode ?: ValhallaRouteErrorCode.NETWORK).name,
                    "message" to (failureMessage ?: "Navigation failed"),
                ))
            }
        })
        setContentView(ScrollView(this).apply { addView(content) })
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
        speechPlayer?.setMuted(true)
        styleLoaded = false
        styleTimeoutRunnable?.let(mainHandler::removeCallbacks)
        scheduleStartupTimeout()
        navigationRoot?.let {
            setContentView(it)
            ViewCompat.requestApplyInsets(it)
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
        if (driverStartedNavigation) showNavigationBubbleShell()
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
