package com.example.ddf_app.navigation

import java.io.BufferedReader
import java.io.InputStreamReader
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ValhallaRouteClientTest {
    private val request = ValhallaRouteRequest(
        originLat = 22.5726,
        originLon = 88.3639,
        destinationLat = 22.5740,
        destinationLon = 88.3650,
    )

    @Test
    fun fixtureParsesCamelCaseInstructionsAndAddsRouteOptions() {
        val fixture = fixture()
        val parsed = ValhallaRouteParser().parse(fixture, request, "https://routing.example")

        assertNotNull(parsed.route)
        assertEquals("truck", parsed.route.routeOptions?.profile)
        assertTrue(Json.parseToJsonElement(fixture).jsonObject["routes"] != null)
    }

    @Test
    fun navigationRouteSummaryMatchesDecodedLegStepAndGeometryCounts() {
        val route = ValhallaRouteParser().parse(fixture(), request, "https://routing.example").route
        val summary = NavigationSessionState.summary(route)

        assertEquals(route.legs.sumOf { it.steps.size }, summary.stepCount)
        assertEquals(NavigationSessionState.encodedPolylinePointCount(route.geometry), summary.pointCount)
        assertTrue(route.legs.flatMap { it.steps }.all { it.geometry.isNotBlank() })
        assertTrue(route.legs.flatMap { it.steps }.all { it.maneuver != null })
    }

    @Test
    fun requestContainsTruckFormatLanguageAndInstructionFlags() {
        val json = Json.parseToJsonElement(request.toJson()).jsonObject
        assertEquals("truck", json.getValue("costing").jsonPrimitive.content)
        assertEquals("osrm", json.getValue("format").jsonPrimitive.content)
        assertTrue(json.getValue("banner_instructions").jsonPrimitive.content.toBoolean())
        assertTrue(json.getValue("voice_instructions").jsonPrimitive.content.toBoolean())
        assertEquals(
            "en-GB",
            json.getValue("directions_options").jsonObject.getValue("language").jsonPrimitive.content,
        )
    }

    @Test
    fun parserFailsWhenBannerOrVoiceInstructionsAreMissing() {
        for (field in listOf("voiceInstructions", "bannerInstructions")) {
            val missingField = fixture().replaceFirst(
                "\"$field\"",
                "\"${field}Removed\"",
            )

            try {
                ValhallaRouteParser().parse(missingField, request, "https://routing.example")
                throw AssertionError("Expected missing $field to fail")
            } catch (error: ValhallaRouteException) {
                assertEquals(ValhallaRouteErrorCode.PARSE, error.code)
            }
        }
    }

    private fun fixture(): String = BufferedReader(
        InputStreamReader(
            requireNotNull(javaClass.getResourceAsStream("/route_sample.json")),
        ),
    ).use { it.readText() }
}
