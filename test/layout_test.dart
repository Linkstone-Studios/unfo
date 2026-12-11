import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/treemap/layout.dart';

void main() {
  test('equal items fill a square with square blocks', () {
    final root = _dir([
      _file('a', 1),
      _file('b', 1),
      _file('c', 1),
      _file('d', 1),
    ]);
    final tiles = layoutTreemap(root, const Size(200, 200));
    final top = tiles.where((tile) => tile.depth == 0).toList();
    expect(top, hasLength(4));
    final sum = top.fold<double>(
      0,
      (total, tile) => total + tile.rect.width * tile.rect.height,
    );
    expect(sum, closeTo(200 * 200, 1));
    for (final tile in top) {
      expect(tile.rect.width, greaterThan(90));
      expect(tile.rect.height, greaterThan(90));
      expect(tile.rect.left, greaterThanOrEqualTo(-0.1));
      expect(tile.rect.top, greaterThanOrEqualTo(-0.1));
      expect(tile.rect.right, lessThanOrEqualTo(200.1));
      expect(tile.rect.bottom, lessThanOrEqualTo(200.1));
    }
  });

  test(
    'a single child fills the view and nests a grandchild under a header',
    () {
      final file = _file('movie.mp4', 100);
      final folder = _dir([file], name: 'Movies', path: '/Movies');
      folder.size = 100;
      final root = _dir([folder]);
      final tiles = layoutTreemap(root, const Size(200, 200));
      expect(tiles, hasLength(2));
      expect(tiles.first.reservesHeader, isTrue);
      expect(tiles.last.node.name, 'movie.mp4');
      expect(tiles.last.rect.top, greaterThanOrEqualTo(22));
    },
  );

  test('zero-size files take no area', () {
    final root = _dir([_file('empty.txt', 0), _file('keep.txt', 10)]);
    final tiles = layoutTreemap(root, const Size(100, 80));
    expect(tiles, hasLength(1));
    expect(tiles.single.node.name, 'keep.txt');
    expect(tiles.single.rect, const Rect.fromLTWH(0, 0, 100, 80));
  });

  test('a wide folder draws a bounded number of blocks', () {
    final root = _dir([
      for (var i = 0; i < layoutTileLimit + 20; i++) _file('f$i.txt', 1),
    ]);
    const size = Size(800, 600);
    final tiles = layoutTreemap(root, size);
    final top = tiles.where((tile) => tile.depth == 0).toList();
    expect(top, hasLength(layoutTileLimit));
    expect(top.map((tile) => tile.node.name), contains('Smaller items'));
    final sum = top.fold<double>(
      0,
      (total, tile) => total + tile.rect.width * tile.rect.height,
    );
    expect(sum, closeTo(size.width * size.height, 2));
  });
}

FileNode _file(String name, int size) {
  final kind = kindForName(name, isDirectory: false);
  return FileNode(
    name: name,
    path: '/$name',
    isDirectory: false,
    size: size,
    fileCount: 1,
    skipCount: 0,
    kind: kind,
    dominantKind: kind,
    children: [],
  );
}

FileNode _dir(
  List<FileNode> children, {
  String name = 'root',
  String path = '/',
}) {
  final node = FileNode(
    name: name,
    path: path,
    isDirectory: true,
    size: children.fold(0, (sum, child) => sum + child.size),
    fileCount: children.fold(0, (sum, child) => sum + child.fileCount),
    skipCount: 0,
    kind: FileKind.folder,
    dominantKind: FileKind.folder,
    children: children,
  );
  node.dominantKind = computeDominant(node);
  return node;
}
