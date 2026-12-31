package com.example.ddf_app.navigation

import org.junit.Assert.assertEquals
import org.junit.Test

class NavigationPhaseMachineTest {
    @Test fun transitionsPreparingToReadyToNavigating() {
        assertEquals(
            NavigationPhase.PREPARING,
            NavigationPhaseMachine.phase(false, false, false, false, false),
        )
        assertEquals(
            NavigationPhase.READY,
            NavigationPhaseMachine.phase(true, true, true, false, false),
        )
        assertEquals(
            NavigationPhase.NAVIGATING,
            NavigationPhaseMachine.phase(true, true, true, true, false),
        )
    }

    @Test fun failureTakesPrecedenceAndCanBeRetried() {
        assertEquals(
            NavigationPhase.FAILED,
            NavigationPhaseMachine.phase(true, true, true, false, true),
        )
        assertEquals(
            NavigationPhase.READY,
            NavigationPhaseMachine.phase(true, true, true, false, false),
        )
    }
}
