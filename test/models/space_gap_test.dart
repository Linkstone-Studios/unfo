import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/format.dart';
import 'package:unfo/src/models/space_gap.dart';

void main() {
  const total = 500000000000;
  const used = 180000000000;
  const available = total - used;

  test('names the bytes a disk uses that the map does not', () {
    final gap = measureSpaceGap(
      scanned: 142000000000,
      totalBytes: total,
      availableBytes: available,
    );
    expect(gap, isNotNull);
    expect(gap!.diskUsed, used);
    expect(gap.unseen, 38000000000);
    expect(
      spaceGapText(
        gap,
        skipped: true,
        cause: 'snapshots, purgeable space, or reserved storage',
      ),
      'The disk is using ${formatBytes(used)}. '
      'This map counts ${formatBytes(142000000000)}. '
      '${formatBytes(38000000000)} is on the disk and not in this map. '
      'It includes snapshots, purgeable space, reserved storage, '
      'or folders the scan could not read.',
    );
  });

  test('stays quiet when the map and the disk agree', () {
    expect(
      measureSpaceGap(
        scanned: used - 1000000,
        totalBytes: total,
        availableBytes: available,
      ),
      isNull,
    );
    expect(
      measureSpaceGap(scanned: used, totalBytes: 0, availableBytes: 0),
      isNull,
    );
    expect(
      measureSpaceGap(
        scanned: used,
        totalBytes: total,
        availableBytes: total + 1,
      ),
      isNull,
    );
  });

  test('says when copies make the map larger than the disk', () {
    final gap = measureSpaceGap(
      scanned: used + 20000000000,
      totalBytes: total,
      availableBytes: available,
    );
    expect(gap!.sharedCopies, 20000000000);
    expect(
      spaceGapText(gap, skipped: false, cause: 'snapshots or reserved blocks'),
      contains('counted separately'),
    );
  });
}
