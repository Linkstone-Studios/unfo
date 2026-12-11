import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/platform/file_identity.dart';
import 'package:unfo/src/platform/host_actions.dart';
import 'package:unfo/src/platform/user_dirs.dart';

void main() {
  test('allocated size is the space a short file occupies', () {
    final file = File('${Directory.systemTemp.path}/unfo_identity_probe.bin')
      ..writeAsBytesSync(List<int>.filled(100, 7));
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    final id = measurePath(file.path);
    expect(id, isNotNull);
    expect(id!.logicalBytes, 100);
    expect(id.allocatedBytes, greaterThanOrEqualTo(100));
    expect(id.allocatedBytes % 512, 0);
    expect(id.inode, isNot(0));
    expect(measurePath(file.path)!.inode, id.inode);
  });

  test('macOS firmlinks share an inode while keeping both names', () {
    final users = measurePath('/Users');
    final twin = measurePath('/System/Volumes/Data/Users');
    expect(users, isNotNull);
    expect(twin, isNotNull);
    expect(twin!.inode, users!.inode);
    expect(twin.device, users.device);
    expect(users.inode, isNot(0));
    final system = measurePath('/System');
    expect(system, isNotNull);
    expect(system!.inode, greaterThan(1 << 32));
  }, skip: Platform.isMacOS ? false : 'firmlinks are a macOS volume layout');

  test('windows extended paths keep short paths and prefix long ones', () {
    expect(windowsExtendedPath(r'C:\Users\acm'), r'C:\Users\acm');
    expect(windowsExtendedPath('C:/Users/acm'), r'C:\Users\acm');
    final long = 'C:\\${List.filled(300, 'a').join()}';
    expect(long.length, greaterThanOrEqualTo(260));
    expect(windowsExtendedPath(long), '\\\\?\\$long');
    final unc = '\\\\server\\share\\${List.filled(280, 'b').join()}';
    expect(windowsExtendedPath(unc), contains(r'\\?\UNC\server\share'));
  });

  test('user dirs expand home and drop quotes', () {
    final dirs = parseUserDirs('''
# comment
XDG_DESKTOP_DIR="\$HOME/Desktop"
XDG_DOCUMENTS_DIR="\$HOME/Doc uments"
XDG_DOWNLOAD_DIR="\$HOME/Downloads"
''', '/home/acm');
    expect(dirs['XDG_DESKTOP_DIR'], '/home/acm/Desktop');
    expect(dirs['XDG_DOCUMENTS_DIR'], '/home/acm/Doc uments');
    expect(dirs['XDG_DOWNLOAD_DIR'], '/home/acm/Downloads');
  });

  test('file uris select the item instead of only its folder', () {
    expect(fileUri('/tmp/My File.txt'), 'file:///tmp/My%20File.txt');
    expect(fileUri(r'C:\Users\A'), 'file:///C:/Users/A');
    final args = showItemsArguments('/tmp/My File.txt');
    expect(args, contains('org.freedesktop.FileManager1.ShowItems'));
    expect(args, contains('array:string:file:///tmp/My%20File.txt'));
    expect(hiddenSpaceNote('/Users/acm'), isNull);
    expect(hiddenSpaceNote('/'), contains('not files'));
  });
}
