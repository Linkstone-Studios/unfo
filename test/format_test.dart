import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/format.dart';

void main() {
  test('formats decimal sizes the way Finder does', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(999), '999 B');
    expect(formatBytes(1500), '1.50 KB');
    expect(formatBytes(10000), '10.0 KB');
    expect(formatBytes(100000), '100 KB');
    expect(formatBytes(1500000), '1.50 MB');
  });

  test('formats counts and percents', () {
    expect(formatCount(1204), '1,204');
    expect(formatPercent(0, 100), '0%');
    expect(formatPercent(50, 100), '50%');
    expect(formatPercent(15, 1000), '1.5%');
    expect(formatPercent(1, 10000), '<0.1%');
  });
}
