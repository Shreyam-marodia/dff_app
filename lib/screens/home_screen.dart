import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../stop_list.dart';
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
    final colors = Theme.of(context).colorScheme;
    final titles = ['Today’s route', 'Reading queue'];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          titles[_index],
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_index == 0)
            IconButton(
              tooltip: 'Refresh route',
              icon: const Icon(Icons.refresh),
              onPressed: () =>
                  widget.controller.stopListSync.refresh().catchError((_) {}),
            ),
          ValueListenableBuilder<bool>(
            valueListenable: widget.controller.bleClient.isConnected,
            builder: (context, connected, _) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ActionChip(
                avatar: Icon(
                  connected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                  size: 16,
                  color: connected
                      ? colors.onPrimaryContainer
                      : colors.onErrorContainer,
                ),
                label: Text(
                  connected ? 'BLE' : 'Connect',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: connected
                        ? colors.onPrimaryContainer
                        : colors.onErrorContainer,
                  ),
                ),
                backgroundColor: connected
                    ? colors.primaryContainer
                    : colors.errorContainer,
                side: BorderSide.none,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        BleConnectionScreen(controller: widget.controller),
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
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: widget.controller.httpQueueSync.pendingCount,
        builder: (context, pending, _) => ValueListenableBuilder<int>(
          valueListenable: widget.controller.httpQueueSync.rejectedCount,
          builder: (context, rejected, _) {
            final badgeTotal = pending + rejected;
            return NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.map_outlined),
                  selectedIcon: Icon(Icons.map),
                  label: 'Stops',
                ),
                NavigationDestination(
                  icon: Badge.count(
                    count: badgeTotal,
                    isLabelVisible: badgeTotal > 0,
                    backgroundColor: rejected > 0
                        ? colors.error
                        : colors.primary,
                    child: const Icon(Icons.cloud_upload_outlined),
                  ),
                  selectedIcon: Badge.count(
                    count: badgeTotal,
                    isLabelVisible: badgeTotal > 0,
                    backgroundColor: rejected > 0
                        ? colors.error
                        : colors.primary,
                    child: const Icon(Icons.cloud_upload),
                  ),
                  label: 'Queue',
                ),
              ],
            );
          },
        ),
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
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ValueListenableBuilder<StopListPayload?>(
          valueListenable: controller.stopListSync.latest,
          builder: (context, payload, _) {
            final stops = payload?.stops ?? const [];
            if (stops.isEmpty) return const SizedBox.shrink();
            final done = stops.where((s) => s.status == StopStatus.done).length;
            final pending = stops
                .where((s) => s.status == StopStatus.pending)
                .length;
            final missed = stops
                .where((s) => s.status == StopStatus.missed)
                .length;
            final ratio = stops.isEmpty ? 0.0 : done / stops.length;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Route progress', style: textTheme.titleMedium),
                        Text(
                          '$done of ${stops.length}',
                          style: textTheme.titleMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _StatPill(
                            label: 'Done',
                            value: '$done',
                            color: const Color(0xFF1B7A4B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatPill(
                            label: 'Pending',
                            value: '$pending',
                            color: const Color(0xFFC46A00),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatPill(
                            label: 'Missed',
                            value: '$missed',
                            color: colors.error,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ValueListenableBuilder<int>(
              valueListenable: controller.httpQueueSync.pendingCount,
              builder: (_, pending, __) => ValueListenableBuilder<int>(
                valueListenable: controller.httpQueueSync.rejectedCount,
                builder: (_, rejected, __) => ValueListenableBuilder<String?>(
                  valueListenable: controller.httpQueueSync.lastError,
                  builder: (_, lastError, __) => ValueListenableBuilder<bool>(
                    valueListenable: controller.httpQueueSync.isSyncing,
                    builder: (_, syncing, __) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Upload status', style: textTheme.titleMedium),
                        const SizedBox(height: 16),
                        if (pending == 0 &&
                            rejected == 0 &&
                            lastError == null) ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer.withValues(
                                alpha: 0.5,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.check_circle, color: colors.primary),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'All readings uploaded',
                                    style: TextStyle(
                                      color: colors.onPrimaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        _QueueRow(
                          icon: Icons.schedule,
                          label: 'Pending uploads',
                          value: '$pending',
                          color: const Color(0xFFC46A00),
                        ),
                        const SizedBox(height: 12),
                        _QueueRow(
                          icon: Icons.error_outline,
                          label: 'Rejected readings',
                          value: '$rejected',
                          color: colors.error,
                        ),
                        if (lastError != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.cloud_off,
                                  size: 18,
                                  color: colors.onErrorContainer,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    lastError,
                                    style: TextStyle(
                                      color: colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: syncing
                              ? null
                              : () async {
                                  try {
                                    await controller.httpQueueSync
                                        .syncPending();
                                  } catch (_) {
                                    // lastError banner displays sync failures.
                                  }
                                },
                          icon: syncing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.sync),
                          label: Text(syncing ? 'Syncing…' : 'Sync now'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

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
      Text(
        value,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}
