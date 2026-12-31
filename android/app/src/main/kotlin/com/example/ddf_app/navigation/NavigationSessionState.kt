package com.example.ddf_app.navigation

import com.google.gson.JsonElement
import com.google.gson.JsonNull
import com.google.gson.JsonPrimitive
import org.maplibre.navigation.core.models.DirectionsRoute

data class NavigationRouteSummary(
    val stepCount: Int,
    val pointCount: Int,
)

object NavigationSessionState {
    fun safeLayerProperty(value: Any?): String = when (value) {
        null -> "null"
        is JsonNull -> "null"
        is JsonPrimitive -> if (value.isString) value.asString else value.toString()
        is JsonElement -> value.toString()
        is Number, is Boolean, is String -> value.toString()
        else -> value.toString()
    }

    fun routeCallOrder(): List<String> = listOf(
        "session route set",
        "library route call",
        "startNavigation",
    )

    fun canLogRouteLineAdded(libraryRouteCallCompleted: Boolean, featureCount: Int): Boolean =
        libraryRouteCallCompleted && featureCount > 0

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
