import 'dart:convert';
import 'dart:io';

/// Builds a freedesktop trash info record. [deleted] is written in local time.
String trashInfo(String path, DateTime deleted) {
  final local = deleted.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final stamp =
      '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}T${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  return '[Trash Info]\nPath=${encodeTrashPath(path)}\nDeletionDate=$stamp\n';
}

/// Percent-encodes bytes that the trash spec does not treat as safe.
String encodeTrashPath(String path) {
  final buffer = StringBuffer();
  for (final byte in utf8.encode(path)) {
    final safe =
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A) ||
        (byte >= 0x30 && byte <= 0x39) ||
        byte == 0x2F ||
        byte == 0x2D ||
        byte == 0x5F ||
        byte == 0x2E ||
        byte == 0x7E;
    if (safe && byte < 128) {
      buffer.writeCharCode(byte);
    } else {
      buffer.write('%${byte.toRadixString(16).padLeft(2, '0').toUpperCase()}');
    }
  }
  return buffer.toString();
}

/// Chooses the per-disk trash directory from the freedesktop spec.
///
/// `$topdir/.Trash/$uid` is used when that shared directory exists and has the
/// sticky bit. Otherwise the directory is `$topdir/.Trash-$uid`.
String volumeTrashPath({
  required String mount,
  required int uid,
  required bool sharedTrashExists,
  required bool sharedTrashIsSticky,
}) {
  if (sharedTrashExists && sharedTrashIsSticky) return '$mount/.Trash/$uid';
  return '$mount/.Trash-$uid';
}

/// True when [mode] has the sticky bit set. Dart's file mode keeps permission
/// bits in the low 16 bits, and the sticky bit is `0x200`.
bool modeIsSticky(int mode) => mode & 0x200 != 0;

/// Last field of a `df -P` data line, which may contain spaces.
String? mountPointOf(String line) {
  final match = RegExp(r'^\S+\s+\d+\s+\d+\s+\d+\s+\S+\s+(.*)$')
      .firstMatch(line.trim());
  return match?.group(1);
}

String defaultTrashRoot() {
  final dataHome = Platform.environment['XDG_DATA_HOME'];
  if (dataHome != null && dataHome.isNotEmpty) return '$dataHome/Trash';
  final home = Platform.environment['HOME'] ?? '';
  return '$home/.local/share/Trash';
}

/// Moves [target] into a freedesktop Trash directory.
///
/// [trashDirectory] overrides the home trash, which tests use so a user's real
/// Trash is left alone. A cross-device move falls back to `.Trash-$uid` on the
/// file's own disk.
Future<void> moveToXdgTrash(
  String target, {
  Directory? trashDirectory,
  DateTime? deletedAt,
}) async {
  if (!File(target).existsSync() && !Directory(target).existsSync()) {
    throw StateError('That item is no longer there.');
  }
  final trash = trashDirectory ?? Directory(defaultTrashRoot());
  try {
    await _moveInto(trash, target, deletedAt ?? DateTime.now());
  } on FileSystemException catch (error) {
    if (trashDirectory != null || error.osError?.errorCode != 18) rethrow;
    final mount = await _mountPoint(target);
    final uid = _uid();
    if (mount == null || uid == null) {
      throw StateError(
        'Could not move this item to the Trash because it is on another disk.',
      );
    }
    final shared = Directory('$mount/.Trash');
    final sharedExists = shared.existsSync();
    await _moveInto(
      Directory(
        volumeTrashPath(
          mount: mount,
          uid: uid,
          sharedTrashExists: sharedExists,
          sharedTrashIsSticky:
              sharedExists && modeIsSticky(shared.statSync().mode),
        ),
      ),
      target,
      deletedAt ?? DateTime.now(),
    );
  }
}

Future<void> _moveInto(Directory trash, String target, DateTime deleted) async {
  final files = Directory('${trash.path}/files');
  final info = Directory('${trash.path}/info');
  await files.create(recursive: true);
  await info.create(recursive: true);
  if (!Platform.isWindows) {
    await Process.run('chmod', ['700', trash.path]);
  }
  final name = _uniqueName(files, _basename(target));
  final destination = '${files.path}/$name';
  final infoFile = File('${info.path}/$name.trashinfo');
  await infoFile.writeAsString(trashInfo(target, deleted));
  try {
    await _rename(target, destination);
  } catch (_) {
    if (infoFile.existsSync()) infoFile.deleteSync();
    rethrow;
  }
}

Future<void> _rename(String from, String to) {
  if (FileSystemEntity.isDirectorySync(from)) {
    return Directory(from).rename(to);
  }
  return File(from).rename(to);
}

String _uniqueName(Directory files, String base) {
  var candidate = base;
  var suffix = 2;
  while (File('${files.path}/$candidate').existsSync() ||
      Directory('${files.path}/$candidate').existsSync()) {
    candidate = '$base $suffix';
    suffix++;
  }
  return candidate;
}

String _basename(String path) {
  final slash = path.lastIndexOf('/');
  if (slash < 0 || slash == path.length - 1) return path;
  return path.substring(slash + 1);
}

Future<String?> _mountPoint(String path) async {
  final result = await Process.run('df', ['-P', path]);
  if (result.exitCode != 0) return null;
  final lines = (result.stdout as String).trim().split('\n');
  if (lines.length < 2) return null;
  return mountPointOf(lines.last);
}

int? _uid() {
  final result = Process.runSync('id', ['-u']);
  if (result.exitCode != 0) return null;
  return int.tryParse((result.stdout as String).trim());
}
