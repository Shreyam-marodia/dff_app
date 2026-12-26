import 'package:ddf_app/ble_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatWasteKmcName prefers the advertised local name', () {
    expect(
      formatWasteKmcName('WasteKMC-1CDBD4', 'AA:BB:CC:DD:EE:FF'),
      'WasteKMC-1CDBD4',
    );
  });

  test('formatWasteKmcName derives the last three MAC bytes', () {
    expect(formatWasteKmcName('', 'AA:BB:CC:1C:DB:D4'), 'WasteKMC-1CDBD4');
  });
}
