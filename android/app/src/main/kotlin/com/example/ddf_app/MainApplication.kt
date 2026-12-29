package com.example.ddf_app

import android.app.Application
import org.maplibre.android.MapLibre
import org.maplibre.android.WellKnownTileServer

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        MapLibre.getInstance(applicationContext, null, WellKnownTileServer.MapLibre)
    }
}
