import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../paths.dart';
import '../platform/host_actions.dart';
import '../scan/scan_worker.dart';
import '../search/search.dart';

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
  int navToken = 0;
  int dataToken = 0;

  final Map<String, FileNode> _parents = {};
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
    snapshot = null;
    selected = null;
    hovered = null;
    _prepareRoot(path);
    notifyListeners();
    unawaited(_loadVolume(generation, path));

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
    snapshot = null;
    selected = null;
    hovered = null;
    query = '';
    root = null;
    current = null;
    stack = [];
    _parents.clear();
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
    if (selected?.path == node?.path) return;
    selected = node;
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
    notifyListeners();
  }

  void goUp() {
    if (stack.length <= 1) return;
    _setStack(stack.sublist(0, stack.length - 1));
    notifyListeners();
  }

  void jumpTo(int index) {
    if (index < 0 || index >= stack.length - 1) return;
    _setStack(stack.sublist(0, index + 1));
    notifyListeners();
  }

  void showHit(FileNode node) {
    final parent = _parents[node.path];
    if (parent != null && current?.path != parent.path) {
      _setStack(_chain(parent), clearSelection: false);
    }
    selected = node;
    notifyListeners();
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
      scanning = false;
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
    } else {
      stoppedEarly = true;
    }
    _refreshSearch();
    _finishCompleter();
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
    if (currentRoot == null) return;
    for (final child in currentRoot.children) {
      _index(child, currentRoot);
    }
  }

  void _index(FileNode node, FileNode parent) {
    _parents[node.path] = parent;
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
    for (final child in node.children) {
      _drop(child);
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
