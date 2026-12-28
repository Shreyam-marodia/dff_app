import 'package:flutter/material.dart';

import '../app_controller.dart';
import 'ble_connection_screen.dart';
import 'route_stop_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({required this.controller, super.key});

  final WasteKmcAppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final titles = ['Today’s route', 'Reading queue'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_index]),
        actions: [
          if (_index == 0)
            IconButton(
              tooltip: 'Refresh route',
              icon: const Icon(Icons.refresh),
              onPressed: () => widget.controller.stopListSync.refresh().catchError((_) {}),
            ),
          ValueListenableBuilder<bool>(
            valueListenable: widget.controller.bleClient.isConnected,
            builder: (context, connected, _) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: Icon(
                  connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
                  size: 18,
                ),
                label: Text(connected ? 'Connected' : 'Connect BLE'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BleConnectionScreen(
                      controller: widget.controller,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          RouteStopScreen(controller: widget.controller),
          _QueueOverview(controller: widget.controller),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Stops'),
          NavigationDestination(icon: Icon(Icons.cloud_upload_outlined), label: 'Queue'),
        ],
      ),
    );
  }
}

class _QueueOverview extends StatelessWidget {
  const _QueueOverview({required this.controller});

  final WasteKmcAppController controller;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Upload status', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                ValueListenableBuilder<int>(
                  valueListenable: controller.httpQueueSync.pendingCount,
                  builder: (_, value, __) => _QueueRow(
                    icon: Icons.schedule,
                    label: 'Pending uploads',
                    value: '$value',
                    color: colors.tertiary,
                  ),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<int>(
                  valueListenable: controller.httpQueueSync.rejectedCount,
                  builder: (_, value, __) => _QueueRow(
                    icon: Icons.error_outline,
                    label: 'Rejected readings',
                    value: '$value',
                    color: colors.error,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: controller.httpQueueSync.syncPending,
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.icon, required this.label, required this.value, required this.color});

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: color),
      const SizedBox(width: 12),
      Expanded(child: Text(label)),
      Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color)),
    ],
  );
}
