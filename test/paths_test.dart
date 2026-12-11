import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/paths.dart';

void main() {
  test('parent paths stop at the disk root', () {
    expect(parentPath('/Users/acm'), '/Users');
    expect(parentPath('/Users'), '/');
    expect(parentPath('/'), isNull);
    expect(parentPath(r'C:\Users\acm'), r'C:\Users');
    expect(parentPath(r'C:\Users'), r'C:\');
    expect(parentPath(r'C:\'), isNull);
  });

  test('isUnder does not treat a prefix name as a child', () {
    expect(isUnder('/Users', '/Users/acm'), isTrue);
    expect(isUnder('/Users', '/Users2'), isFalse);
    expect(isUnder('/Users', '/Users'), isFalse);
    expect(isUnder('/', '/Users'), isTrue);
    expect(isUnder(r'C:\', r'C:\Users'), isTrue);
  });

  test('disk roots and extensions', () {
    expect(isDiskRoot('/'), isTrue);
    expect(isDiskRoot(r'C:\'), isTrue);
    expect(isDiskRoot(r'C:'), isTrue);
    expect(isDiskRoot('/Users'), isFalse);
    expect(fileExtension('clip.mp4'), 'mp4');
    expect(fileExtension('.gitignore'), '');
    expect(basename('/Users/acm'), 'acm');
  });

  test('a grouped block points at its folder', () {
    final path = groupedPath('/Users/acm');
    expect(parentPath(path), '/Users/acm');
    expect(path.contains('\u0000'), isTrue);
    expect(parentPath(groupedPath(r'C:\Users')), r'C:\Users');
  });
}
