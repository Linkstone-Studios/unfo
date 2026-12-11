import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/platform/xdg_trash.dart';

void main() {
  test('trash info percent-encodes the original path', () {
    final info = trashInfo(
      '/tmp/My File.txt',
      DateTime.utc(2020, 1, 2, 3, 4, 5),
    );
    expect(info, contains('[Trash Info]'));
    expect(info, contains('Path=/tmp/My%20File.txt'));
    expect(info, contains('DeletionDate='));
  });

  test('df mount points keep spaces', () {
    expect(
      mountPointOf('/dev/disk1s1 100 40 60 40% /Volumes/Extra Disk'),
      '/Volumes/Extra Disk',
    );
  });

  test('move uses the provided trash directory', () async {
    final root = Directory.systemTemp.createTempSync('unfo_trash_');
    final trash = Directory('${root.path}/trash');
    final file = File('${root.path}/note.txt')..writeAsStringSync('hello');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    await moveToXdgTrash(file.path, trashDirectory: trash);
    expect(file.existsSync(), isFalse);
    expect(File('${trash.path}/files/note.txt').readAsStringSync(), 'hello');
    final info = File('${trash.path}/info/note.txt.trashinfo')
        .readAsStringSync();
    expect(info, contains('Path='));
    expect(info, contains('note.txt'));
  });

  test('another disk uses the sticky trash directory when it exists', () {
    expect(
      volumeTrashPath(
        mount: '/mnt/disk',
        uid: 1000,
        sharedTrashExists: true,
        sharedTrashIsSticky: true,
      ),
      '/mnt/disk/.Trash/1000',
    );
    expect(
      volumeTrashPath(
        mount: '/mnt/disk',
        uid: 1000,
        sharedTrashExists: true,
        sharedTrashIsSticky: false,
      ),
      '/mnt/disk/.Trash-1000',
    );
    expect(
      volumeTrashPath(
        mount: '/mnt/disk',
        uid: 1000,
        sharedTrashExists: false,
        sharedTrashIsSticky: false,
      ),
      '/mnt/disk/.Trash-1000',
    );
    expect(modeIsSticky(0x200 | 0x1ED), isTrue);
    expect(modeIsSticky(0x1ED), isFalse);
  });
}
