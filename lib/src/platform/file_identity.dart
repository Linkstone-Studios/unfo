import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Identity and size of one file, from `lstat` or the Windows file APIs.
///
/// [allocatedBytes] is the space the file occupies (512-byte blocks, or the
/// Windows allocation size). [logicalBytes] is the length a program would read.
/// [inode] is zero when the platform could not name the file, and those files
/// are counted every time they are seen.
class FileIdentity {
  const FileIdentity({
    required this.device,
    required this.inode,
    required this.allocatedBytes,
    required this.logicalBytes,
    this.modified,
  });

  final int device;
  final int inode;
  final int allocatedBytes;
  final int logicalBytes;

  /// When the file was last changed, in UTC. Null when the clock was missing.
  final DateTime? modified;

  bool get canDedupe => inode != 0;
}

/// UTC time from a Unix `timespec` second count. Zero and negative clocks are
/// missing, not a real change in 1970.
DateTime? dateFromUnixSeconds(int seconds) {
  if (seconds <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

/// UTC time from a Windows `FILETIME`, which counts 100-nanosecond ticks
/// since 1601-01-01.
DateTime? dateFromWindowsFileTime(int low, int high) {
  final ticks = (high.toUnsigned(32) << 32) | low.toUnsigned(32);
  const unixEpochTicks = 116444736000000000;
  if (ticks < unixEpochTicks) return null;
  final micros = (ticks - unixEpochTicks) ~/ 10;
  return DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
}

/// `lstat` (or `GetFileInformationByHandle`) for [path]. Null when the file
/// cannot be read. Never follows a symbolic link.
FileIdentity? measurePath(String path) {
  try {
    if (Platform.isWindows) return _measureWindows(path);
    return _measurePosix(path);
  } catch (_) {
    return null;
  }
}

/// Prefix Windows paths that are too long for the classic path limit.
String windowsExtendedPath(String path) {
  var value = path.replaceAll('/', r'\');
  if (value.startsWith(r'\\?\')) return value;
  if (value.length < 260) return value;
  if (value.startsWith(r'\\')) {
    return '\\\\?\\UNC\\${value.substring(2)}';
  }
  return '\\\\?\\$value';
}

// macOS `struct stat` with 64-bit inodes is 144 bytes: dev is a 4-byte field
// at 0, ino is at 8, size is at 96, and blocks are at 104.
// glibc on Linux x86_64 and aarch64: dev and ino are 8-byte fields at 0 and 8,
// size is at 48, and blocks are at 64. Blocks are 512-byte units on both.
const _posixBufferBytes = 256;

typedef _LstatNative = Int32 Function(Pointer<Utf8> path, Pointer<Void> buffer);
typedef _LstatDart = int Function(Pointer<Utf8> path, Pointer<Void> buffer);

_LstatDart? _lstat;

_LstatDart _posixLstat() {
  final cached = _lstat;
  if (cached != null) return cached;
  final library = Platform.isMacOS
      ? DynamicLibrary.open('/usr/lib/libSystem.B.dylib')
      : DynamicLibrary.open('libc.so.6');
  final fn = library.lookupFunction<_LstatNative, _LstatDart>('lstat');
  _lstat = fn;
  return fn;
}

FileIdentity? _measurePosix(String path) {
  final name = path.toNativeUtf8();
  final buffer = calloc<Uint8>(_posixBufferBytes);
  try {
    if (_posixLstat()(name, buffer.cast()) != 0) return null;
    final mac = Platform.isMacOS;
    final device = mac ? _u32(buffer, 0) : _u64(buffer, 0);
    final inode = _u64(buffer, 8);
    final logical = _i64(buffer, mac ? 96 : 48);
    final blocks = _i64(buffer, mac ? 104 : 64);
    // macOS `st_mtimespec.tv_sec` is at 48. glibc `st_mtim.tv_sec` is at 88
    // on x86_64 and aarch64, after `st_blocks` at 64.
    final seconds = _timespecSeconds(buffer, mac ? 48 : 88);
    return FileIdentity(
      device: device,
      inode: inode,
      allocatedBytes: blocks * 512,
      logicalBytes: logical,
      modified: dateFromUnixSeconds(seconds),
    );
  } finally {
    calloc.free(name);
    calloc.free(buffer);
  }
}

int _timespecSeconds(Pointer<Uint8> raw, int offset) {
  final low = _u32(raw, offset).toUnsigned(32);
  final high = _u32(raw, offset + 4).toUnsigned(32);
  if (high >= 0x80000000) return 0;
  return (high << 32) | low;
}

int _u32(Pointer<Uint8> raw, int offset) => (raw + offset).cast<Uint32>().value;

int _u64(Pointer<Uint8> raw, int offset) =>
    (raw + offset).cast<Uint64>().value.toUnsigned(64);

int _i64(Pointer<Uint8> raw, int offset) {
  final value = (raw + offset).cast<Int64>().value;
  return value < 0 ? 0 : value;
}

bool _isInvalidHandle(Pointer<Void> handle) {
  final bits = handle.address.toUnsigned(64);
  return bits == 0 || bits == 0xFFFFFFFFFFFFFFFF;
}

const _fileReadAttributes = 0x80;
const _fileShareAll = 0x1 | 0x2 | 0x4;
const _openExisting = 3;
const _backupSemantics = 0x02000000;
const _openReparsePoint = 0x00200000;
const _fileStandardInfo = 1;

final class _ByHandleFileInformation extends Struct {
  @Uint32()
  external int attributes;

  @Uint32()
  external int creationLow;

  @Uint32()
  external int creationHigh;

  @Uint32()
  external int accessLow;

  @Uint32()
  external int accessHigh;

  @Uint32()
  external int writeLow;

  @Uint32()
  external int writeHigh;

  @Uint32()
  external int volumeSerial;

  @Uint32()
  external int sizeHigh;

  @Uint32()
  external int sizeLow;

  @Uint32()
  external int links;

  @Uint32()
  external int indexHigh;

  @Uint32()
  external int indexLow;
}

final class _FileStandardInfo extends Struct {
  @Int64()
  external int allocationSize;

  @Int64()
  external int endOfFile;

  @Uint32()
  external int links;

  @Uint8()
  external int deletePending;

  @Uint8()
  external int directory;

  @Uint16()
  external int pad;
}

typedef _CreateFileNative = Pointer<Void> Function(
  Pointer<Utf16> name,
  Uint32 access,
  Uint32 share,
  Pointer<Void> security,
  Uint32 disposition,
  Uint32 flags,
  Pointer<Void> templateFile,
);
typedef _CreateFileDart = Pointer<Void> Function(
  Pointer<Utf16> name,
  int access,
  int share,
  Pointer<Void> security,
  int disposition,
  int flags,
  Pointer<Void> templateFile,
);
typedef _GetInfoNative = Int32 Function(
  Pointer<Void> file,
  Pointer<_ByHandleFileInformation> info,
);
typedef _GetInfoDart = int Function(
  Pointer<Void> file,
  Pointer<_ByHandleFileInformation> info,
);
typedef _GetInfoExNative = Int32 Function(
  Pointer<Void> file,
  Int32 level,
  Pointer<Void> info,
  Uint32 size,
);
typedef _GetInfoExDart = int Function(
  Pointer<Void> file,
  int level,
  Pointer<Void> info,
  int size,
);
typedef _CloseNative = Int32 Function(Pointer<Void> handle);
typedef _CloseDart = int Function(Pointer<Void> handle);

_CreateFileDart? _createFile;
_GetInfoDart? _getInfo;
_GetInfoExDart? _getInfoEx;
_CloseDart? _closeHandle;

void _loadKernel() {
  if (_createFile != null) return;
  final kernel = DynamicLibrary.open('kernel32.dll');
  _createFile = kernel.lookupFunction<_CreateFileNative, _CreateFileDart>(
    'CreateFileW',
  );
  _getInfo = kernel.lookupFunction<_GetInfoNative, _GetInfoDart>(
    'GetFileInformationByHandle',
  );
  _getInfoEx = kernel.lookupFunction<_GetInfoExNative, _GetInfoExDart>(
    'GetFileInformationByHandleEx',
  );
  _closeHandle = kernel.lookupFunction<_CloseNative, _CloseDart>('CloseHandle');
}

FileIdentity? _measureWindows(String path) {
  _loadKernel();
  final name = windowsExtendedPath(path).toNativeUtf16();
  final info = calloc<_ByHandleFileInformation>();
  final standard = calloc<_FileStandardInfo>();
  Pointer<Void> handle = nullptr;
  try {
    handle = _createFile!(
      name,
      _fileReadAttributes,
      _fileShareAll,
      nullptr,
      _openExisting,
      _backupSemantics | _openReparsePoint,
      nullptr,
    );
    if (_isInvalidHandle(handle)) return null;
    if (_getInfo!(handle, info) == 0) return null;
    final logical =
        (info.ref.sizeHigh.toUnsigned(32) << 32) |
        info.ref.sizeLow.toUnsigned(32);
    final index =
        (info.ref.indexHigh.toUnsigned(32) << 32) |
        info.ref.indexLow.toUnsigned(32);
    var allocated = logical;
    if (_getInfoEx!(
          handle,
          _fileStandardInfo,
          standard.cast(),
          sizeOf<_FileStandardInfo>(),
        ) !=
        0) {
      final reported = standard.ref.allocationSize;
      allocated = reported < 0 ? 0 : reported;
    }
    return FileIdentity(
      device: info.ref.volumeSerial.toUnsigned(32),
      inode: index,
      allocatedBytes: allocated,
      logicalBytes: logical,
      modified: dateFromWindowsFileTime(info.ref.writeLow, info.ref.writeHigh),
    );
  } finally {
    if (!_isInvalidHandle(handle)) _closeHandle!(handle);
    calloc.free(name);
    calloc.free(info);
    calloc.free(standard);
  }
}
