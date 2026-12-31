package com.example.ddf_app.navigation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NavigationCameraMathTest {
    @Test fun lookaheadUsesFallbackAndClamp() {
        assertEquals(300.0, NavigationCameraMath.lookaheadMeters(3.0 / 3.6), 0.01)
        assertEquals(300.0, NavigationCameraMath.lookaheadMeters(10.0 / 3.6), 0.01)
        assertEquals(625.0, NavigationCameraMath.lookaheadMeters(50.0 / 3.6), 0.01)
        assertEquals(1250.0, NavigationCameraMath.lookaheadMeters(100.0 / 3.6), 0.01)
        assertEquals(2000.0, NavigationCameraMath.lookaheadMeters(200.0 / 3.6), 0.01)
    }

    @Test fun zoomFormulaAndClampAtKolkata() {
        val latitude = 22.5726
        assertEquals(16.8, NavigationCameraMath.zoom(latitude, 800.0, 300.0), 0.2)
        assertEquals(15.8, NavigationCameraMath.zoom(latitude, 800.0, 625.0), 0.2)
        assertEquals(14.8, NavigationCameraMath.zoom(latitude, 800.0, 1250.0), 0.2)
        assertEquals(14.1, NavigationCameraMath.zoom(latitude, 800.0, 2000.0), 0.2)
        assertTrue(NavigationCameraMath.zoom(latitude, 800.0, 1.0) <= 18.0)
    }

    @Test fun smoothZoomLimitsEachUpdate() {
        assertEquals(15.5, NavigationCameraMath.smoothZoom(15.0, 18.0), 0.01)
        assertEquals(14.5, NavigationCameraMath.smoothZoom(15.0, 12.0), 0.01)
    }
}
