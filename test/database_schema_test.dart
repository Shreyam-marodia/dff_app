import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BLE state schema does not contain the duplicated NOT constraint', () {
    final schema = File('lib/database_helper.dart').readAsStringSync();

    expect(schema, contains('sort_done_counter INTEGER NOT NULL DEFAULT 0'));
    expect(schema, isNot(contains('INTEGER NOT NOT NULL')));
  });
}
