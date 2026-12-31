// ignore_for_file: deprecated_member_use // DEBUG-CALIBRATE
// HOW TO REMOVE THIS DEBUG SCREEN // DEBUG-CALIBRATE
// 1. Delete lib/debug/calibration_debug_screen.dart and lib/debug/debug_flags.dart. // DEBUG-CALIBRATE
// 2. Delete the entry point marked with the comment DEBUG-CALIBRATE (one button or menu item). // DEBUG-CALIBRATE
// 3. Delete every line marked DEBUG-CALIBRATE in the BLE layer (calibrate subscriptions, calibrate writes). // DEBUG-CALIBRATE
// 4. Delete the test file test/debug/calibration_debug_test.dart, if it exists. // DEBUG-CALIBRATE
// 5. Run: git grep -n DEBUG-CALIBRATE. It must return nothing. // DEBUG-CALIBRATE

import 'package:flutter/material.dart'; // DEBUG-CALIBRATE

import '../ble_decoders.dart'; // DEBUG-CALIBRATE
import '../ble_service.dart'; // DEBUG-CALIBRATE

class CalibrationDebugScreen extends StatefulWidget {
  // DEBUG-CALIBRATE
  const CalibrationDebugScreen({
    required this.client,
    super.key,
  }); // DEBUG-CALIBRATE

  final WasteKmcBleClient client; // DEBUG-CALIBRATE

  @override // DEBUG-CALIBRATE
  State<CalibrationDebugScreen> createState() => _CalibrationDebugScreenState(); // DEBUG-CALIBRATE
} // DEBUG-CALIBRATE

class _CalibrationDebugScreenState extends State<CalibrationDebugScreen> {
  // DEBUG-CALIBRATE
  final _massController = TextEditingController(); // DEBUG-CALIBRATE
  String? _error; // DEBUG-CALIBRATE

