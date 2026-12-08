import 'package:flutter_test/flutter_test.dart';
import 'package:wwu_maps_app/features/location/domain/coordinate_parser.dart';

void main() {
  test('parses valid latitude and longitude', () {
    expect(parseCoordinates(' 47.6062 ', '-122.3321')?.latitude, 47.6062);
    expect(parseCoordinates('46.0466', '-118.3888')?.longitude, -118.3888);
  });

  test('rejects blank and non-numeric values', () {
    expect(parseCoordinates('', '-118'), isNull);
    expect(parseCoordinates('abc', '-118'), isNull);
  });

  test('rejects out-of-range or non-finite values', () {
    expect(parseCoordinates('91', '0'), isNull);
    expect(parseCoordinates('0', '-181'), isNull);
    expect(parseCoordinates('NaN', '0'), isNull);
  });
}
