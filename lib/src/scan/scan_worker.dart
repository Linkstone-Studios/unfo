import 'dart:io';
import 'dart:isolate';

import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../models/large_file.dart';
import '../paths.dart';
import '../platform/bulk_dir.dart';
import '../platform/file_identity.dart';

/// A directory keeps at most this many children. The rest become one block.
const crowdedChildLimit = 400;

class ScanProgressMessage {
  ScanProgressMessage({
    required this.path,
    required this.files,
    required this.bytes,
    required this.skipped,
    required this.links,
  });

  final String path;
  final int files;
  final int bytes;
  final int skipped;
  final int links;
}

class ScanChildMessage {
  ScanChildMessage(this.node);
  final FileNode node;
}

class ScanDoneMessage {
  ScanDoneMessage({
    required this.links,
    required this.skipped,
    required this.samples,
    required this.files,
    required this.bytes,
    required this.largest,
  });

  final int links;
  final int skipped;
  final List<String> samples;
  final int files;
  final int bytes;
  final List<LargeFile> largest;
}

class ScanFailedMessage {
  ScanFailedMessage(this.message);
  final String message;
}

class ScanStart {
  ScanStart(this.path, this.port);
  final String path;
  final SendPort port;
}

class ScanOutcome {
  ScanOutcome({
    required this.root,
    required this.links,
    required this.skipped,
    required this.samples,
    required this.files,
    required this.bytes,
    required this.largest,
  });

  final FileNode root;
  final int links;
  final int skipped;
  final List<String> samples;
  final int files;
  final int bytes;
  final List<LargeFile> largest;
}

class ScanException implements Exception {
  ScanException(this.message);
  final String message;

  @override
  String toString() => message;
}

typedef FileMeasure = FileIdentity? Function(String path);

/// Remembers device/inode pairs for the whole walk. A directory is entered
/// once. A file's allocated bytes are added once. Firmlinks and hard links
/// share an inode, so the second path does not add the same bytes again.
class ScanLedger {
  final Set<String> _directories = {};
  final Set<String> _files = {};

  static String _key(int device, int inode) => '$device:$inode';

  /// True when this directory should be walked.
  bool claimDirectory(FileIdentity? id) {
    if (id == null || !id.canDedupe) return true;
    return _directories.add(_key(id.device, id.inode));
  }

  /// True when this file's allocated bytes should be added.
  bool claimFile(FileIdentity? id) {
    if (id == null || !id.canDedupe) return true;
    return _files.add(_key(id.device, id.inode));
  }
}

Future<void> scanIsolate(ScanStart start) async {
  try {
    final outcome = await scanPath(
      start.path,
      onProgress: start.port.send,
      onChild: (node) => start.port.send(ScanChildMessage(node)),
    );
    start.port.send(
      ScanDoneMessage(
        links: outcome.links,
        skipped: outcome.skipped,
        samples: outcome.samples,
        files: outcome.files,
        bytes: outcome.bytes,
        largest: outcome.largest,
      ),
    );
  } catch (error) {
    start.port.send(ScanFailedMessage('$error'));
  }
}

/// Walks [requested]. A custom [measure] forces one stat per file, which is
/// how tests pin sizes. macOS otherwise reads each directory in one call.
Future<ScanOutcome> scanPath(
  String requested, {
  void Function(ScanProgressMessage message)? onProgress,
  void Function(FileNode node)? onChild,
  FileMeasure? measure,
  int childLimit = crowdedChildLimit,
}) async {
  final path = _absolute(requested);
  final read = measure ?? measurePath;
  final bulk = measure == null && Platform.isMacOS;
  final ledger = ScanLedger();
  final largest = LargestKeeper();
  final counters = _Counters()..current = path;
  ledger.claimDirectory(_identity(path, read));
  final root = FileNode(
    name: scanRootName(path),
    path: path,
    isDirectory: true,
    size: 0,
    fileCount: 0,
    skipCount: 0,
    kind: kindForName(basename(path), isDirectory: true),
    dominantKind: FileKind.folder,
    children: [],
  );
  _emit(counters, onProgress, force: true);
  await _fill(
    root,
    ledger,
    counters,
    onProgress,
    onChild,
    path,
    read,
    childLimit,
    largest,
    bulk: bulk,
    holdChildren: true,
    rootLevel: true,
    insidePackage: false,
  );
  _emit(counters, onProgress, force: true);
  final files = largest.finish();
  _stampModified(files);
  return ScanOutcome(
    root: root,
    links: counters.links,
    skipped: counters.skipped,
    samples: counters.samples,
    files: counters.files,
    bytes: counters.bytes,
    largest: files,
  );
}

