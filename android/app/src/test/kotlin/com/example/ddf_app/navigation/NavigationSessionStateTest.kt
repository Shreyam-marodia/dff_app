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
}
