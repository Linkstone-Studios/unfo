import '../format.dart';
import '../paths.dart';
import 'file_kind.dart';

class FileNode {
  FileNode({
    required this.name,
    required this.path,
    required this.isDirectory,
    required this.size,
    required this.fileCount,
    required this.skipCount,
    required this.kind,
    required this.dominantKind,
    required this.children,
    this.logicalSize = 0,
    this.allocated = 0,
    this.duplicate = false,
    this.synthetic = false,
    this.grouped = false,
    this.modified,
  });

  final String name;
  final String path;
  final bool isDirectory;

  /// Unique allocated bytes added to the parent. Zero for a hard link that
  /// was already counted, and for a directory that is only a name.
  int size;

  /// Logical length of a file, or the sum of logical lengths under a directory.
  /// A duplicate stores its own length here and contributes nothing upward.
  int logicalSize;

  /// Allocated size of this file even when [size] is zero because the inode
  /// was already counted. Directories leave this at zero and use [size].
  final int allocated;

  final bool duplicate;
  final bool synthetic;
  final bool grouped;

  /// When this file or package was last changed, in UTC. Folded blocks and
  /// folders that are only containers leave this null.
  final DateTime? modified;
  int fileCount;
  int skipCount;
  final FileKind kind;
  FileKind dominantKind;
  final List<FileNode> children;

  bool get hasChildren => children.isNotEmpty;

  /// Bytes to show and to match in a size query.
  int get shownBytes {
    if (duplicate) {
      if (allocated > 0) return allocated;
      if (logicalSize > 0) return logicalSize;
    }
    return size;
  }

  /// Logical bytes this node adds to its parent.
  int get contributedLogical => duplicate ? 0 : logicalSize;

  bool get isLogicallyEmpty => logicalSize <= 0 && shownBytes <= 0;
}

/// Path passed to the file manager. Grouped blocks stand for many files, so
/// the action applies to the folder that contains them.
String actionablePath(FileNode node) {
  if (!node.synthetic) return node.path;
  return parentPath(node.path) ?? node.path;
}

/// How a block's size should read. Allocated space is the figure that matches
/// the map. The logical length is added when the two differ.
String spaceLabel(FileNode node) {
  if (node.duplicate) {
    return '${formatBytes(node.shownBytes)} hard link, already counted';
  }
  if (node.logicalSize > 0 && node.logicalSize != node.size) {
    return '${formatBytes(node.size)} on disk · ${formatBytes(node.logicalSize)}';
  }
  return formatBytes(node.size);
}

/// Kind used to color a block. Apps and caches keep their own color.
FileKind displayKind(FileNode node) {
  if (node.kind == FileKind.application || node.kind == FileKind.cache) {
    return node.kind;
  }
  if (node.isDirectory) {
    return node.dominantKind == FileKind.folder
        ? FileKind.folder
        : node.dominantKind;
  }
  return node.kind;
}

String describeNode(FileNode node) {
  if (node.synthetic) {
    final count = node.fileCount;
    return 'Grouped ${formatCount(count)} ${count == 1 ? 'item' : 'items'}';
  }
  if (node.duplicate) {
    return node.isDirectory ? 'Already counted' : 'Hard link';
  }
  if (node.kind == FileKind.application) return 'App';
  if (node.kind == FileKind.cache) return 'Cache';
  if (node.grouped) return 'Package';
  if (!node.isDirectory) return kindLabel(node.kind);
  if (node.dominantKind == FileKind.folder ||
      node.dominantKind == FileKind.other) {
    return 'Folder';
  }
  return 'Folder · mostly ${kindLabel(node.dominantKind).toLowerCase()}';
}

FileKind computeDominant(FileNode node) {
  if (!node.isDirectory) return node.kind;
  final totals = <FileKind, int>{};
  for (final child in node.children) {
    final kind = _rolledKind(child);
    if (kind == FileKind.folder) continue;
    totals.update(
      kind,
      (value) => value + child.size,
      ifAbsent: () => child.size,
    );
  }
  var best = FileKind.folder;
  var bestSize = -1;
  for (final entry in totals.entries) {
    if (entry.value > bestSize) {
      best = entry.key;
      bestSize = entry.value;
    }
  }
  return best;
}

FileKind _rolledKind(FileNode child) {
  if (child.kind == FileKind.application || child.kind == FileKind.cache) {
    return child.kind;
  }
  if (child.isDirectory) return child.dominantKind;
  return child.kind;
}