void _stampModified(List<LargeFile> files) {
  for (final file in files) {
    try {
      file.modified = FileStat.statSync(file.path).modified;
    } catch (_) {
      file.modified = null;
    }
  }
}

/// Keeps the largest children and folds the rest into one block so a wide
/// folder does not stay in memory as one node per file.
void collapseCrowdedChildren(FileNode node, {int limit = crowdedChildLimit}) {
  if (limit < 2 || node.children.length <= limit) return;
  final sorted = [...node.children]..sort((a, b) => b.size.compareTo(a.size));
  final keep = limit - 1;
  final kept = sorted.sublist(0, keep);
  final rest = sorted.sublist(keep);
  var size = 0;
  var logical = 0;
  var files = 0;
  var skips = 0;
  for (final child in rest) {
    size += child.size;
    logical += child.contributedLogical;
    files += child.fileCount;
    skips += child.skipCount;
  }
  kept.add(
    _smallerFiles(
      parent: node.path,
      size: size,
      logical: logical,
      files: files,
      skips: skips,
    ),
  );
  kept.sort((a, b) => b.size.compareTo(a.size));
  node.children
    ..clear()
    ..addAll(kept);
}

String scanRootName(String path) {
  if (path == '/' || path == r'\') {
    return Platform.isMacOS ? 'Startup disk' : 'Disk';
  }
  if (RegExp(r'^[A-Za-z]:\\?$').hasMatch(path)) return path;
  final name = basename(path);
  return name.isEmpty ? path : name;
}

