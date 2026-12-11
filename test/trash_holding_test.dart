import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/platform/file_identity.dart';
import 'package:unfo/src/platform/trash_holding.dart';

void main() {
  test('another mac volume keeps its own trash', () {
    expect(macVolumeTrash(mount: '/', uid: 501), isNull);
    expect(macVolumeTrash(mount: '/System/Volumes/Data', uid: 501), isNull);
    expect(
      macVolumeTrash(mount: '/Volumes/Extra', uid: 501),
      '/Volumes/Extra/.Trashes/501',
    );
    expect(macVolumeTrash(mount: '/Volumes/Extra', uid: null), isNull);
  });

  test('the open command shows the trash and does not empty it', () {
    final request = trashOpenRequest(home: '/Users/acm');
    if (Platform.isMacOS) {
      expect(request.executable, 'open');
      expect(request.arguments, ['/Users/acm/.Trash']);
    } else if (Platform.isWindows) {
      expect(request.arguments, ['shell:RecycleBinFolder']);
    } else {
      expect(request.arguments, ['trash:///']);
    }
  });

  test('a missing folder is empty and a real file is counted', () async {
    expect(
      await sumAllocated('${Directory.systemTemp.path}/unfo-missing-trash'),
      0,
    );
    final directory = Directory.systemTemp.createTempSync('unfo_trash_');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    final file = File('${directory.path}/a.txt')
      ..writeAsBytesSync(List<int>.filled(100, 3));
    expect(
      await sumAllocated(directory.path),
      measurePath(file.path)!.allocatedBytes,
    );
  });
}
