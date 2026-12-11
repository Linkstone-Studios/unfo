import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/search/search.dart';

void main() {
  final notes = _file('video notes.txt', 100);
  final clip = _file('clip.mp4', 5 * 1000000);
  final photo = _file('shot.heic', 2 * 1000000);
  final movies = _dir('Movies', [clip], FileKind.video, 5 * 1000000);
  final root = _dir(
    'Home',
    [notes, movies, photo],
    FileKind.video,
    7 * 1000000 + 100,
  );

  test('name, kind, extension, and size queries', () {
    final byName = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'notes',
    );
    expect(byName!.shown.map((node) => node.name), ['video notes.txt']);

    final videos = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'video',
    );
    expect(videos!.direct, containsAll([clip.path, movies.path, notes.path]));

    final ext = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'ext:heic',
    );
    expect(ext!.shown.single.name, 'shot.heic');

    final big = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'over 4 mb',
    );
    expect(big!.direct, contains(clip.path));
    expect(big.direct, isNot(contains(photo.path)));

    final empty = searchTree(scope: root, scanSize: root.size, rawQuery: '   ');
    expect(empty, isNull);
  });

  test('file totals do not count a matching folder twice', () {
    final videos = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'type:video',
    )!;
    expect(videos.totalsAreFiles, isTrue);
    expect(videos.totalBytes, clip.size + notes.size);
    expect(videos.summary, contains('of this folder'));
  });

  test('older than and newer than use the file clock', () {
    final now = DateTime.utc(2026, 12, 11);
    final ancient = _file(
      'archive.zip',
      9 * 1000000,
      modified: DateTime.utc(2020, 1, 1),
    );
    final recent = _file('today.txt', 100, modified: DateTime.utc(2026, 12, 1));
    final undated = _file('mystery.bin', 100);
    final folder = _dir(
      'Old',
      [ancient],
      FileKind.archive,
      ancient.size,
      modified: DateTime.utc(2019, 1, 1),
    );
    final root = _dir(
      'Home',
      [ancient, recent, undated, folder],
      FileKind.archive,
      ancient.size + recent.size + undated.size,
    );

    final old = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'older than 1 year',
      now: now,
    );
    expect(old!.direct, {ancient.path});
    expect(old.direct, isNot(contains(folder.path)));
    expect(old.direct, isNot(contains(undated.path)));

    final fresh = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'newer than 30 days',
      now: now,
    );
    expect(fresh!.direct, {recent.path});

    final both = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'over 1 mb older than a year',
      now: now,
    );
    expect(both!.direct, {ancient.path});

    final unchanged = searchTree(
      scope: root,
      scanSize: root.size,
      rawQuery: 'unchanged for 6 months',
      now: now,
    );
    expect(unchanged!.direct, {ancient.path});
  });
}

FileNode _file(String name, int size, {DateTime? modified}) {
  final kind = kindForName(name, isDirectory: false);
  return FileNode(
    name: name,
    path: '/Home/$name',
    isDirectory: false,
    size: size,
    fileCount: 1,
    skipCount: 0,
    kind: kind,
    dominantKind: kind,
    children: [],
    modified: modified,
  );
}

FileNode _dir(
  String name,
  List<FileNode> children,
  FileKind dominant,
  int size, {
  DateTime? modified,
}) {
  return FileNode(
    name: name,
    path: name == 'Home' ? '/Home' : '/Home/$name',
    isDirectory: true,
    size: size,
    fileCount: children.fold(0, (sum, node) => sum + node.fileCount),
    skipCount: 0,
    kind: FileKind.folder,
    dominantKind: dominant,
    children: children,
    modified: modified,
  );
}
