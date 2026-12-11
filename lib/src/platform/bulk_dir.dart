import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'file_identity.dart';

/// One name from a macOS `getattrlistbulk` read.
class BulkEntry {
  const BulkEntry({
    required this.name,
    required this.kind,
    required this.device,
    required this.inode,
    required this.allocatedBytes,
    required this.logicalBytes,
    required this.failed,
    this.modified,
  });

  final String name;
  final BulkKind kind;
  final int device;
  final int inode;
  final int allocatedBytes;
  final int logicalBytes;
  final bool failed;

  /// When the item was last changed, in UTC.
  final DateTime? modified;
}

enum BulkKind { file, directory, link, other }

const _fsoptNoFollow = 0x00000001;
const _fsoptPackInvalid = 0x00000008;
const _attrBitmapCount = 5;
const _attrName = 0x00000001;
const _attrDev = 0x00000002;
const _attrObjType = 0x00000008;
const _attrFileId = 0x02000000;
const _attrModTime = 0x00000400;
const _attrError = 0x20000000;
const _attrReturned = 0x80000000;
const _attrAlloc = 0x00000004;
const _attrData = 0x00000200;
const _openDirectory = 0x00100000 | 0x01000000;
const _vreg = 1;
const _vdir = 2;
const _vlnk = 5;
const _eintr = 4;
const _erange = 34;
const _bufferBytes = 256 * 1024;

typedef _OpenNative = Int32 Function(Pointer<Utf8> path, Int32 flags);
typedef _OpenDart = int Function(Pointer<Utf8> path, int flags);
typedef _CloseNative = Int32 Function(Int32 fd);
typedef _CloseDart = int Function(int fd);
typedef _BulkNative = Int32 Function(
  Int32 fd,
  Pointer<Uint8> attrs,
  Pointer<Uint8> buffer,
  IntPtr size,
  Uint64 options,
);
typedef _BulkDart = int Function(
  int fd,
  Pointer<Uint8> attrs,
  Pointer<Uint8> buffer,
  int size,
  int options,
);
typedef _ErrnoNative = Pointer<Int32> Function();
typedef _ErrnoDart = Pointer<Int32> Function();
typedef _StrerrorNative = Pointer<Utf8> Function(Int32 err);
typedef _StrerrorDart = Pointer<Utf8> Function(int err);

_OpenDart? _open;
_CloseDart? _close;
_BulkDart? _bulk;
_ErrnoDart? _errno;
_StrerrorDart? _strerror;
Pointer<Uint8>? _attrs;
Pointer<Uint8>? _buffer;
var _unavailable = false;

/// Names, types, and sizes for [path]. Null when the platform has no bulk
/// listing. Throws [FileSystemException] when the directory cannot be opened.
List<BulkEntry>? listDirectoryBulk(String path) {
  if (!Platform.isMacOS || _unavailable) return null;
  if (!_bind()) return null;

  final name = path.toNativeUtf8();
  var fd = -1;
  try {
    fd = _call(() => _open!(name, _openDirectory));
    if (fd < 0) {
      throw FileSystemException(
        _errorText(),
        path,
        OSError(_errorText(), _errno!().value),
      );
    }
    final entries = <BulkEntry>[];
    final buffer = _buffer!;
    while (true) {
      final count = _call(
        () => _bulk!(
          fd,
          _attrs!,
          buffer,
          _bufferBytes,
          _fsoptNoFollow | _fsoptPackInvalid,
        ),
      );
      if (count == 0) break;
      if (count < 0) {
        final code = _errno!().value;
        if (code == _erange) {
          throw FileSystemException(
            'Directory entry is too large to read',
            path,
            OSError(_errorText(), code),
          );
        }
        throw FileSystemException(
          _errorText(),
          path,
          OSError(_errorText(), code),
        );
      }
      _readRecords(buffer, count, entries);
    }
    return entries;
  } finally {
    if (fd >= 0) _close!(fd);
    calloc.free(name);
  }
}

bool _bind() {
  if (_bulk != null) return true;
  try {
    final library = DynamicLibrary.open('/usr/lib/libSystem.B.dylib');
    _open = library.lookupFunction<_OpenNative, _OpenDart>('open');
    _close = library.lookupFunction<_CloseNative, _CloseDart>('close');
    _bulk = library.lookupFunction<_BulkNative, _BulkDart>('getattrlistbulk');
    _errno = library.lookupFunction<_ErrnoNative, _ErrnoDart>('__error');
    _strerror = library.lookupFunction<_StrerrorNative, _StrerrorDart>(
      'strerror',
    );
    final attrs = calloc<Uint8>(24);
    attrs.cast<Uint16>()[0] = _attrBitmapCount;
    attrs.cast<Uint32>()[1] =
        _attrReturned |
        _attrName |
        _attrDev |
        _attrObjType |
        _attrFileId |
        _attrModTime |
        _attrError;
    attrs.cast<Uint32>()[4] = _attrAlloc | _attrData;
    _attrs = attrs;
    _buffer = calloc<Uint8>(_bufferBytes);
    return true;
  } catch (_) {
    _unavailable = true;
    return false;
  }
}