  @override // DEBUG-CALIBRATE
  void initState() {
    // DEBUG-CALIBRATE
    super.initState(); // DEBUG-CALIBRATE
    widget.client.openCalibrationDebug().catchError((error) {
      _error = error.toString();
    }); // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  @override // DEBUG-CALIBRATE
  void dispose() {
    // DEBUG-CALIBRATE
    widget.client.closeCalibrationDebug(); // DEBUG-CALIBRATE
    _massController.dispose(); // DEBUG-CALIBRATE
    super.dispose(); // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  int? get _mass {
    // DEBUG-CALIBRATE
    final value = int.tryParse(_massController.text.trim()); // DEBUG-CALIBRATE
    return value != null && value > 0 ? value : null; // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  Future<void> _run(Future<void> Function() action) async {
    // DEBUG-CALIBRATE
    try {
      // DEBUG-CALIBRATE
      await action(); // DEBUG-CALIBRATE
      if (mounted) setState(() => _error = null); // DEBUG-CALIBRATE
    } catch (error) {
      // DEBUG-CALIBRATE
      if (mounted) setState(() => _error = error.toString()); // DEBUG-CALIBRATE
    } // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  Widget _bin(
    String label,
    bool dry,
    ValueNotifier<CalibrateStatus?> notifier,
  ) {
    // DEBUG-CALIBRATE
    return ValueListenableBuilder<CalibrateStatus?>(
      // DEBUG-CALIBRATE
      valueListenable: notifier, // DEBUG-CALIBRATE
      builder: (context, status, _) {
        // DEBUG-CALIBRATE
        final mass = _mass; // DEBUG-CALIBRATE
        final weight = dry
            ? widget.client.snapshot.value?.dryWeightGrams
            : widget.client.snapshot.value?.wetWeightGrams; // DEBUG-CALIBRATE
        final within =
            mass != null &&
            weight != null &&
            (weight - mass).abs() <= mass * 0.005; // DEBUG-CALIBRATE
        return Card(
          // DEBUG-CALIBRATE
          child: Padding(
            // DEBUG-CALIBRATE
            padding: const EdgeInsets.all(16), // DEBUG-CALIBRATE
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // DEBUG-CALIBRATE
                Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium,
                ), // DEBUG-CALIBRATE
                Text(
                  'State: ${status == null ? 'Waiting' : commandStateLabel(status.state)}',
                ), // DEBUG-CALIBRATE
                Text('n_points: ${status?.pointCount ?? 0}'), // DEBUG-CALIBRATE
                Text(
                  'scale: ${status?.scale.toStringAsFixed(5) ?? '--'}',
                ), // DEBUG-CALIBRATE
                Text(
                  'rms_residual_g: ${status?.rmsResidualGrams.toStringAsFixed(3) ?? '--'}',
                ), // DEBUG-CALIBRATE
                if (status != null &&
                    mass != null &&
                    status.rmsResidualGrams > mass * 0.005) // DEBUG-CALIBRATE
                  const Text(
                    'Warning: RMS residual is above 0.5% of the largest mass.',
                  ), // DEBUG-CALIBRATE
                if (mass != null && weight != null) // DEBUG-CALIBRATE
                  Text(
                    'Check: $weight g ${within ? 'is' : 'is not'} within 0.5% of $mass g',
                  ), // DEBUG-CALIBRATE
                Wrap(
                  spacing: 8,
                  children: [
                    // DEBUG-CALIBRATE
                    FilledButton(
                      onPressed: _mass == null
                          ? null
                          : () => _run(
                              () => widget.client.quickCalibrate(
                                dry: dry,
                                massGrams: _mass!,
                              ),
                            ),
                      child: const Text('Quick calibrate'),
                    ), // DEBUG-CALIBRATE
                    OutlinedButton(
                      onPressed: _mass == null
                          ? null
                          : () => _run(
                              () => widget.client.calibrateCommand(
                                dry: dry,
                                opcode: 2,
                                massGrams: _mass,
                              ),
                            ),
                      child: const Text('Add point'),
                    ), // DEBUG-CALIBRATE
                    OutlinedButton(
                      onPressed: () => _run(
                        () =>
                            widget.client.calibrateCommand(dry: dry, opcode: 4),
                      ),
                      child: const Text('Clear'),
                    ), // DEBUG-CALIBRATE
                    OutlinedButton(
                      onPressed: () => _run(
                        () =>
                            widget.client.calibrateCommand(dry: dry, opcode: 3),
                      ),
                      child: const Text('Solve'),
                    ), // DEBUG-CALIBRATE
                    OutlinedButton(
                      onPressed: () => _run(
                        () =>
                            widget.client.calibrateCommand(dry: dry, opcode: 5),
                      ),
                      child: const Text('Restore default'),
                    ), // DEBUG-CALIBRATE
                  ],
                ), // DEBUG-CALIBRATE
              ],
            ), // DEBUG-CALIBRATE
          ), // DEBUG-CALIBRATE
        ); // DEBUG-CALIBRATE
      }, // DEBUG-CALIBRATE
    ); // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  @override // DEBUG-CALIBRATE
  Widget build(BuildContext context) {
    // DEBUG-CALIBRATE
    return Scaffold(
      // DEBUG-CALIBRATE
      appBar: AppBar(title: const Text('Debug calibrate')), // DEBUG-CALIBRATE
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // DEBUG-CALIBRATE
          TextField(
            controller: _massController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Mass (grams)',
              hintText: '10 to 25 % of platform capacity',
            ),
          ), // DEBUG-CALIBRATE
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ), // DEBUG-CALIBRATE
          _bin(
            'Dry bin',
            true,
            widget.client.dryCalibrateStatus,
          ), // DEBUG-CALIBRATE
          _bin(
            'Wet bin',
            false,
            widget.client.wetCalibrateStatus,
          ), // DEBUG-CALIBRATE
        ],
      ), // DEBUG-CALIBRATE
    ); // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE
} // DEBUG-CALIBRATE
