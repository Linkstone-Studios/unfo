import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/models/large_file.dart';

void main() {
  test('keeps the largest items and drops the rest', () {
    final keeper = LargestKeeper(limit: 2);
    for (final size in [5, 40, 10, 40]) {
      keeper.consider(
        name: '$size',
        path: '/$size-$size',
        size: size,
        logicalSize: size,
        kind: FileKind.other,
        isDirectory: false,
      );
    }
    expect(keeper.finish().map((file) => file.size), [40, 40]);
  });

  test('a stopped tree lists files and one entry per package', () {
    final inside = FileNode(
      name: 'huge.bin',
      path: '/Apps/Editor.app/huge.bin',
      isDirectory: false,
      size: 5000,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.other,
      dominantKind: FileKind.other,
      children: [],
    );
    final app = FileNode(
      name: 'Editor.app',
      path: '/Apps/Editor.app',
      isDirectory: true,
      size: 5000,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.application,
      dominantKind: FileKind.application,
      children: [inside],
      grouped: true,
    );
    final note = FileNode(
      name: 'note.txt',
      path: '/Apps/note.txt',
      isDirectory: false,
      size: 20,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.document,
      dominantKind: FileKind.document,
      children: [],
    );
    final root = FileNode(
      name: 'Apps',
      path: '/Apps',
      isDirectory: true,
      size: 5020,
      fileCount: 2,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [app, note],
    );
    final largest = largestFromTree(root);
    expect(largest.map((file) => file.name), ['Editor.app', 'note.txt']);
    expect(largest.first.isDirectory, isTrue);
  });

  test('a package inside another package is not listed twice', () {
    final nested = FileNode(
      name: 'Helper.app',
      path: '/Apps/Editor.app/Helper.app',
      isDirectory: true,
      size: 4000,
      logicalSize: 4000,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.application,
      dominantKind: FileKind.application,
      children: [],
      grouped: true,
    );
    final app = FileNode(
      name: 'Editor.app',
      path: '/Apps/Editor.app',
      isDirectory: true,
      size: 5000,
      logicalSize: 5000,
      fileCount: 2,
      skipCount: 0,
      kind: FileKind.application,
      dominantKind: FileKind.application,
      children: [nested],
      grouped: true,
    );
    final root = FileNode(
      name: 'Apps',
      path: '/Apps',
      isDirectory: true,
      size: 5000,
      fileCount: 2,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [app],
    );
    expect(largestFromTree(root).map((file) => file.name), ['Editor.app']);
  });

  test('a folded file is taken out of the block that still holds it', () {
    final block = FileNode(
      name: 'Smaller files',
      path: '/Library/\u0000unfo-smaller',
      isDirectory: false,
      size: 8000,
      logicalSize: 9000,
      fileCount: 4,
      skipCount: 0,
      kind: FileKind.other,
      dominantKind: FileKind.other,
      children: [],
      synthetic: true,
    );
    final library = FileNode(
      name: 'Library',
      path: '/Library',
      isDirectory: true,
      size: 8000,
      fileCount: 4,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [block],
    );
    final file = LargeFile(
      name: 'data.bin',
      path: '/Library/Folded/data.bin',
      size: 5000,
      logicalSize: 5000,
      kind: FileKind.other,
      isDirectory: false,
    );
    expect(
      foldedBlock(file, (path) => path == '/Library' ? library : null),
      same(block),
    );
    reduceSynthetic(block, file);
    expect(block.size, 3000);
    expect(block.logicalSize, 4000);
    expect(block.fileCount, 3);

    final folded = FileNode(
      name: 'Folded',
      path: '/Library/Folded',
      isDirectory: true,
      size: 5000,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [],
    );
    expect(
      foldedBlock(file, (path) => path == '/Library/Folded' ? folded : library),
      isNull,
    );
  });

  test('files below the cutoff stay cheap', () {
    final keeper = LargestKeeper();
    for (var i = 0; i < 100; i++) {
      keeper.consider(
        name: '$i',
        path: '/big/$i',
        size: 1000000 + i,
        logicalSize: 1000000 + i,
        kind: FileKind.other,
        isDirectory: false,
      );
    }
    final started = Stopwatch()..start();
    for (var i = 0; i < 1000000; i++) {
      keeper.consider(
        name: 'small',
        path: '/small/$i',
        size: 1,
        logicalSize: 1,
        kind: FileKind.other,
        isDirectory: false,
      );
    }
    started.stop();
    expect(started.elapsedMilliseconds, lessThan(1500));
    expect(keeper.finish(), hasLength(100));
    expect(keeper.finish().last.size, greaterThan(1));
  });
}
