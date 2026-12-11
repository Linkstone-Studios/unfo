import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../models/large_file.dart';
import '../paths.dart';
import '../platform/host_actions.dart';
import '../platform/trash_holding.dart';
import '../scan/scan_worker.dart';
import '../search/search.dart';

enum SideView { folder, largest }

class ScanController extends ChangeNotifier {
  FileNode? root;
  FileNode? current;
  List<FileNode> stack = [];
  FileNode? selected;
  FileNode? hovered;
  String query = '';
  SearchSnapshot? snapshot;
  bool scanning = false;
  bool stoppedEarly = false;
  bool trashing = false;
  String? error;
  String? statusPath;
  int filesSeen = 0;
  int bytesSeen = 0;
  int skippedSeen = 0;
  int linksSeen = 0;
  List<String> skipSamples = [];
  VolumeSpace? volume;
  int? trashHolding;
  List<LargeFile> largest = [];
  SideView side = SideView.folder;
  String? highlightedPath;
  int navToken = 0;
  int dataToken = 0;

  final Map<String, FileNode> _parents = {};
  final Map<String, FileNode> _nodes = {};
  Isolate? _isolate;
  ReceivePort? _events;
  StreamSubscription<dynamic>? _eventsSub;
  Completer<void>? _completer;
  int _generation = 0;
  final _HoverSignal _hovers = _HoverSignal();
  Timer? _mapTimer;
  var _mapDirty = false;
  var _disposed = false;

  /// Hover moves the pointer across the map constantly. It has its own signal
  /// so the rest of the window does not rebuild on every tile.
  Listenable get hoverListenable => _hovers;

  bool get canGoUp => stack.length > 1;

  Future<void> scan(String requested) async {
    final path = _normalize(requested);
    _generation++;
    final generation = _generation;
    _cancelMapTimer();
    _mapDirty = false;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    await _eventsSub?.cancel();
    _events?.close();
    _events = null;
    _eventsSub = null;
    _finishCompleter();

    scanning = true;
    stoppedEarly = false;
    error = null;
    statusPath = path;
    filesSeen = 0;
    bytesSeen = 0;
    skippedSeen = 0;
    linksSeen = 0;
    skipSamples = [];
    volume = null;
    largest = [];
    side = SideView.folder;
    highlightedPath = null;
    snapshot = null;
    selected = null;
    hovered = null;
    _prepareRoot(path);
    trashHolding = null;
    notifyListeners();
    unawaited(_loadVolume(generation, path));
    unawaited(_loadTrash(generation));

    final completer = Completer<void>();
    _completer = completer;
    final events = ReceivePort();
    _events = events;
    _eventsSub = events.listen((message) => _onMessage(generation, message));
    try {
      _isolate = await Isolate.spawn(
        scanIsolate,
        ScanStart(path, events.sendPort),
        onError: events.sendPort,
        debugName: 'unfo-scan',
      );
    } catch (error) {
      _fail(generation, '$error');
    }
    return completer.future;
  }

  Future<void> cancelScan() async {
    if (!scanning) return;
    _generation++;
    _cancelMapTimer();
    scanning = false;
    stoppedEarly = true;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    await _eventsSub?.cancel();
    _events?.close();
    _eventsSub = null;
    _events = null;
    _publishMap();
    final currentRoot = root;
    if (currentRoot != null) {
      largest = largestFromTree(currentRoot);
      _stampLargest(largest);
      if (largest.isNotEmpty) side = SideView.largest;
    }
    _refreshSearch();
    _finishCompleter();
    notifyListeners();
  }

  /// Drops the open folder and any scan still running, back to the start screen.
  Future<void> closeScan() async {
    _generation++;
    _cancelMapTimer();
    _mapDirty = false;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    await _eventsSub?.cancel();
    _events?.close();
    _eventsSub = null;
    _events = null;
    scanning = false;
    stoppedEarly = false;
    trashing = false;
    error = null;
    statusPath = null;
    filesSeen = 0;
    bytesSeen = 0;
    skippedSeen = 0;
    linksSeen = 0;
    skipSamples = [];
    volume = null;
    trashHolding = null;
    largest = [];
    side = SideView.folder;
    highlightedPath = null;
    snapshot = null;
    selected = null;
    hovered = null;
    query = '';
    root = null;
    current = null;
    stack = [];
    _parents.clear();
    _nodes.clear();
    navToken++;
    dataToken++;
    _finishCompleter();
    notifyListeners();
  }

  void setQuery(String value) {
    if (query == value) return;
    query = value;
    _refreshSearch();
    notifyListeners();
  }

  void select(FileNode? node) {
    if (selected?.path == node?.path && side == SideView.folder) return;
    selected = node;
    highlightedPath = node?.path;
    side = SideView.folder;
    notifyListeners();
  }

