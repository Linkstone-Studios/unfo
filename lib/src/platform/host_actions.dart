import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../paths.dart';
import 'xdg_trash.dart';

class VolumeSpace {
  const VolumeSpace({required this.totalBytes, required this.availableBytes});

  final int totalBytes;
  final int availableBytes;
}

const _channel = MethodChannel('com.unfo/host');

String get trashLabel => Platform.isWindows ? 'Recycle Bin' : 'Trash';

String revealLabel() {
  if (Platform.isMacOS) return 'Show in Finder';
  if (Platform.isWindows) return 'Show in Explorer';
  return 'Show in Files';
}

const inlinePreviewExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'};

/// Whether Flutter can draw [name] in the side panel. Other files use Quick
/// Look or the usual app.
bool showsInlinePreview(String name) {
  return inlinePreviewExtensions.contains(fileExtension(name));
}

/// Shows [path] before it is thrown away.
///
/// macOS uses Quick Look. Windows and Linux open the file with its usual app.
Future<void> previewItem(String path) async {
  if (isDiskRoot(path)) {
    throw StateError('Choose a file or folder to preview.');
  }
  if (!File(path).existsSync() && !Directory(path).existsSync()) {
    throw StateError('That item is no longer there.');
  }
  if (Platform.isMacOS || Platform.isWindows) {
    try {
      await _channel.invokeMethod<void>('preview', path);
      return;
    } on MissingPluginException {
      // A test or an older build. Fall through to a process.
    }
  }
  if (Platform.isMacOS) {
    await Process.start('/usr/bin/qlmanage', ['-p', path]);
    return;
  }
  if (Platform.isWindows) {
    await Process.start('rundll32.exe', ['url.dll,FileProtocolHandler', path]);
    return;
  }
  final result = await Process.run('xdg-open', [path]);
  if (result.exitCode != 0) {
    throw StateError(_processError(result, 'Could not preview this item.'));
  }
}

Future<void> moveToTrash(String path) async {
  if (isDiskRoot(path)) {
    throw StateError('Unfo will not move an entire disk to the $trashLabel.');
  }
  if (Platform.isLinux) {
    await moveToXdgTrash(path);
    return;
  }
  try {
    await _channel.invokeMethod<void>('moveToTrash', path);
  } on MissingPluginException {
    if (Platform.isWindows) {
      await _recycleWithPowerShell(path);
      return;
    }
    throw StateError('Trash is not available in this build.');
  }
}

Future<void> revealInFileManager(String path) async {
  if (!File(path).existsSync() && !Directory(path).existsSync()) {
    throw StateError('That item is no longer there.');
  }
  if (Platform.isMacOS) {
    try {
      await _channel.invokeMethod<void>('reveal', path);
      return;
    } on MissingPluginException {
      final result = await Process.run('open', ['-R', path]);
      if (result.exitCode != 0) {
        throw StateError(
          _processError(result, 'Could not show this item in Finder.'),
        );
      }
      return;
    }
  }
  if (Platform.isWindows) {
    final result = await Process.run('explorer', ['/select,$path']);
    if (result.exitCode != 0 && result.exitCode != 1) {
      throw StateError(
        _processError(result, 'Could not show this item in Explorer.'),
      );
    }
    return;
  }
  try {
    final result = await Process.run('dbus-send', showItemsArguments(path));
    if (result.exitCode == 0) return;
  } on ProcessException {
    // dbus-send is not installed. Open the folder below.
  }
  final folder = FileSystemEntity.isDirectorySync(path)
      ? path
      : (parentPath(path) ?? path);
  final result = await Process.run('xdg-open', [folder]);
  if (result.exitCode != 0) {
    throw StateError(_processError(result, 'Could not open this folder.'));
  }
}

/// `file://` URI for a local path. The path is percent-encoded so a space or
/// a comma cannot split a D-Bus argument.
String fileUri(String path) {
  final normalized = path.replaceAll('\\', '/');
  final buffer = StringBuffer('file://');
  if (!normalized.startsWith('/')) buffer.write('/');
  for (final byte in utf8.encode(normalized)) {
    final safe =
        byte == 0x2F ||
        byte == 0x3A ||
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A) ||
        (byte >= 0x30 && byte <= 0x39) ||
        byte == 0x2D ||
        byte == 0x2E ||
        byte == 0x5F ||
        byte == 0x7E;
    if (safe) {
      buffer.writeCharCode(byte);
    } else {
      buffer.write('%${byte.toRadixString(16).padLeft(2, '0').toUpperCase()}');
    }
  }
  return buffer.toString();
}

