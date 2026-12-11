String formatBytes(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1000) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes / 1000.0;
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatCount(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  if (value < 0) buffer.write('-');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String formatPercent(int part, int whole) {
  if (whole <= 0 || part <= 0) return '0%';
  final percent = part / whole * 100;
  if (percent >= 10) return '${percent.toStringAsFixed(0)}%';
  if (percent >= 0.1) return '${percent.toStringAsFixed(1)}%';
  return '<0.1%';
}

/// How long ago [modified] was, relative to [now].
///
/// An unreadable time returns an empty string.
String formatChanged(DateTime? modified, {DateTime? now}) {
  if (modified == null) return '';
  final clock = now ?? DateTime.now();
  final days = clock.difference(modified).inDays;
  if (days < 1) return 'Changed today';
  if (days == 1) return 'Changed yesterday';
  if (days < 45) return 'Changed $days days ago';
  final months = days ~/ 30;
  if (months < 24) {
    return 'Changed $months ${months == 1 ? 'month' : 'months'} ago';
  }
  final years = days ~/ 365;
  return 'Changed $years ${years == 1 ? 'year' : 'years'} ago';
}

String tailPath(String path, [int max = 96]) {
  if (path.length <= max) return path;
  return '…${path.substring(path.length - (max - 1))}';
}
