package com.example.ddf_app.navigation

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.UnknownHostException
import java.net.SocketTimeoutException
import java.util.concurrent.ConcurrentHashMap
import android.util.Log
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.maplibre.navigation.core.models.DirectionsRoute
import org.maplibre.navigation.core.models.RouteOptions
import org.maplibre.spatialk.geojson.Position

enum class ValhallaRouteErrorCode {
    NETWORK,
    SERVER,
    PARSE,
    NO_ROUTE,
    PERMISSION,
    CANCELLED,
    NOT_READY,
    TIMEOUT,
}

class ValhallaRouteException(
    val code: ValhallaRouteErrorCode,
    override val message: String,
    cause: Throwable? = null,
) : IOException(message, cause)

data class ValhallaRouteRequest(
    val originLat: Double,
    val originLon: Double,
    val destinationLat: Double,
    val destinationLon: Double,
    val profile: String = "truck",
    val language: String = "en-GB",
) {
    fun toJson(): String = buildJsonObject {
        put("locations", buildJsonArray {
            add(buildJsonObject { put("lat", originLat); put("lon", originLon) })
            add(buildJsonObject { put("lat", destinationLat); put("lon", destinationLon) })
        })
        put("costing", profile)
        put("format", "osrm")
        put("banner_instructions", true)
        put("voice_instructions", true)
        put("directions_options", buildJsonObject {
            put("units", "kilometers")
            put("language", language)
        })
    }.toString()
}

data class ParsedValhallaRoute(
    val response: Any,
    val route: DirectionsRoute,
)

private data class RouteCacheKey(
    val originLat: Double,
    val originLon: Double,
    val destinationLat: Double,
    val destinationLon: Double,
    val profile: String,
)

private data class CachedRoute(val route: ParsedValhallaRoute, val expiresAtMs: Long)

class ValhallaRouteParser {
    fun parse(
        responseBody: String,
        request: ValhallaRouteRequest,
        baseUrl: String,
    ): ParsedValhallaRoute {
        try {
            val json = Json.parseToJsonElement(responseBody).jsonObject
            val routes = json["routes"]?.jsonArray
            if (routes == null) {
                throw ValhallaRouteException(
                    ValhallaRouteErrorCode.NO_ROUTE,
                    "Valhalla response did not contain routes",
                )
            }
            if (routes.isEmpty()) {
                throw ValhallaRouteException(
                    ValhallaRouteErrorCode.NO_ROUTE,
                    "Valhalla returned no routes",
                )
            }
            requireInstructionFields(json)
            val responseModel = org.maplibre.navigation.core.models.DirectionsResponse
                .fromJson(responseBody)
            val route = responseModel.routes.firstOrNull()
                ?: throw ValhallaRouteException(
                    ValhallaRouteErrorCode.NO_ROUTE,
                    "MapLibre returned no routes",
                )
            val routeOptions = RouteOptions(
                baseUrl = baseUrl,
                profile = request.profile,
                user = "valhalla",
                accessToken = "valhalla",
                voiceInstructions = true,
                bannerInstructions = true,
                language = request.language,
                coordinates = listOf(
                    Position(request.originLon, request.originLat),
                    Position(request.destinationLon, request.destinationLat),
                ),
                requestUuid = "wastekmc-${System.nanoTime()}",
            )
            return ParsedValhallaRoute(
                response = responseModel,
                route = route.copy(routeOptions = routeOptions),
            )
        } catch (error: ValhallaRouteException) {
            throw error
        } catch (error: Exception) {
            throw ValhallaRouteException(
                ValhallaRouteErrorCode.PARSE,
                "Unable to parse Valhalla route: ${error.message ?: "invalid response"}",
                error,
            )
        }
    }

    private fun requireInstructionFields(json: JsonObject) {
        val routes = json["routes"]?.jsonArray ?: return
        for (route in routes) {
            val legs = route.jsonObject["legs"]?.jsonArray ?: continue
            for (leg in legs) {
                val steps = leg.jsonObject["steps"]?.jsonArray ?: continue
                for (step in steps) {
                    val stepObject = step.jsonObject
                    if (stepObject["bannerInstructions"] == null ||
                        stepObject["voiceInstructions"] == null
                    ) {
                        throw ValhallaRouteException(
                            ValhallaRouteErrorCode.PARSE,
                            "Valhalla step is missing bannerInstructions or voiceInstructions",
                        )
                    }
                }
            }
        }
    }
}

class ValhallaRouteClient(
    private val cacheTtlMs: Long = 60_000,
    private val parser: ValhallaRouteParser = ValhallaRouteParser(),
) {
    companion object {
        private const val TAG = "WKMC_NAV"
        private const val TIMEOUT_MS = 10_000
    }

    private val cache = ConcurrentHashMap<RouteCacheKey, CachedRoute>()
    @Volatile
    private var activeConnection: HttpURLConnection? = null

    fun cancel() {
        Log.d(TAG, "cancelling active route request")
        activeConnection?.disconnect()
    }

    fun fetch(
        baseUrl: String,
        request: ValhallaRouteRequest,
    ): ParsedValhallaRoute {
        Log.d(TAG, "route request started: ${baseUrl.trimEnd('/')}/route")
        val key = RouteCacheKey(
            request.originLat,
            request.originLon,
            request.destinationLat,
            request.destinationLon,
            request.profile,
        )
        val now = System.currentTimeMillis()
        cache[key]?.takeIf { it.expiresAtMs > now }?.let { return it.route }

        val routeUrl = baseUrl.trimEnd('/') + "/route"
        val connection = try {
            URL(routeUrl).openConnection() as HttpURLConnection
        } catch (error: UnknownHostException) {
            val message = "Unable to resolve routing host '${URL(routeUrl).host}': ${error.message}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } catch (error: Exception) {
            val message = "Unable to connect to routing URL '$routeUrl': ${error.message}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(
                ValhallaRouteErrorCode.NETWORK,
                message,
                error,
            )
        }
        activeConnection = connection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = TIMEOUT_MS
            connection.readTimeout = TIMEOUT_MS
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(request.toJson().toByteArray(Charsets.UTF_8)) }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (status !in 200..299) {
                val message = "Routing server '$routeUrl' returned HTTP $status: $body"
                Log.e(TAG, message)
                throw ValhallaRouteException(
                    ValhallaRouteErrorCode.SERVER,
                    message,
                )
            }
            Log.d(TAG, "route response received: HTTP $status from $routeUrl")
            val parsed = parser.parse(body, request, baseUrl.trimEnd('/'))
            cache[key] = CachedRoute(parsed, now + cacheTtlMs)
            Log.d(TAG, "route response parsed successfully")
            return parsed
        } catch (error: ValhallaRouteException) {
            throw error
        } catch (error: UnknownHostException) {
            val message = "Unable to resolve routing host '${URL(routeUrl).host}': ${error.message}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } catch (error: SocketTimeoutException) {
            val message = "Routing request to '$routeUrl' timed out after ${TIMEOUT_MS / 1000} seconds"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(ValhallaRouteErrorCode.NETWORK, message, error)
        } catch (error: Exception) {
            val message = "Routing request to '$routeUrl' failed: ${error.message ?: "network error"}"
            Log.e(TAG, message, error)
            throw ValhallaRouteException(
                ValhallaRouteErrorCode.NETWORK,
                message,
                error,
            )
        } finally {
            connection.disconnect()
            if (activeConnection === connection) {
                activeConnection = null
            }
        }
    }
}
