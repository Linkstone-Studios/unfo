import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/paths.dart';
import 'package:unfo/src/platform/file_identity.dart';
import 'package:unfo/src/scan/scan_worker.dart';
import 'package:unfo/src/state/scan_controller.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('unfo_scan_');
  });

  tearDown(() {
    if (root.existsSync()) {
      final locked = Directory('${root.path}/locked');
      if (locked.existsSync()) {
        Process.runSync('chmod', ['755', locked.path]);
      }
      root.deleteSync(recursive: true);
    }
  });

  test(
    'scan sums files, skips links, and records unreadable folders',
    () async {
      File('${root.path}/a.txt').writeAsStringSync('a' * 100);
      final sub = Directory('${root.path}/sub')..createSync();
      File('${sub.path}/b.txt').writeAsStringSync('b' * 400);
      final linked = Link('${root.path}/link');
      try {
        linked.createSync(sub.path);
      } on FileSystemException {
        // Some Windows setups cannot create links. The size assertion still holds.
      }
      final locked = Directory('${root.path}/locked')..createSync();
      Process.runSync('chmod', ['000', locked.path]);

      final outcome = await scanPath(root.path);
      final expected =
          measurePath('${root.path}/a.txt')!.allocatedBytes +
          measurePath('${sub.path}/b.txt')!.allocatedBytes;
      expect(outcome.root.fileCount, 2);
      expect(outcome.root.size, expected);
      expect(outcome.files, 2);
      expect(outcome.bytes, expected);
      if (linked.existsSync()) {
        expect(outcome.links, 1);
      }
      expect(outcome.skipped, greaterThanOrEqualTo(1));
      expect(
        outcome.root.children.map((node) => node.name),
        isNot(contains('link')),
      );

      final controller = ScanController();
      addTearDown(controller.dispose);
      await controller.scan(root.path);
      expect(controller.scanning, isFalse);
      expect(controller.root!.size, expected);
      expect(controller.root!.fileCount, 2);
      expect(controller.error, isNull);
    },
  );

  test('a disk root is never sent to the trash', () async {
    final controller = ScanController();
    addTearDown(controller.dispose);
    final node = FileNode(
      name: 'Disk',
      path: '/',
      isDirectory: true,
      size: 1,
      fileCount: 1,
      skipCount: 0,
      kind: kindForName('Disk', isDirectory: true),
      dominantKind: kindForName('Disk', isDirectory: true),
      children: [],
    );
    final error = await controller.moveNodeToTrash(node);
    expect(error, contains('disk'));
  });

  test('a hard link is counted once', () async {
    final file = File('${root.path}/a.txt')..writeAsStringSync('hello');
    final link = '${root.path}/b.txt';
    final created = Process.runSync('ln', [file.path, link]);
    if (created.exitCode != 0) return;
    final id = measurePath(file.path);
    expect(id, isNotNull);
    expect(measurePath(link)!.inode, id!.inode);

    final outcome = await scanPath(root.path);
    expect(outcome.root.size, id.allocatedBytes);
    expect(outcome.root.fileCount, 2);
    expect(outcome.root.children.where((node) => node.duplicate), hasLength(1));
  });

  test('a repeated directory inode is not walked twice', () async {
    final a = Directory('${root.path}/a')..createSync();
    final b = Directory('${root.path}/b')..createSync();
    File('${a.path}/one.txt').writeAsStringSync('one');
    File('${b.path}/two.txt').writeAsStringSync('two');
    var next = 100;
    final outcome = await scanPath(
      root.path,
      measure: (path) {
        final name = basename(path);
        if (name == 'a' || name == 'b') {
          return const FileIdentity(
            device: 7,
            inode: 7,
            allocatedBytes: 0,
            logicalBytes: 0,
          );
        }
        if (name == 'one.txt') {
          return const FileIdentity(
            device: 7,
            inode: 11,
            allocatedBytes: 100,
            logicalBytes: 3,
          );
        }
        if (name == 'two.txt') {
          return const FileIdentity(
            device: 7,
            inode: 12,
            allocatedBytes: 250,
            logicalBytes: 3,
          );
        }
        next += 1;
        return FileIdentity(
          device: 7,
          inode: next,
          allocatedBytes: 0,
          logicalBytes: 0,
        );
      },
    );
    expect(outcome.root.fileCount, 1);
    expect(outcome.root.size, anyOf(100, 250));
    expect(outcome.root.children, hasLength(1));
  });

  test('a package keeps its size and drops its contents', () async {
    final contents = Directory('${root.path}/Demo.app/Contents')
      ..createSync(recursive: true);
    File('${contents.path}/bin').writeAsBytesSync(List<int>.filled(40, 1));
    var next = 100;
    final outcome = await scanPath(
      root.path,
      measure: (path) {
        if (basename(path) == 'bin') {
          return const FileIdentity(
            device: 1,
            inode: 3,
            allocatedBytes: 40,
            logicalBytes: 40,
          );
        }
        next += 1;
        return FileIdentity(
          device: 1,
          inode: next,
          allocatedBytes: 0,
          logicalBytes: 0,
        );
      },
    );
    final app = outcome.root.children.singleWhere(
      (node) => node.name == 'Demo.app',
    );
    expect(app.grouped, isTrue);
    expect(app.children, isEmpty);
    expect(app.size, 40);
    expect(app.fileCount, 1);
  });

  test('a wide folder keeps the largest entries', () async {
    for (var i = 0; i < 5; i++) {
      File('${root.path}/f$i.txt').writeAsStringSync('x');
    }
    final outcome = await scanPath(
      root.path,
      childLimit: 3,
      measure: (path) {
        final match = RegExp(r'f(\d+)\.txt$').firstMatch(path);
        if (match == null) {
          return FileIdentity(
            device: 1,
            inode: 5000 + path.hashCode.abs(),
            allocatedBytes: 0,
            logicalBytes: 0,
          );
        }
        final n = int.parse(match.group(1)!);
        final bytes = (n + 1) * 10;
        return FileIdentity(
          device: 1,
          inode: n + 1,
          allocatedBytes: bytes,
          logicalBytes: bytes,
        );
      },
    );
    expect(outcome.root.size, 150);
    expect(outcome.root.fileCount, 5);
    expect(outcome.root.children, hasLength(3));
    expect(
      outcome.root.children.map((node) => node.name),
      containsAll(['f4.txt', 'f3.txt', 'Smaller files']),
    );
    final grouped = outcome.root.children.singleWhere((node) => node.synthetic);
    expect(grouped.size, 60);
    expect(grouped.fileCount, 3);
    final controller = ScanController();
    addTearDown(controller.dispose);
    final refused = await controller.moveNodeToTrash(grouped);
    expect(refused, contains('largest'));
  });

  test('a real directory matches per-file measurement', () async {
    File('${root.path}/wide.bin').writeAsBytesSync(List<int>.filled(100000, 3));
    File('${root.path}/empty.dat').createSync();
    File('${root.path}/café.txt').writeAsStringSync('café');
    final nested = Directory('${root.path}/nested')..createSync();
    File('${nested.path}/inner.txt').writeAsStringSync('xyz');
    final linked = Process.runSync('ln', [
      '${root.path}/wide.bin',
      '${root.path}/wide-link.bin',
    ]);
    try {
      Link('${root.path}/pointer').createSync('missing');
    } on FileSystemException {
      // Windows may refuse the link. The size comparison still holds.
    }
    final sparse = File('${root.path}/sparse.bin');
    sparse.createSync();
    Process.runSync('truncate', ['-s', '1048576', sparse.path]);

    final measured = await scanPath(root.path, measure: measurePath);
    final walked = await scanPath(root.path);
    expect(walked.root.size, measured.root.size);
    expect(walked.root.logicalSize, measured.root.logicalSize);
    expect(walked.root.fileCount, measured.root.fileCount);
    expect(walked.files, measured.files);
    expect(walked.links, measured.links);
    expect(
      _flat(walked.root, (node) => node.size),
      _flat(measured.root, (node) => node.size),
    );
    expect(
      _flat(walked.root, (node) => node.logicalSize),
      _flat(measured.root, (node) => node.logicalSize),
    );
    expect(_names(walked.root), _names(measured.root));
    if (linked.exitCode == 0) {
      expect(_countDuplicates(walked.root), _countDuplicates(measured.root));
    }
  });

  test('the ledger counts each inode once', () {
    final ledger = ScanLedger();
    const file = FileIdentity(
      device: 1,
      inode: 2,
      allocatedBytes: 5,
      logicalBytes: 5,
    );
    expect(ledger.claimFile(file), isTrue);
    expect(ledger.claimFile(file), isFalse);
    expect(ledger.claimFile(null), isTrue);
    expect(ledger.claimDirectory(file), isTrue);
    expect(ledger.claimDirectory(file), isFalse);
  });
}

List<int> _flat(FileNode node, int Function(FileNode node) value) {
  final values = <int>[];
  void walk(FileNode current) {
    for (final child in current.children) {
      values.add(value(child));
      walk(child);
    }
  }

  walk(node);
  values.sort();
  return values;
}

Set<String> _names(FileNode node) {
  final names = <String>{};
  void walk(FileNode current) {
    for (final child in current.children) {
      names.add(child.path);
      walk(child);
    }
  }

  walk(node);
  return names;
}

int _countDuplicates(FileNode node) {
  var count = node.duplicate ? 1 : 0;
  for (final child in node.children) {
    count += _countDuplicates(child);
  }
  return count;
}
