package com.example.ddf_app.navigation

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.ceil

object NavigationCardFormatter {
    fun distanceKm(meters: Double): String = "${meters / 1000.0 format 1} km"

    fun durationMinutes(seconds: Double): String = "${ceil(seconds / 60.0).toInt()} min"

    fun speedKmh(metersPerSecond: Double): String = "${metersPerSecond * 3.6 format 1} km/h"

    fun etaClock(nowMillis: Long, durationSeconds: Double): String =
        SimpleDateFormat("HH:mm", Locale.getDefault()).format(
            Date(nowMillis + (durationSeconds * 1000.0).toLong()),
        )

    private infix fun Double.format(decimals: Int): String =
        String.format(Locale.US, "%.${decimals}f", this)
}

enum class NavigationPhase { PREPARING, READY, NAVIGATING, FAILED }

object NavigationPhaseMachine {
    fun phase(
        routeParsed: Boolean,
        readinessReceived: Boolean,
        styleLoaded: Boolean,
        navigationStarted: Boolean,
        failed: Boolean,
    ): NavigationPhase = when {
        failed -> NavigationPhase.FAILED
        navigationStarted -> NavigationPhase.NAVIGATING
        routeParsed && readinessReceived && styleLoaded -> NavigationPhase.READY
        else -> NavigationPhase.PREPARING
    }
}