  void showFolder() {
    if (side == SideView.folder) return;
    side = SideView.folder;
    notifyListeners();
  }

  void showLargest() {
    if (side == SideView.largest) return;
    side = SideView.largest;
    notifyListeners();
  }

  /// The large file currently chosen in the list, if that row is still there.
  LargeFile? get highlightedFile {
    final path = highlightedPath;
    if (path == null) return null;
    for (final file in largest) {
      if (file.path == path) return file;
    }
    return null;
  }

  /// Selects [file] on the map when the scan still has that node.
  ///
  /// A file folded into a crowded folder focuses the folder that contains it.
  void showLargeFile(LargeFile file) {
    highlightedPath = file.path;
    side = SideView.largest;
    final node = _nodes[file.path];
    if (node != null) {
      final parent = _parents[node.path];
      if (parent != null && current?.path != parent.path) {
        _setStack(_chain(parent), clearSelection: false);
      }
      selected = node;
      notifyListeners();
      return;
    }
    var path = parentPath(file.path);
    while (path != null) {
      final ancestor = _nodes[path];
      if (ancestor != null && ancestor.isDirectory) {
        _setStack(_chain(ancestor), clearSelection: true);
        notifyListeners();
        return;
      }
      path = parentPath(path);
    }
    notifyListeners();
  }

  void hover(FileNode? node) {
    if (hovered?.path == node?.path) return;
    hovered = node;
    _hovers.ping();
  }

  void focus(FileNode node) {
    if (!node.isDirectory) {
      select(node);
      return;
    }
    if (current?.path == node.path) return;
    _setStack(_chain(node));
    side = SideView.folder;
    notifyListeners();
  }

  void goUp() {
    if (stack.length <= 1) return;
    _setStack(stack.sublist(0, stack.length - 1));
    side = SideView.folder;
    notifyListeners();
  }

  void jumpTo(int index) {
    if (index < 0 || index >= stack.length - 1) return;
    _setStack(stack.sublist(0, index + 1));
    side = SideView.folder;
    notifyListeners();
  }

  void showHit(FileNode node) {
    final parent = _parents[node.path];
    if (parent != null && current?.path != parent.path) {
      _setStack(_chain(parent), clearSelection: false);
    }
    selected = node;
    highlightedPath = node.path;
    side = SideView.folder;
    notifyListeners();
  }

  /// Moves a listed file to the Trash, including one the map folded away.
  Future<String?> moveLargeToTrash(LargeFile file) {
    final node = _nodes[file.path];
    if (node != null && !node.synthetic) return moveNodeToTrash(node);
    return _moveMissingToTrash(file);
  }

  Future<String?> moveNodeToTrash(FileNode node) async {
    if (isDiskRoot(node.path)) {
      return 'Unfo will not move an entire disk to the $trashLabel.';
    }
    if (node.synthetic) {
      return 'Those files are still in this folder. The largest ones are on the map on their own.';
    }
    trashing = true;
    notifyListeners();
    try {
      await moveToTrash(node.path);
      final type = FileSystemEntity.typeSync(node.path, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        return 'The item is still on disk, so the map was left unchanged.';
      }
      _detach(node);
      final volumePath = root?.path;
      if (volumePath != null) unawaited(_loadVolume(_generation, volumePath));
      unawaited(_loadTrash(_generation));
      return null;
    } on PlatformException catch (error) {
      return error.message ?? 'Could not move that item to the $trashLabel.';
    } on StateError catch (error) {
      return error.message;
    } catch (error) {
      return error.toString();
    } finally {
      trashing = false;
      notifyListeners();
    }
  }

