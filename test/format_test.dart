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

  test('describes when a file was changed', () {
    final now = DateTime(2026, 12, 11);
    expect(formatChanged(null, now: now), '');
    expect(
      formatChanged(now.subtract(const Duration(hours: 3)), now: now),
      'Changed today',
    );
    expect(
      formatChanged(now.subtract(const Duration(days: 1)), now: now),
      'Changed yesterday',
    );
    expect(
      formatChanged(now.subtract(const Duration(days: 10)), now: now),
      'Changed 10 days ago',
    );
    expect(
      formatChanged(now.subtract(const Duration(days: 70)), now: now),
      'Changed 2 months ago',
    );
    expect(
      formatChanged(now.subtract(const Duration(days: 800)), now: now),
      'Changed 2 years ago',
    );
  });

  test('formats counts and percents', () {
    expect(formatCount(1204), '1,204');
    expect(formatPercent(0, 100), '0%');
    expect(formatPercent(50, 100), '50%');
    expect(formatPercent(15, 1000), '1.5%');
    expect(formatPercent(1, 10000), '<0.1%');
  });
}
