import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/models/large_file.dart';
import 'package:unfo/src/ui/preview_target.dart';

void main() {
  test('preview opens a file or package and skips a plain folder', () {
    final file = _node('clip.mp4', isDirectory: false);
    final folder = _node('Movies', isDirectory: true);
    final app = _node('Editor.app', isDirectory: true, grouped: true);

    expect(previewTarget(listing: false, displayed: file), '/clip.mp4');
    expect(previewTarget(listing: false, displayed: folder), isNull);
    expect(previewTarget(listing: false, displayed: app), '/Editor.app');
    expect(previewTarget(listing: false, displayed: null), isNull);

    final listed = LargeFile(
      name: 'old.dmg',
      path: '/Downloads/old.dmg',
      size: 10,
      logicalSize: 10,
      kind: FileKind.diskImage,
      isDirectory: false,
    );
    expect(
      previewTarget(listing: true, listed: listed, displayed: folder),
      '/Downloads/old.dmg',
    );
  });
}

FileNode _node(String name, {required bool isDirectory, bool grouped = false}) {
  return FileNode(
    name: name,
    path: '/$name',
    isDirectory: isDirectory,
    size: 1,
    fileCount: 1,
    skipCount: 0,
    kind: isDirectory ? FileKind.folder : FileKind.video,
    dominantKind: FileKind.folder,
    children: const [],
    grouped: grouped,
  );
}
