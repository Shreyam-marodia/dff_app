// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import 'api_client.dart';
import 'app_controller.dart';
import 'auth_store.dart';
import 'ble_service.dart';
import 'ble_state_store.dart';
import 'gps_service.dart';
import 'reading_queue.dart';
import 'screens/login_screen.dart';
import 'stop_list.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WasteKmcApp());
}

class WasteKmcApp extends StatefulWidget {
  const WasteKmcApp({super.key});

  @override
  State<WasteKmcApp> createState() => _WasteKmcAppState();
}

class _WasteKmcAppState extends State<WasteKmcApp> {
  late final WasteKmcAppController _controller;

  @override
  void initState() {
    super.initState();
    final apiClient = ApiClient();
    final authStore = SecureAuthStore();
    _controller = WasteKmcAppController(
      apiClient: apiClient,
      authStore: authStore,
      readingQueue: ReadingQueue(DatabaseReadingStore()),
      bleClient: WasteKmcBleClient(stateStore: DatabaseBleStateStore()),
      gpsService: GpsService(),
      stopListStore: DatabaseStopListStore(),
    );
    unawaited(_controller.start());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final light = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      useMaterial3: true,
    );
    final dark = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    );
    return MaterialApp(
      title: 'WasteKMC',
      theme: light,
      darkTheme: dark,
      themeMode: ThemeMode.system,
      home: LoginScreen(controller: _controller),
    );
  }
}
