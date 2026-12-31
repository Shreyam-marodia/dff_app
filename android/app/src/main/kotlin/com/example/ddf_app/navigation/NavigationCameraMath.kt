package com.example.ddf_app.navigation

import kotlin.math.cos
import kotlin.math.log2

object NavigationCameraMath {
    fun lookaheadMeters(speedMps: Double?): Double {
        val speed = if (speedMps == null || speedMps < 0.8333333333) 10.0 / 3.6 else speedMps
        return (speed * 45.0).coerceIn(300.0, 2000.0)
    }

    fun zoom(latitude: Double, viewHeightDp: Double, lookaheadMeters: Double): Double {
        val raw = log2(78271.52 * cos(Math.toRadians(latitude)) * 0.6 * viewHeightDp / lookaheadMeters)
        return raw.coerceIn(14.0, 18.0)
    }

    fun smoothZoom(previous: Double?, next: Double): Double =
        if (previous == null) next else next.coerceIn(previous - 0.5, previous + 0.5)
}
