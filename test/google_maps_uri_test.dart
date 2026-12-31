import 'package:ddf_app/google_maps_uri.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds Google Maps app navigation URI', () {
    final uri = googleNavigationUri(22.5726, 88.3639);
    expect(uri.scheme, 'google.navigation');
    expect(uri.toString(), 'google.navigation:q=22.5726,88.3639&mode=d');
  });
}
