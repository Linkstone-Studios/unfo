import '../format.dart';

/// Bytes of difference ignored so a disk and a map can agree.
const spaceGapNoiseFloor = 50 * 1000 * 1000;

/// The difference between the space a disk is using and the bytes a scan counted.
class SpaceGap {
  const SpaceGap({
    required this.diskUsed,
    required this.mapped,
    required this.unseen,
    required this.sharedCopies,
  });

  /// Bytes the volume reports as used.
  final int diskUsed;

  /// Bytes the scan added up.
  final int mapped;

  /// Used bytes that are not in the map.
  final int unseen;

  /// Mapped bytes above the volume's used space.
  final int sharedCopies;
}

/// Compares [scanned] with a volume's used space.
///
/// Returns null when either figure is missing or the two are within 50 MB
/// or 1% of the disk, whichever is larger.
SpaceGap? measureSpaceGap({
  required int scanned,
  required int totalBytes,
  required int availableBytes,
}) {
  if (totalBytes <= 0 || availableBytes < 0 || availableBytes > totalBytes) {
    return null;
  }
  if (scanned < 0) return null;
  final used = totalBytes - availableBytes;
  final unseen = used > scanned ? used - scanned : 0;
  final shared = scanned > used ? scanned - used : 0;
  final slack = unseen > shared ? unseen : shared;
  final percent = used <= 0 ? 0 : used ~/ 100;
  final floor = percent > spaceGapNoiseFloor ? percent : spaceGapNoiseFloor;
  if (slack <= floor) return null;
  return SpaceGap(
    diskUsed: used,
    mapped: scanned,
    unseen: unseen,
    sharedCopies: shared,
  );
}

/// Explains [gap] in one or two sentences.
///
/// [cause] names the kinds of space that are not files, such as snapshots.
/// When [skipped] is true, unread folders are included in that cause.
String spaceGapText(
  SpaceGap gap, {
  required bool skipped,
  required String cause,
}) {
  if (gap.unseen > 0) {
    final why = skipped ? _withUnread(cause) : cause;
    return 'The disk is using ${formatBytes(gap.diskUsed)}. '
        'This map counts ${formatBytes(gap.mapped)}. '
        '${formatBytes(gap.unseen)} is on the disk and not in this map. '
        'It includes $why.';
  }
  return 'This map counts ${formatBytes(gap.mapped)}. '
      'The disk is using ${formatBytes(gap.diskUsed)}. '
      'Copies that share space on disk are counted separately.';
}

String _withUnread(String cause) {
  final listed = cause.contains(', or ')
      ? cause.replaceFirst(', or ', ', ')
      : cause.replaceFirst(' or ', ', ');
  return '$listed, or folders the scan could not read';
}
