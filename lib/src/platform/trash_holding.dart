import 'dart:io';
import 'dart:isolate';

import 'file_identity.dart';
import 'xdg_trash.dart';

/// How to open the system Trash without emptying it.
class TrashOpen {
  const TrashOpen(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;
}

/// The command that shows the Trash for this platform.
TrashOpen trashOpenRequest({String? home}) {
  if (Platform.isWindows) {
    return const TrashOpen('explorer', ['shell:RecycleBinFolder']);
  }
  if (Platform.isMacOS) {
    final folder = home == null || home.isEmpty ? '' : '$home/.Trash';
    return TrashOpen('open', [folder]);
  }
  return const TrashOpen('xdg-open', ['trash:///']);
}

/// Opens the Trash, Recycle Bin, or freedesktop trash folder.
Future<void> openTrash() async {
  final request = trashOpenRequest(home: Platform.environment['HOME']);
  final result = await Process.run(request.executable, request.arguments);
  if (result.exitCode == 0 || Platform.isWindows && result.exitCode == 1) {
    return;
  }
  if (!Platform.isLinux) {
    throw StateError('Could not open the $trashName.');
  }
  final fallback = await Process.run('xdg-open', [defaultTrashRoot()]);
  if (fallback.exitCode != 0) {
    throw StateError('Could not open the Trash.');
  }
}

const trashName = 'Trash';

/// Startup-disk trash is `~/.Trash`. Another volume keeps its own.
String? macVolumeTrash({required String? mount, required int? uid}) {
  if (mount == null || mount.isEmpty || uid == null) return null;
  if (mount == '/' || mount == '/System/Volumes/Data') return null;
  return '$mount/.Trashes/$uid';
}

/// Bytes sitting in the Trash on this machine.
///
/// [near] adds the trash directory of that path's volume when it is not the
/// startup disk. A missing trash counts as empty. A failure returns null.
Future<int?> measureTrashHolding({String? near}) async {
  try {
    final paths = await _trashPaths(near);
    if (paths.isEmpty) return 0;
    return Isolate.run(() => sumAllocatedPaths(paths));
  } catch (_) {
    return null;
  }
}

Future<List<String>> _trashPaths(String? near) async {
  if (Platform.isWindows) {
    final drive = _windowsDrive(near) ?? _windowsDrive(_profile()) ?? 'C:';
    return ['$drive\\\$Recycle.Bin'];
  }
  if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    final paths = <String>[];
    if (home != null && home.isNotEmpty) paths.add('$home/.Trash');
    final mount = await _mount(near);
    final uid = _uid();
    final extra = macVolumeTrash(mount: mount, uid: uid);
    if (extra != null) paths.add(extra);
    return paths;
  }
  final paths = <String>['${defaultTrashRoot()}/files'];
  final mount = await _mount(near);
  final uid = _uid();
  if (mount != null &&
      mount != '/' &&
      uid != null &&
      !mount.startsWith('/System/Volumes')) {
    final shared = Directory('$mount/.Trash/$uid/files');
    paths.add(shared.existsSync() ? shared.path : '$mount/.Trash-$uid/files');
  }
  return paths;
}

/// Allocated bytes under [root], skipping links. A missing folder is zero.
///
/// The walk runs off the UI isolate. A trash full of files must not stall
/// the window.
Future<int> sumAllocated(String root) {
  return Isolate.run(() => sumAllocatedSync(root));
}

/// Allocated bytes under each path. Safe to run inside [Isolate.run].
int sumAllocatedPaths(List<String> paths) {
  var total = 0;
  for (final path in paths) {
    total += sumAllocatedSync(path);
  }
  return total;
}

int sumAllocatedSync(String root) {
  final directory = Directory(root);
  if (!directory.existsSync()) return 0;
  var total = 0;
  try {
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final measured = measurePath(entity.path);
      if (measured != null) total += measured.allocatedBytes;
    }
  } on FileSystemException {
    return total;
  }
  return total;
}

String? _windowsDrive(String? path) {
  if (path == null || path.isEmpty) return null;
  final match = RegExp(r'^([A-Za-z]:)').firstMatch(path);
  return match?.group(1);
}

String? _profile() =>
    Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];

Future<String?> _mount(String? path) async {
  if (path == null || path.isEmpty || Platform.isWindows) return null;
  final result = await Process.run('df', ['-P', path]);
  if (result.exitCode != 0) return null;
  final lines = (result.stdout as String).trim().split('\n');
  if (lines.length < 2) return null;
  return mountPointOf(lines.last);
}

int? _uid() {
  if (Platform.isWindows) return null;
  final result = Process.runSync('id', ['-u']);
  if (result.exitCode != 0) return null;
  return int.tryParse((result.stdout as String).trim());
}
