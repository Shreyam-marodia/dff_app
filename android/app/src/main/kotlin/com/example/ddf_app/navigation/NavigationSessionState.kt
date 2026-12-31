package com.example.ddf_app.navigation

import org.maplibre.navigation.core.models.DirectionsRoute

data class NavigationRouteSummary(
    val stepCount: Int,
    val pointCount: Int,
)

object NavigationSessionState {
    fun summary(route: DirectionsRoute): NavigationRouteSummary = NavigationRouteSummary(
        stepCount = route.legs.sumOf { it.steps.size },
        pointCount = encodedPolylinePointCount(route.geometry),
    )

    fun shouldReapplyRouteAfterStyleLoad(
        styleLoaded: Boolean,
        routePresent: Boolean,
    ): Boolean = styleLoaded && routePresent

    fun shouldCancelRouteRequest(
        configurationChange: Boolean,
        userCancelled: Boolean,
    ): Boolean = !configurationChange && userCancelled

    fun encodedPolylinePointCount(encoded: String): Int {
        var index = 0
        var points = 0
        while (index < encoded.length) {
            repeat(2) {
                var byte: Int
                do {
                    if (index >= encoded.length) return points
                    byte = encoded[index++].code - 63
                } while (byte >= 0x20)
            }
            points++
        }
        return points
    }
}