  Future<String?> _moveMissingToTrash(LargeFile file) async {
    if (isDiskRoot(file.path)) {
      return 'Unfo will not move an entire disk to the $trashLabel.';
    }
    trashing = true;
    notifyListeners();
    try {
      await moveToTrash(file.path);
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        return 'The item is still on disk, so the map was left unchanged.';
      }
      _dropLarge(file);
      _releaseFolded(file);
      final volumePath = root?.path;
      if (volumePath != null) unawaited(_loadVolume(_generation, volumePath));
      unawaited(_loadTrash(_generation));
      return null;
    } on PlatformException catch (error) {
      return error.message ?? 'Could not move that item to the $trashLabel.';
    } on StateError catch (error) {
      return error.message;
    } catch (error) {
      return error.toString();
    } finally {
      trashing = false;
      notifyListeners();
    }
  }

  void _dropLarge(LargeFile file) {
    largest = [
      for (final item in largest)
        if (item.path != file.path) item,
    ];
    if (highlightedPath == file.path) highlightedPath = null;
    if (selected?.path == file.path) selected = null;
  }

  /// A folded file is not a block of its own. Its bytes sit in the nearest
  /// synthetic block, and in every folder above that block.
  void _releaseFolded(LargeFile file) {
    final block = foldedBlock(file, (path) => _nodes[path]);
    if (block == null) return;
    reduceSynthetic(block, file);
    final owner = _parents[block.path];
    if (owner == null) {
      dataToken++;
      return;
    }
    var node = owner;
    while (true) {
      node.size -= file.size;
      node.logicalSize -= file.logicalSize;
      node.fileCount -= file.fileCount;
      if (node.size < 0) node.size = 0;
      if (node.logicalSize < 0) node.logicalSize = 0;
      if (node.fileCount < 0) node.fileCount = 0;
      node.dominantKind = computeDominant(node);
      final next = _parents[node.path];
      if (next == null) break;
      node = next;
    }
    dataToken++;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelMapTimer();
    _hovers.dispose();
    _isolate?.kill(priority: Isolate.immediate);
    _eventsSub?.cancel();
    _events?.close();
    _finishCompleter();
    super.dispose();
  }

  void _prepareRoot(String path) {
    final absolute = _normalize(path);
    final node = FileNode(
      name: scanRootName(absolute),
      path: absolute,
      isDirectory: true,
      size: 0,
      fileCount: 0,
      skipCount: 0,
      kind: kindForName(basename(absolute), isDirectory: true),
      dominantKind: FileKind.folder,
      children: [],
    );
    root = node;
    current = node;
    stack = [node];
    _parents.clear();
    _nodes.clear();
    dataToken++;
  }

  void _onMessage(int generation, Object? message) {
    if (generation != _generation) return;
    if (message is List && message.isNotEmpty) {
      _fail(generation, message.first.toString());
      return;
    }
    if (message is ScanProgressMessage) {
      statusPath = message.path;
      filesSeen = message.files;
      bytesSeen = message.bytes;
      skippedSeen = message.skipped;
      linksSeen = message.links;
      notifyListeners();
      return;
    }
    if (message is ScanChildMessage) {
      _addChild(message.node);
      return;
    }
    if (message is ScanDoneMessage) {
      _cancelMapTimer();
      final currentRoot = root;
      if (currentRoot != null) {
        currentRoot.skipCount = message.skipped;
        _settleRoot(currentRoot);
        _reindexFromRoot();
      }
      _mapDirty = false;
      linksSeen = message.links;
      skippedSeen = message.skipped;
      filesSeen = message.files;
      bytesSeen = message.bytes;
      skipSamples = message.samples;
      largest = message.largest;
      if (largest.isNotEmpty) side = SideView.largest;
      scanning = false;
      unawaited(_loadTrash(generation));
      statusPath = null;
      dataToken++;
      _refreshSearch();
      _finishCompleter();
      notifyListeners();
      return;
    }
    if (message is ScanFailedMessage) {
      _fail(generation, message.message);
    }
  }

  void _addChild(FileNode child) {
    final currentRoot = root;
    if (currentRoot == null) return;
    currentRoot.children.add(child);
    currentRoot.size += child.size;
    currentRoot.logicalSize += child.contributedLogical;
    currentRoot.fileCount += child.fileCount;
    currentRoot.skipCount += child.skipCount;
    _index(child, currentRoot);
    _mapDirty = true;
    _scheduleMap();
  }

  /// A flat folder can deliver thousands of files. Sorting and laying out the
  /// map on each one stalls the pointer, so the picture catches up in batches.
  void _scheduleMap() {
    if (_mapTimer != null || _disposed) return;
    _mapTimer = Timer(const Duration(milliseconds: 64), _flushMap);
  }

  void _flushMap() {
    _mapTimer = null;
    if (_disposed) return;
    _publishMap();
    notifyListeners();
  }

  void _publishMap() {
    if (!_mapDirty) return;
    final currentRoot = root;
    if (currentRoot != null) _settleRoot(currentRoot);
    _mapDirty = false;
    dataToken++;
  }

  void _cancelMapTimer() {
    _mapTimer?.cancel();
    _mapTimer = null;
  }

  void _settleRoot(FileNode node) {
    if (node.children.length > crowdedChildLimit) {
      collapseCrowdedChildren(node);
      _reindexFromRoot();
    } else {
      node.children.sort((a, b) => b.size.compareTo(a.size));
    }
    node.dominantKind = computeDominant(node);
  }

  void _fail(int generation, String message) {
    if (generation != _generation || !scanning) return;
    _cancelMapTimer();
    _publishMap();
    scanning = false;
    error = message.replaceFirst('ScanException: ', '');
    final currentRoot = root;
    if (currentRoot == null || currentRoot.children.isEmpty) {
      root = null;
      current = null;
      stack = [];
      _parents.clear();
      _nodes.clear();
      largest = [];
    } else {
      stoppedEarly = true;
      largest = largestFromTree(currentRoot);
      _stampLargest(largest);
      if (largest.isNotEmpty) side = SideView.largest;
    }
    _refreshSearch();
    _finishCompleter();
    notifyListeners();
  }

  Future<void> _loadTrash(int generation) async {
    final bytes = await measureTrashHolding(near: root?.path);
    if (_disposed || generation != _generation) return;
    trashHolding = bytes;
    notifyListeners();
  }

  Future<void> _loadVolume(int generation, String path) async {
    final space = await volumeSpace(path);
    if (generation != _generation) return;
    volume = space;
    notifyListeners();
  }

  void _setStack(List<FileNode> next, {bool clearSelection = true}) {
    stack = next;
    current = next.last;
    final hadHover = hovered != null;
    hovered = null;
    if (clearSelection) selected = null;
    navToken++;
    _refreshSearch();
    if (hadHover) _hovers.ping();
  }

  List<FileNode> _chain(FileNode node) {
    final chain = <FileNode>[node];
    var cursor = _parents[node.path];
    while (cursor != null) {
      chain.add(cursor);
      cursor = _parents[cursor.path];
    }
    return chain.reversed.toList();
  }

  void _reindexFromRoot() {
    final currentRoot = root;
    _parents.clear();
    _nodes.clear();
    if (currentRoot == null) return;
    _nodes[currentRoot.path] = currentRoot;
    for (final child in currentRoot.children) {
      _index(child, currentRoot);
    }
  }

  void _index(FileNode node, FileNode parent) {
    _parents[node.path] = parent;
    _nodes[node.path] = node;
    for (final child in node.children) {
      _index(child, node);
    }
  }

  void _detach(FileNode node) {
    final parent = _parents[node.path];
    hovered = null;
    if (parent == null) {
      root = null;
      current = null;
      stack = [];
      selected = null;
      snapshot = null;
      _parents.clear();
      navToken++;
      dataToken++;
      return;
    }
    parent.children.remove(node);
    _subtract(parent, node);
    _drop(node);
    final highlighted = highlightedPath;
    if (highlighted == node.path ||
        (highlighted != null && isUnder(node.path, highlighted))) {
      highlightedPath = null;
    }
    largest = [
      for (final file in largest)
        if (file.path != node.path && !isUnder(node.path, file.path)) file,
    ];
    final inside =
        current != null &&
        (current!.path == node.path || isUnder(node.path, current!.path));
    stack.removeWhere(
      (entry) => entry.path == node.path || isUnder(node.path, entry.path),
    );
    if (stack.isEmpty && root != null) stack = [root!];
    if (inside) current = stack.isNotEmpty ? stack.last : root;
    if (selected != null &&
        (selected!.path == node.path || isUnder(node.path, selected!.path))) {
      selected = null;
    }
    navToken++;
    dataToken++;
    _refreshSearch();
  }

  void _subtract(FileNode parent, FileNode removed) {
    var node = parent;
    while (true) {
      node.size -= removed.size;
      node.logicalSize -= removed.contributedLogical;
      node.fileCount -= removed.fileCount;
      node.skipCount -= removed.skipCount;
      if (node.size < 0) node.size = 0;
      if (node.logicalSize < 0) node.logicalSize = 0;
      if (node.fileCount < 0) node.fileCount = 0;
      if (node.skipCount < 0) node.skipCount = 0;
      node.dominantKind = computeDominant(node);
      final next = _parents[node.path];
      if (next == null) break;
      node = next;
    }
  }

  void _drop(FileNode node) {
    _parents.remove(node.path);
    _nodes.remove(node.path);
    for (final child in node.children) {
      _drop(child);
    }
  }

  void _stampLargest(List<LargeFile> files) {
    for (final file in files) {
      if (file.modified != null) continue;
      try {
        file.modified = FileStat.statSync(file.path).modified;
      } catch (_) {
        file.modified = null;
      }
    }
  }

  void _refreshSearch() {
    final scope = current;
    if (scope == null || query.trim().isEmpty) {
      snapshot = null;
      return;
    }
    snapshot = searchTree(
      scope: scope,
      scanSize: root?.size ?? scope.size,
      rawQuery: query,
    );
  }

  void _finishCompleter() {
    final completer = _completer;
    _completer = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  String _normalize(String path) {
    var absolute = Directory(path).absolute.path;
    if (absolute.length > 3 &&
        (absolute.endsWith('/') || absolute.endsWith(r'\'))) {
      absolute = absolute.substring(0, absolute.length - 1);
    }
    return absolute;
  }
}

class _HoverSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}
