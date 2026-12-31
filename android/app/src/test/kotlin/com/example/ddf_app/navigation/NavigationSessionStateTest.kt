package com.example.ddf_app.navigation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import com.google.gson.JsonArray
import com.google.gson.JsonPrimitive

class NavigationSessionStateTest {
    @Test fun safeLayerPropertyHandlesNumbersNullArraysAndStrings() {
        assertEquals("1.5", NavigationSessionState.safeLayerProperty(JsonPrimitive(1.5)))
        assertEquals("null", NavigationSessionState.safeLayerProperty(null))
        assertEquals("[1,2]", NavigationSessionState.safeLayerProperty(JsonArray().apply {
            add(1)
            add(2)
        }))
        assertEquals("[\"interpolate\",[\"linear\"],[\"zoom\"],0,1,10,2]", NavigationSessionState.safeLayerProperty(JsonArray().apply {
            add("interpolate")
            add(JsonArray().apply { add("linear") })
            add(JsonArray().apply { add("zoom") })
            add(0)
            add(1)
            add(10)
            add(2)
        }))
        assertEquals("visible", NavigationSessionState.safeLayerProperty(JsonPrimitive("visible")))
    }

    @Test fun sessionSummaryUsesDecodedRoutePointCount() {
        val encoded = "????????????"
        assertEquals(6, NavigationSessionState.encodedPolylinePointCount(encoded))
    }

    @Test fun routeIsReappliedAfterStyleReloadWhenBothArePresent() {
        assertTrue(NavigationSessionState.shouldReapplyRouteAfterStyleLoad(true, true))
        assertFalse(NavigationSessionState.shouldReapplyRouteAfterStyleLoad(false, true))
        assertFalse(NavigationSessionState.shouldReapplyRouteAfterStyleLoad(true, false))
    }

    @Test fun configurationChangeDoesNotCancelButCancelTapDoes() {
        assertFalse(NavigationSessionState.shouldCancelRouteRequest(true, false))
        assertFalse(NavigationSessionState.shouldCancelRouteRequest(true, true))
        assertTrue(NavigationSessionState.shouldCancelRouteRequest(false, true))
        assertFalse(NavigationSessionState.shouldCancelRouteRequest(false, false))
    }

    @Test fun routeCallOrderRequiresSessionRouteBeforeLibraryCall() {
        assertEquals(
            listOf("session route set", "library route call", "startNavigation"),
            NavigationSessionState.routeCallOrder(),
        )
        assertFalse(NavigationSessionState.canLogRouteLineAdded(false, 6))
        assertFalse(NavigationSessionState.canLogRouteLineAdded(true, 0))
        assertTrue(NavigationSessionState.canLogRouteLineAdded(true, 1))
    }
}
