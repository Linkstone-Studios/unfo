import 'dart:math' as math;
import 'dart:ui';

import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../paths.dart';

/// A level draws at most this many rectangles. The rest share one block.
const layoutTileLimit = 200;

/// Colored margin kept around nested children so the folder reads as a stamp.
const treemapFrame = 14.0;

/// Name band above nested children. The painter's cream label sits inside it.
const treemapHeader = 32.0;

/// Paper showing between blocks. The stamp face is inset by [treemapFrame]
/// minus this gap.
const treemapGap = 1.5;

class TreemapTile {
  TreemapTile({
    required this.node,
    required this.rect,
    required this.depth,
    required this.reservesHeader,
  });

  final FileNode node;
  final Rect rect;
  final int depth;
  final bool reservesHeader;
}

/// Squarified treemap of [root]'s children. Large folders also show their children.
List<TreemapTile> layoutTreemap(FileNode root, Size size, {int maxDepth = 2}) {
  if (size.width < 1 || size.height < 1) return const [];
  final tiles = <TreemapTile>[];
  _squarify(
    _boxes(root.children, size.width * size.height),
    0,
    0,
    0,
    size.width,
    size.height,
    (node, rect) => _place(node, rect, 0, maxDepth, tiles),
  );
  return tiles;
}

void _place(
  FileNode node,
  Rect rect,
  int depth,
  int maxDepth,
  List<TreemapTile> tiles,
) {
  final content = Rect.fromLTWH(
    rect.left + treemapFrame,
    rect.top + treemapHeader,
    rect.width - treemapFrame * 2,
    rect.height - treemapHeader - treemapFrame,
  );
  final canNest =
      depth + 1 < maxDepth &&
      node.isDirectory &&
      node.children.any((child) => child.size > 0) &&
      rect.width >= 88 &&
      rect.height >= 76 &&
      content.width >= 24 &&
      content.height >= 16;
  tiles.add(
    TreemapTile(node: node, rect: rect, depth: depth, reservesHeader: canNest),
  );
  if (!canNest) return;
  _squarify(
    _boxes(node.children, content.width * content.height),
    0,
    content.left,
    content.top,
    content.width,
    content.height,
    (child, childRect) => _place(child, childRect, depth + 1, maxDepth, tiles),
  );
}

class _Box {
  _Box(this.node, this.area);
  final FileNode node;
  final double area;
}

List<_Box> _boxes(List<FileNode> nodes, double area) {
  final positive = nodes.where((node) => node.size > 0).toList();
  if (positive.isEmpty || area <= 0) return const [];
  final total = positive.fold<int>(0, (sum, node) => sum + node.size);
  if (total <= 0) return const [];
  final boxes = [
    for (final node in positive) _Box(node, node.size / total * area),
  ]..sort((a, b) => b.area.compareTo(a.area));
  if (boxes.length <= layoutTileLimit) return boxes;
  final kept = boxes.sublist(0, layoutTileLimit - 1);
  final rest = boxes.sublist(layoutTileLimit - 1);
  final restArea = rest.fold<double>(0, (sum, box) => sum + box.area);
  var bytes = 0;
  var files = 0;
  for (final box in rest) {
    bytes += box.node.size;
    files += box.node.fileCount;
  }
  final parent = parentPath(rest.first.node.path) ?? rest.first.node.path;
  kept.add(
    _Box(
      FileNode(
        name: 'Smaller items',
        path: groupedPath(parent),
        isDirectory: false,
        size: bytes,
        fileCount: files,
        skipCount: 0,
        kind: FileKind.other,
        dominantKind: FileKind.other,
        children: [],
        synthetic: true,
      ),
      restArea,
    ),
  );
  return kept;
}

void _squarify(
  List<_Box> items,
  int start,
  double x,
  double y,
  double w,
  double h,
  void Function(FileNode node, Rect rect) output,
) {
  if (start >= items.length || w <= 0.5 || h <= 0.5) return;
  if (items.length - start == 1) {
    output(items[start].node, Rect.fromLTWH(x, y, w, h));
    return;
  }

  final side = math.min(w, h);
  var index = start;
  var sum = 0.0;
  var minArea = double.infinity;
  var maxArea = 0.0;
  var previousWorst = double.infinity;
  final row = <_Box>[];
  while (index < items.length) {
    final candidate = items[index];
    final nextSum = sum + candidate.area;
    final nextMin = math.min(minArea, candidate.area);
    final nextMax = math.max(maxArea, candidate.area);
    final nextWorst = _worst(nextSum, nextMin, nextMax, side);
    if (row.isNotEmpty && nextWorst > previousWorst) break;
    row.add(candidate);
    sum = nextSum;
    minArea = nextMin;
    maxArea = nextMax;
    previousWorst = nextWorst;
    index++;
  }
  if (row.isEmpty || sum <= 0) return;

  if (w <= h) {
    final rowHeight = math.min(h, sum / w);
    var cursor = x;
    for (var i = 0; i < row.length; i++) {
      final itemWidth = i == row.length - 1
          ? math.max(0.0, x + w - cursor)
          : row[i].area / rowHeight;
      output(row[i].node, Rect.fromLTWH(cursor, y, itemWidth, rowHeight));
      cursor += itemWidth;
    }
    _squarify(
      items,
      index,
      x,
      y + rowHeight,
      w,
      math.max(0, h - rowHeight),
      output,
    );
  } else {
    final rowWidth = math.min(w, sum / h);
    var cursor = y;
    for (var i = 0; i < row.length; i++) {
      final itemHeight = i == row.length - 1
          ? math.max(0.0, y + h - cursor)
          : row[i].area / rowWidth;
      output(row[i].node, Rect.fromLTWH(x, cursor, rowWidth, itemHeight));
      cursor += itemHeight;
    }
    _squarify(
      items,
      index,
      x + rowWidth,
      y,
      math.max(0, w - rowWidth),
      h,
      output,
    );
  }
}

double _worst(double sum, double minArea, double maxArea, double side) {
  if (sum <= 0 || side <= 0 || minArea <= 0) return double.infinity;
  final sumSquared = sum * sum;
  final sideSquared = side * side;
  final wide = sideSquared * maxArea / sumSquared;
  final tall = sumSquared / (sideSquared * minArea);
  return math.max(wide, tall);
}
