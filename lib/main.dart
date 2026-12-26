import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import 'database_helper.dart';
import 'ble_service.dart';
import 'ble_state_store.dart';
import 'sync_engine.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Load Cell Logger',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final SyncEngine _syncEngine = SyncEngine();
  final WasteKmcBleClient _bleClient = WasteKmcBleClient(
    stateStore: DatabaseBleStateStore(),
  );

  BluetoothDevice? _connectedDevice;
  bool _isConnecting = false;
  bool _isScanning = false;
  List<ScanResult> _scanResults = [];
  StreamSubscription<List<ScanResult>>? _scanSub;

  List<Map<String, dynamic>> _logs = [];
  bool _isLoadingLogs = true;

  List<ConnectivityResult> _connectivity = [];
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  @override
  void initState() {
    super.initState();
    _syncEngine.startListening();
    _syncEngine.pendingCount.addListener(_onSyncStateChanged);
    _syncEngine.isSyncing.addListener(_onSyncStateChanged);
    _refreshLogs();
    _bleClient.isConnected.addListener(_onBleStateChanged);
    _bleClient.snapshot.addListener(_onBleStateChanged);

    Connectivity().checkConnectivity().then((r) {
      if (mounted) setState(() => _connectivity = r);
    });
    _connectivitySub = Connectivity().onConnectivityChanged.listen((r) {
      if (mounted) setState(() => _connectivity = r);
    });
  }

  void _onSyncStateChanged() {
    if (mounted) {
      setState(() {});
      _refreshLogs();
    }
  }

  void _onBleStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshLogs() async {
    final logs = await DatabaseHelper.instance.getAllLogs();
    if (mounted) {
      setState(() {
        _logs = logs;
        _isLoadingLogs = false;
      });
    }
  }

  bool get _isOnline =>
      _connectivity.contains(ConnectivityResult.mobile) ||
      _connectivity.contains(ConnectivityResult.wifi);

  Future<void> _startScan() async {
    setState(() {
      _scanResults = [];
      _isScanning = true;
    });
    _scanSub?.cancel();
    _scanSub = scanForDevices().listen((results) {
      if (mounted) setState(() => _scanResults = results);
    });
    await Future.delayed(const Duration(seconds: 6));
    if (mounted) setState(() => _isScanning = false);
  }

  Future<void> _connect(BluetoothDevice device) async {
    setState(() => _isConnecting = true);
    try {
      await stopScan();
      await _bleClient.connect(device);
      if (mounted) {
        setState(() => _connectedDevice = device);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Connected to ${device.platformName.isEmpty ? device.remoteId.toString() : device.platformName}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Connection failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _connectivitySub?.cancel();
    _syncEngine.pendingCount.removeListener(_onSyncStateChanged);
    _syncEngine.isSyncing.removeListener(_onSyncStateChanged);
    _bleClient.isConnected.removeListener(_onBleStateChanged);
    _bleClient.snapshot.removeListener(_onBleStateChanged);
    unawaited(_bleClient.dispose());
    _syncEngine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Load Cell Logger'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: _syncEngine.isSyncing,
            builder: (context, syncing, _) => IconButton(
              icon: syncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.sync),
              tooltip: 'Sync now',
              onPressed: syncing ? null : () => _syncEngine.syncNow(),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _refreshLogs();
          await _syncEngine.refreshPendingCount();
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildStatusCard(),
            const SizedBox(height: 16),
            _buildScanCard(),
            const SizedBox(height: 16),
            Text('Recent Logs', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _buildLogsList(),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard() {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: _statusTile(
                icon: _isOnline ? Icons.wifi : Icons.wifi_off,
                color: _isOnline ? Colors.green : Colors.red,
                label: _isOnline ? 'Online' : 'Offline',
              ),
            ),
            Expanded(
              child: _statusTile(
                icon: _connectedDevice != null
                    ? Icons.bluetooth_connected
                    : Icons.bluetooth_disabled,
                color: _bleClient.isConnected.value ? Colors.blue : Colors.grey,
                label: _bleClient.isConnected.value
                    ? 'WasteKMC connected'
                    : 'WasteKMC disconnected',
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: _syncEngine.pendingCount,
                builder: (context, count, _) => _statusTile(
                  icon: Icons.pending_actions,
                  color: count == 0 ? Colors.green : Colors.orange,
                  label: '$count pending',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusTile({
    required IconData icon,
    required Color color,
    required String label,
  }) {
    return Column(
      children: [
        Icon(icon, color: color),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 12),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildScanCard() {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'WasteKMC trucks',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _isScanning ? null : _startScan,
                  icon: _isScanning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search),
                  label: Text(_isScanning ? 'Scanning...' : 'Scan'),
                ),
              ],
            ),
            if (_scanResults.isNotEmpty) ...[
              const SizedBox(height: 8),
              ..._scanResults.map(
                (r) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(WasteKmcBleClient.displayName(r)),
                  subtitle: Text('RSSI: ${r.rssi}'),
                  trailing: _isConnecting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _connect(r.device),
                          child: const Text('Connect'),
                        ),
                ),
              ),
            ] else if (!_isScanning) ...[
              const SizedBox(height: 8),
              const Text(
                'No devices found yet. Tap Scan.',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLogsList() {
    if (_isLoadingLogs) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_logs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('No logs yet. Connect a scale to start recording.'),
        ),
      );
    }
    return Column(
      children: _logs.map((log) {
        final synced = log['is_synced'] == 1;
        return Card(
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            leading: Icon(
              synced ? Icons.cloud_done : Icons.cloud_off,
              color: synced ? Colors.green : Colors.orange,
            ),
            title: Text('${log['weight']} kg'),
            subtitle: Text('${log['lat']}, ${log['lng']}\n${log['timestamp']}'),
            isThreeLine: true,
          ),
        );
      }).toList(),
    );
  }
}
