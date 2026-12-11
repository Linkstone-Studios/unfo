import 'dart:io';

import 'package:flutter/services.dart';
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

  test('largest files include one the map folded into smaller files', () async {
    for (final name in ['a.txt', 'b.txt', 'c.txt', 'd.txt']) {
      File('${root.path}/$name').writeAsStringSync(name);
    }
    const sizes = {'a.txt': 10, 'b.txt': 40, 'c.txt': 30, 'd.txt': 20};
    var inode = 1;
    final outcome = await scanPath(
      root.path,
      childLimit: 3,
      measure: (path) {
        final name = basename(path);
        final size = sizes[name] ?? 0;
        return FileIdentity(
          device: 1,
          inode: inode++,
          allocatedBytes: size,
          logicalBytes: size,
        );
      },
    );
    expect(outcome.largest.map((file) => file.name), [
      'b.txt',
      'c.txt',
      'd.txt',
      'a.txt',
    ]);
    expect(outcome.root.children.where((node) => node.synthetic), hasLength(1));
    expect(outcome.largest.first.modified, isNotNull);
  });

  test('a package is listed once and the files inside it are not', () async {
    final app = Directory('${root.path}/Editor.app')..createSync();
    File('${app.path}/huge.bin').writeAsBytesSync(const [1, 2, 3]);
    File('${root.path}/note.txt').writeAsStringSync('n');
    final inodes = <String, int>{};
    var next = 1;
    final outcome = await scanPath(
      root.path,
      measure: (path) {
        final name = basename(path);
        final size = name == 'huge.bin'
            ? 5000
            : name == 'note.txt'
            ? 20
            : 0;
        return FileIdentity(
          device: 3,
          inode: inodes.putIfAbsent(path, () => next++),
          allocatedBytes: size,
          logicalBytes: size,
        );
      },
    );
    expect(outcome.largest.map((file) => file.name), [
      'Editor.app',
      'note.txt',
    ]);
    expect(outcome.largest.first.isDirectory, isTrue);
    expect(outcome.largest.first.size, 5000);
  });

  test('trashing a listed file removes it from the list and the map', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.unfo/host');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'moveToTrash') {
            final path = call.arguments as String;
            final file = File(path);
            if (file.existsSync()) file.deleteSync();
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final file = File('${root.path}/big.bin')
      ..writeAsBytesSync(List<int>.filled(4000, 7));
    File('${root.path}/small.txt').writeAsStringSync('x');
    final controller = ScanController();
    addTearDown(controller.dispose);
    await controller.scan(root.path);
    final listed = controller.largest.singleWhere(
      (item) => item.name == 'big.bin',
    );
    final before = controller.root!.size;
    expect(await controller.moveLargeToTrash(listed), isNull);
    expect(
      controller.largest.map((item) => item.name),
      isNot(contains('big.bin')),
    );
    expect(controller.root!.size, lessThan(before));
    expect(file.existsSync(), isFalse);
  });

  test('a file remembers when it was changed', () async {
    final file = File('${root.path}/note.txt')..writeAsStringSync('hello');
    final outcome = await scanPath(root.path);
    final node = outcome.root.children.singleWhere(
      (item) => item.name == 'note.txt',
    );
    expect(node.modified, isNotNull);
    expect(
      node.modified!
          .toUtc()
          .difference(file.statSync().modified.toUtc())
          .inSeconds
          .abs(),
      lessThan(2),
    );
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