int _call(int Function() action) {
  for (var attempt = 0; attempt < 8; attempt++) {
    final value = action();
    if (value >= 0 || _errno!().value != _eintr) return value;
  }
  return -1;
}

String _errorText() {
  final code = _errno!().value;
  final text = _strerror!(code);
  if (text == nullptr) return 'Error $code';
  return text.toDartString();
}

void _readRecords(Pointer<Uint8> buffer, int count, List<BulkEntry> entries) {
  var offset = 0;
  for (var index = 0; index < count; index++) {
    if (offset + 4 > _bufferBytes) return;
    final length = _u32(buffer, offset);
    if (length < 4 || offset + length > _bufferBytes) return;
    final entry = _readRecord(buffer, offset);
    if (entry != null) entries.add(entry);
    offset += length;
  }
}

BulkEntry? _readRecord(Pointer<Uint8> buffer, int base) {
  var cursor = base + 4;
  if (cursor + 20 > base + _u32(buffer, base)) return null;
  final common = _u32(buffer, cursor);
  final fileAttr = _u32(buffer, cursor + 12);
  cursor += 20;

  var failed = false;
  if (common & _attrError != 0) {
    failed = _u32(buffer, cursor) != 0;
    cursor += 4;
  }

  var name = '';
  if (common & _attrName != 0) {
    final relative = _i32(buffer, cursor);
    final nameLength = _u32(buffer, cursor + 4);
    final nameAt = cursor + relative;
    final recordEnd = base + _u32(buffer, base);
    cursor += 8;
    if (nameLength > 1 &&
        nameAt >= base &&
        nameAt + nameLength <= recordEnd &&
        nameAt + nameLength <= _bufferBytes) {
      final bytes = Uint8List(nameLength - 1);
      for (var i = 0; i < bytes.length; i++) {
        bytes[i] = (buffer + nameAt + i).value;
      }
      name = utf8.decode(bytes, allowMalformed: true);
    }
  }
  if (name.isEmpty || name == '.' || name == '..') return null;

  var device = 0;
  if (common & _attrDev != 0) {
    device = _u32(buffer, cursor);
    cursor += 4;
  }
  var objType = 0;
  if (common & _attrObjType != 0) {
    objType = _u32(buffer, cursor);
    cursor += 4;
  }
  DateTime? modified;
  if (common & _attrModTime != 0) {
    modified = dateFromUnixSeconds(_timespecSeconds(buffer, cursor));
    cursor += 16;
  }
  var inode = 0;
  if (common & _attrFileId != 0) {
    inode = _u64(buffer, cursor);
    cursor += 8;
  }
  var allocated = 0;
  var logical = 0;
  if (fileAttr & _attrAlloc != 0) {
    allocated = _i64(buffer, cursor);
    cursor += 8;
  }
  if (fileAttr & _attrData != 0) {
    logical = _i64(buffer, cursor);
  }
  return BulkEntry(
    name: name,
    kind: _kind(objType),
    device: device,
    inode: inode,
    allocatedBytes: allocated,
    logicalBytes: logical,
    failed: failed,
    modified: modified,
  );
}

int _timespecSeconds(Pointer<Uint8> buffer, int offset) {
  final low = _u32(buffer, offset).toUnsigned(32);
  final high = _u32(buffer, offset + 4).toUnsigned(32);
  if (high >= 0x80000000) return 0;
  return (high << 32) | low;
}

BulkKind _kind(int objType) {
  switch (objType) {
    case _vreg:
      return BulkKind.file;
    case _vdir:
      return BulkKind.directory;
    case _vlnk:
      return BulkKind.link;
    default:
      return BulkKind.other;
  }
}

int _u32(Pointer<Uint8> buffer, int offset) =>
    (buffer + offset).cast<Uint32>().value;

int _i32(Pointer<Uint8> buffer, int offset) =>
    (buffer + offset).cast<Int32>().value;

int _u64(Pointer<Uint8> buffer, int offset) {
  final low = _u32(buffer, offset).toUnsigned(32);
  final high = _u32(buffer, offset + 4).toUnsigned(32);
  return ((high << 32) | low).toUnsigned(64);
}

int _i64(Pointer<Uint8> buffer, int offset) {
  final low = _u32(buffer, offset);
  final high = _u32(buffer, offset + 4);
  if (high >= 0x80000000) return 0;
  return (high << 32) | low;
}
