package com.example.ddf_app.navigation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NavigationSessionStateTest {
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