/// Arguments for `dbus-send` that ask the file manager to select [path].
List<String> showItemsArguments(String path) {
  return [
    '--session',
    '--dest=org.freedesktop.FileManager1',
    '--type=method_call',
    '/org/freedesktop/FileManager1',
    'org.freedesktop.FileManager1.ShowItems',
    'array:string:${fileUri(path)}',
    'string:',
  ];
}

/// Kinds of used space that never appear as files, for the platform in use.
String unseenCause() {
  if (Platform.isMacOS) {
    return 'snapshots, purgeable space, or other volumes on this disk';
  }
  if (Platform.isWindows) {
    return 'restore points or reserved storage';
  }
  return 'snapshots or reserved blocks';
}

/// Used bytes on the volume, or null when the report is missing.
///
/// This is capacity minus available space, not the Used column of `df`.
/// On an APFS startup disk that column is only the sealed system snapshot,
/// while available space belongs to the whole container. Capacity minus
/// available is the space the container is using.
int? volumeUsedBytes(VolumeSpace? volume) {
  if (volume == null) return null;
  if (volume.totalBytes <= 0 ||
      volume.availableBytes < 0 ||
      volume.availableBytes > volume.totalBytes) {
    return null;
  }
  return volume.totalBytes - volume.availableBytes;
}

/// Shown when the scan root is a whole disk. Snapshots and purgeable space
/// are not files, so the map can be smaller than the system storage report.
String? hiddenSpaceNote(String path) {
  if (!isDiskRoot(path)) return null;
  if (Platform.isMacOS) {
    return 'Local snapshots and purgeable space are not files. Storage settings can show more used space than this map.';
  }
  if (Platform.isWindows) {
    return 'Restore points and reserved storage are not files. Settings can show more used space than this map.';
  }
  return 'Snapshots and reserved blocks are not files. A disk report can show more used space than this map.';
}

Future<VolumeSpace?> volumeSpace(String path) async {
  try {
    if (Platform.isWindows) return await _windowsSpace(path);
    return await _dfSpace(path);
  } catch (_) {
    return null;
  }
}

Future<void> openFullDiskAccessSettings() async {
  const modern =
      'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles';
  final result = await Process.run('open', [modern]);
  if (result.exitCode == 0) return;
  await Process.run('open', [
    'x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles',
  ]);
}

Future<VolumeSpace?> _dfSpace(String path) async {
  final result = await Process.run('df', ['-kP', path]);
  if (result.exitCode != 0) return null;
  final lines = (result.stdout as String).trim().split('\n');
  if (lines.length < 2) return null;
  final parts = lines.last.trim().split(RegExp(r'\s+'));
  if (parts.length < 4) return null;
  final total = int.tryParse(parts[1]);
  final available = int.tryParse(parts[3]);
  if (total == null || available == null) return null;
  return VolumeSpace(
    totalBytes: total * 1024,
    availableBytes: available * 1024,
  );
}

Future<VolumeSpace?> _windowsSpace(String path) async {
  final match = RegExp(r'^([A-Za-z]:)').firstMatch(path);
  if (match == null) return null;
  final drive = match.group(1);
  final result = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    "\$disk = Get-CimInstance Win32_LogicalDisk -Filter \"DeviceID='$drive'\"; if (-not \$disk) { exit 1 }; Write-Output \"\$(\$disk.Size) \$(\$disk.FreeSpace)\"",
  ]);
  if (result.exitCode != 0) return null;
  final parts = (result.stdout as String).trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  final total = int.tryParse(parts[0]);
  final free = int.tryParse(parts[1]);
  if (total == null || free == null) return null;
  return VolumeSpace(totalBytes: total, availableBytes: free);
}

Future<void> _recycleWithPowerShell(String path) async {
  final isDirectory = FileSystemEntity.isDirectorySync(path);
  final method = isDirectory ? 'DeleteDirectory' : 'DeleteFile';
  final result = await Process.run(
    'powershell',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "Add-Type -AssemblyName Microsoft.VisualBasic; "
          "[Microsoft.VisualBasic.FileIO.FileSystem]::$method(\$env:UNFO_TRASH, 'OnlyErrorDialogs', 'SendToRecycleBin')",
    ],
    environment: {'UNFO_TRASH': path},
  );
  if (result.exitCode != 0) {
    throw StateError(
      _processError(result, 'Could not move that item to the Recycle Bin.'),
    );
  }
}

String _processError(ProcessResult result, String fallback) {
  final stderr = (result.stderr as String).trim();
  if (stderr.isNotEmpty) return stderr;
  final stdout = (result.stdout as String).trim();
  if (stdout.isNotEmpty) return stdout;
  return fallback;
}
