package com.example.ddf_app.navigation

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

class NavigationCardFormatterTest {
    @Test fun formatsDistanceInKilometres() {
        assertEquals("12.3 km", NavigationCardFormatter.distanceKm(12_345.0))
    }

    @Test fun formatsDurationInMinutes() {
        assertEquals("4 min", NavigationCardFormatter.durationMinutes(181.0))
    }

    @Test fun formatsSpeedInKilometresPerHour() {
        assertEquals("18.0 km/h", NavigationCardFormatter.speedKmh(5.0))
    }

    @Test fun formatsEtaAsClockTime() {
        val start = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 12)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        assertEquals("12:05", NavigationCardFormatter.etaClock(start.timeInMillis, 5 * 60.0))
    }
}