String _absolute(String path) {
  var absolute = Directory(path).absolute.path;
  if (absolute.length > 3 &&
      (absolute.endsWith('/') || absolute.endsWith(r'\'))) {
    absolute = absolute.substring(0, absolute.length - 1);
  }
  return absolute;
}

Future<void> _fill(
  FileNode node,
  ScanLedger ledger,
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress,
  void Function(FileNode node)? onChild,
  String scanRoot,
  FileMeasure measure,
  int childLimit,
  LargestKeeper largest, {
  required bool bulk,
  required bool holdChildren,
  required bool rootLevel,
  required bool insidePackage,
}) async {
  if (_isVirtual(node.path, scanRoot)) {
    _skip(counters, node.path);
    node.skipCount = 1;
    return;
  }

  final keeper = holdChildren ? _ChildKeeper(childLimit) : null;
  if (bulk) {
    try {
      final listed = listDirectoryBulk(node.path);
      if (listed != null) {
        _orderVolumeRoot(listed, scanRoot, node.path);
        for (final entry in listed) {
          final child = await _nodeFromBulk(
            entry,
            node.path,
            ledger,
            counters,
            onProgress,
            scanRoot,
            measure,
            childLimit,
            largest,
            bulk: true,
            holdChildren: holdChildren,
            insidePackage: insidePackage,
          );
          if (child == null) continue;
          _account(node, child, keeper);
          if (rootLevel) onChild?.call(child);
        }
        _finishNode(node, keeper);
        return;
      }
    } on FileSystemException catch (error) {
      if (rootLevel) throw ScanException(_accessMessage(node.path, error));
      _skip(counters, node.path);
      node.skipCount += 1;
      return;
    }
  }

  final List<FileSystemEntity> entries;
  try {
    entries = await _list(node.path, scanRoot, counters, onProgress);
  } on FileSystemException catch (error) {
    if (rootLevel) throw ScanException(_accessMessage(node.path, error));
    _skip(counters, node.path);
    node.skipCount += 1;
    return;
  }

  for (final entity in entries) {
    final child = entity is Directory
        ? await _scanDirectory(
            entity.path,
            ledger,
            counters,
            onProgress,
            scanRoot,
            measure,
            childLimit,
            largest,
            bulk: false,
            holdChildren: holdChildren,
            insidePackage: insidePackage,
          )
        : _nodeFromListed(
            entity,
            ledger,
            counters,
            onProgress,
            measure,
            largest,
            insidePackage: insidePackage,
          );
    if (child == null) continue;
    _account(node, child, keeper);
    if (rootLevel) onChild?.call(child);
  }
  _finishNode(node, keeper);
}

Future<List<FileSystemEntity>> _list(
  String path,
  String scanRoot,
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress,
) async {
  final entries = <FileSystemEntity>[];
  await for (final entity in Directory(path).list(followLinks: false)) {
    entries.add(entity);
    if (entries.length % 200 == 0) {
      counters.current = path;
      _emit(counters, onProgress);
    }
  }
  if (Platform.isMacOS && scanRoot == '/' && path == '/') {
    entries.sort((a, b) {
      final aLate = a.path == '/System' ? 1 : 0;
      final bLate = b.path == '/System' ? 1 : 0;
      return aLate.compareTo(bLate);
    });
  }
  return entries;
}

FileNode? _nodeFromListed(
  FileSystemEntity entity,
  ScanLedger ledger,
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress,
  FileMeasure measure,
  LargestKeeper largest, {
  required bool insidePackage,
}) {
  if (entity is Link) {
    counters.links++;
    return null;
  }
  if (entity is! File) {
    _skip(counters, entity.path);
    return null;
  }
  counters.current = entity.path;
  final id = _identity(entity.path, measure);
  final int logical;
  final int allocated;
  if (id != null) {
    logical = id.logicalBytes;
    allocated = id.allocatedBytes;
  } else {
    try {
      logical = entity.lengthSync();
    } on FileSystemException {
      _skip(counters, entity.path);
      return null;
    }
    allocated = logical;
  }
  return _fileNode(
    name: basename(entity.path),
    path: entity.path,
    id: id,
    logical: logical,
    allocated: allocated,
    ledger: ledger,
    counters: counters,
    onProgress: onProgress,
    largest: largest,
    insidePackage: insidePackage,
  );
}

Future<FileNode?> _nodeFromBulk(
  BulkEntry entry,
  String parent,
  ScanLedger ledger,
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress,
  String scanRoot,
  FileMeasure measure,
  int childLimit,
  LargestKeeper largest, {
  required bool bulk,
  required bool holdChildren,
  required bool insidePackage,
}) async {
  final path = _join(parent, entry.name);
  counters.current = path;
  if (entry.failed || entry.kind == BulkKind.other) {
    _skip(counters, path);
    return null;
  }
  if (entry.kind == BulkKind.link) {
    counters.links++;
    return null;
  }
  if (entry.kind == BulkKind.file) {
    return _fileNode(
      name: entry.name,
      path: path,
      id: FileIdentity(
        device: entry.device,
        inode: entry.inode,
        allocatedBytes: entry.allocatedBytes,
        logicalBytes: entry.logicalBytes,
        modified: entry.modified,
      ),
      logical: entry.logicalBytes,
      allocated: entry.allocatedBytes,
      ledger: ledger,
      counters: counters,
      onProgress: onProgress,
      largest: largest,
      insidePackage: insidePackage,
    );
  }
  return _scanDirectory(
    path,
    ledger,
    counters,
    onProgress,
    scanRoot,
    measure,
    childLimit,
    largest,
    bulk: bulk,
    holdChildren: holdChildren,
    insidePackage: insidePackage,
    known: FileIdentity(
      device: entry.device,
      inode: entry.inode,
      allocatedBytes: entry.allocatedBytes,
      logicalBytes: entry.logicalBytes,
      modified: entry.modified,
    ),
  );
}

FileNode _fileNode({
  required String name,
  required String path,
  required FileIdentity? id,
  required int logical,
  required int allocated,
  required ScanLedger ledger,
  required _Counters counters,
  required void Function(ScanProgressMessage message)? onProgress,
  required LargestKeeper largest,
  required bool insidePackage,
}) {
  final counted = ledger.claimFile(id);
  final duplicate = !counted && id != null && id.canDedupe;
  counters.files++;
  counters.bytes += duplicate ? 0 : allocated;
  _emit(counters, onProgress);
  final kind = kindForName(name, isDirectory: false);
  final node = FileNode(
    name: name,
    path: path,
    isDirectory: false,
    size: duplicate ? 0 : allocated,
    logicalSize: logical,
    allocated: allocated,
    duplicate: duplicate,
    fileCount: 1,
    skipCount: 0,
    kind: kind,
    dominantKind: kind,
    children: [],
    modified: id?.modified,
  );
  if (!insidePackage) {
    largest.consider(
      name: name,
      path: path,
      size: node.size,
      logicalSize: logical,
      kind: kind,
      isDirectory: false,
      modified: node.modified,
    );
  }
  return node;
}

Future<FileNode?> _scanDirectory(
  String path,
  ScanLedger ledger,
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress,
  String scanRoot,
  FileMeasure measure,
  int childLimit,
  LargestKeeper largest, {
  required bool bulk,
  required bool holdChildren,
  required bool insidePackage,
  FileIdentity? known,
}) async {
  final id = known ?? _identity(path, measure);
  if (!ledger.claimDirectory(id)) return null;
  final name = basename(path);
  final grouped = path != scanRoot && isOpaquePackage(name);
  final node = FileNode(
    name: name.isEmpty ? path : name,
    path: path,
    isDirectory: true,
    size: 0,
    fileCount: 0,
    skipCount: 0,
    kind: kindForName(name, isDirectory: true),
    dominantKind: FileKind.folder,
    children: [],
    grouped: grouped,
    modified: id?.modified,
  );
  counters.current = path;
  _emit(counters, onProgress);
  await _fill(
    node,
    ledger,
    counters,
    onProgress,
    null,
    scanRoot,
    measure,
    childLimit,
    largest,
    bulk: bulk,
    holdChildren: holdChildren && !grouped,
    rootLevel: false,
    insidePackage: insidePackage || grouped,
  );
  if (grouped && !insidePackage && node.size > 0) {
    largest.consider(
      name: node.name,
      path: node.path,
      size: node.size,
      logicalSize: node.logicalSize,
      kind: node.kind,
      isDirectory: true,
      fileCount: node.fileCount,
      modified: node.modified,
    );
  }
  return node;
}

void _account(FileNode node, FileNode child, _ChildKeeper? keeper) {
  node.size += child.size;
  node.logicalSize += child.contributedLogical;
  node.fileCount += child.fileCount;
  node.skipCount += child.skipCount;
  keeper?.add(child);
}

void _finishNode(FileNode node, _ChildKeeper? keeper) {
  if (keeper != null) {
    node.children
      ..clear()
      ..addAll(keeper.finish(node.path));
  }
  node.dominantKind = computeDominant(node);
}

void _orderVolumeRoot(List<BulkEntry> entries, String scanRoot, String path) {
  if (!Platform.isMacOS || scanRoot != '/' || path != '/') return;
  entries.sort((a, b) {
    final aLate = a.name == 'System' ? 1 : 0;
    final bLate = b.name == 'System' ? 1 : 0;
    return aLate.compareTo(bLate);
  });
}

String _join(String parent, String name) {
  if (parent == '/') return '/$name';
  if (parent.endsWith('/') || parent.endsWith(r'\')) return '$parent$name';
  final separator = parent.contains(r'\') && !parent.contains('/') ? r'\' : '/';
  return '$parent$separator$name';
}

FileNode _smallerFiles({
  required String parent,
  required int size,
  required int logical,
  required int files,
  required int skips,
}) {
  return FileNode(
    name: 'Smaller files',
    path: groupedPath(parent),
    isDirectory: false,
    size: size,
    logicalSize: logical,
    allocated: size,
    fileCount: files,
    skipCount: skips,
    kind: FileKind.other,
    dominantKind: FileKind.other,
    children: [],
    synthetic: true,
  );
}

bool _isVirtual(String path, String scanRoot) {
  if (path == scanRoot) return false;
  return const {'/dev', '/proc', '/sys', '/net'}.contains(path);
}

FileIdentity? _identity(String path, FileMeasure measure) {
  try {
    return measure(path);
  } catch (_) {
    return null;
  }
}

void _skip(_Counters counters, String path) {
  counters.skipped++;
  if (counters.samples.length < 20) counters.samples.add(path);
}

void _emit(
  _Counters counters,
  void Function(ScanProgressMessage message)? onProgress, {
  bool force = false,
}) {
  if (onProgress == null) return;
  final now = DateTime.now();
  if (!force &&
      now.difference(counters.last) < const Duration(milliseconds: 120)) {
    return;
  }
  counters.last = now;
  onProgress(
    ScanProgressMessage(
      path: counters.current,
      files: counters.files,
      bytes: counters.bytes,
      skipped: counters.skipped,
      links: counters.links,
    ),
  );
}

String _accessMessage(String path, FileSystemException error) {
  final denied =
      error.osError?.errorCode == 13 ||
      error.message.toLowerCase().contains('permission');
  final hint = denied && Platform.isMacOS
      ? ' Grant Full Disk Access in System Settings if this folder is protected.'
      : '';
  final detail = error.osError?.message ?? error.message;
  return 'Could not read $path. $detail$hint';
}

class _Counters {
  int files = 0;
  int bytes = 0;
  int skipped = 0;
  int links = 0;
  String current = '';
  DateTime last = DateTime.fromMillisecondsSinceEpoch(0);
  final List<String> samples = [];
}

/// The largest children stay on the node. The rest fold into one block as
/// they arrive, so a wide folder does not allocate a node per file.
class _ChildKeeper {
  _ChildKeeper(this.limit);

  final int limit;
  final List<FileNode> _kept = [];
  var _overflow = false;
  var _tailSize = 0;
  var _tailLogical = 0;
  var _tailFiles = 0;
  var _tailSkips = 0;

  void add(FileNode child) {
    if (limit < 2) {
      _kept.add(child);
      return;
    }
    final cap = limit - 1;
    if (_kept.length < cap) {
      _kept.add(child);
      return;
    }
    var smallest = 0;
    for (var i = 1; i < _kept.length; i++) {
      if (_kept[i].size < _kept[smallest].size) smallest = i;
    }
    if (child.size <= _kept[smallest].size) {
      _fold(child);
      return;
    }
    _fold(_kept[smallest]);
    _kept[smallest] = child;
  }

  void _fold(FileNode child) {
    _overflow = true;
    _tailSize += child.size;
    _tailLogical += child.contributedLogical;
    _tailFiles += child.fileCount;
    _tailSkips += child.skipCount;
  }

  List<FileNode> finish(String parentPath) {
    if (_overflow) {
      _kept.add(
        _smallerFiles(
          parent: parentPath,
          size: _tailSize,
          logical: _tailLogical,
          files: _tailFiles,
          skips: _tailSkips,
        ),
      );
    }
    _kept.sort((a, b) => b.size.compareTo(a.size));
    return _kept;
  }
}
