import '../paths.dart';
import 'file_kind.dart';
import 'file_node.dart';

/// How many files the largest-file list keeps.
const largestFileLimit = 100;

/// A file or package large enough to list on its own.
class LargeFile {
  LargeFile({
    required this.name,
    required this.path,
    required this.size,
    required this.logicalSize,
    required this.kind,
    required this.isDirectory,
    this.fileCount = 1,
    this.modified,
  });

  final String name;
  final String path;

  /// Allocated bytes this item added to the scan.
  final int size;

  /// Logical length of the item, used when a folded block has to shrink.
  final int logicalSize;
  final FileKind kind;

  /// Whether [path] is a package or folder kept as one item.
  final bool isDirectory;

  /// Files this item contributed. A package counts the files inside it.
  final int fileCount;

  /// When the item was last changed, if the scan could read it.
  DateTime? modified;
}

/// Keeps the largest files seen while a scan is walking.
///
/// The hot path is one comparison. A file smaller than the current smallest
/// of a full list is ignored, so a home folder of millions of files does not
/// allocate or sort on each one.
class LargestKeeper {
  LargestKeeper({this.limit = largestFileLimit});

  final int limit;
  final List<LargeFile> _heap = [];

  /// Records [size] when it belongs among the largest items so far.
  void consider({
    required String name,
    required String path,
    required int size,
    required int logicalSize,
    required FileKind kind,
    required bool isDirectory,
    int fileCount = 1,
    DateTime? modified,
  }) {
    if (size <= 0 || limit < 1) return;
    if (_heap.length >= limit && size <= _heap.first.size) return;
    final file = LargeFile(
      name: name,
      path: path,
      size: size,
      logicalSize: logicalSize,
      kind: kind,
      isDirectory: isDirectory,
      fileCount: fileCount,
      modified: modified,
    );
    if (_heap.length < limit) {
      _heap.add(file);
      _siftUp(_heap.length - 1);
      return;
    }
    _heap[0] = file;
    _siftDown(0);
  }

  void _siftUp(int index) {
    while (index > 0) {
      final parent = (index - 1) >> 1;
      if (_heap[parent].size <= _heap[index].size) return;
      final swap = _heap[parent];
      _heap[parent] = _heap[index];
      _heap[index] = swap;
      index = parent;
    }
  }

  void _siftDown(int index) {
    final length = _heap.length;
    while (true) {
      final left = index * 2 + 1;
      if (left >= length) return;
      final right = left + 1;
      var smallest = left;
      if (right < length && _heap[right].size < _heap[left].size) {
        smallest = right;
      }
      if (_heap[index].size <= _heap[smallest].size) return;
      final swap = _heap[index];
      _heap[index] = _heap[smallest];
      _heap[smallest] = swap;
      index = smallest;
    }
  }

  /// The largest items, biggest first.
  List<LargeFile> finish() {
    final copy = [..._heap]..sort((a, b) => b.size.compareTo(a.size));
    return copy;
  }
}

/// The synthetic block that still holds [file] after its own folder was folded.
///
/// Returns null when the file is still its own block, or when no folded block
/// contains it.
FileNode? foldedBlock(LargeFile file, FileNode? Function(String path) lookup) {
  var path = parentPath(file.path);
  while (path != null) {
    final node = lookup(path);
    if (node != null) {
      for (final child in node.children) {
        if (child.synthetic) return child;
      }
      return null;
    }
    path = parentPath(path);
  }
  return null;
}

/// Shrinks a folded block by a file that left the disk.
void reduceSynthetic(FileNode block, LargeFile file) {
  block.size -= file.size;
  block.logicalSize -= file.logicalSize;
  block.fileCount -= file.fileCount;
  if (block.size < 0) block.size = 0;
  if (block.logicalSize < 0) block.logicalSize = 0;
  if (block.fileCount < 0) block.fileCount = 0;
}

/// The largest files still present under [root].
///
/// Folded "smaller files" blocks are not files, so a stopped scan uses this
/// instead of the list the walker was keeping.
List<LargeFile> largestFromTree(FileNode root, {int limit = largestFileLimit}) {
  final keeper = LargestKeeper(limit: limit);
  void walk(FileNode node, {required bool insidePackage}) {
    for (final child in node.children) {
      if (child.synthetic) continue;
      final packaged = insidePackage || child.grouped;
      if (!child.isDirectory && !insidePackage && !child.duplicate) {
        keeper.consider(
          name: child.name,
          path: child.path,
          size: child.size,
          logicalSize: child.logicalSize,
          kind: child.kind,
          isDirectory: false,
        );
      }
      if (child.grouped && !insidePackage && child.size > 0) {
        keeper.consider(
          name: child.name,
          path: child.path,
          size: child.size,
          logicalSize: child.logicalSize,
          kind: child.kind,
          isDirectory: true,
          fileCount: child.fileCount,
        );
      }
      if (child.isDirectory) walk(child, insidePackage: packaged);
    }
  }

  walk(root, insidePackage: false);
  return keeper.finish();
}
