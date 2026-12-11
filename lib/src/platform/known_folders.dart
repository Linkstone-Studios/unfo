import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

enum UserFolder { desktop, documents, downloads, pictures, videos, music, home }

/// Windows known-folder path, or null when this is not Windows or the folder
/// cannot be resolved. Does not create the folder.
String? knownFolderPath(UserFolder folder) {
  if (!Platform.isWindows) return null;
  try {
    return _lookup(folder);
  } catch (_) {
    return null;
  }
}

final class _Guid extends Struct {
  @Uint32()
  external int data1;

  @Uint16()
  external int data2;

  @Uint16()
  external int data3;

  @Uint8()
  external int b0;

  @Uint8()
  external int b1;

  @Uint8()
  external int b2;

  @Uint8()
  external int b3;

  @Uint8()
  external int b4;

  @Uint8()
  external int b5;

  @Uint8()
  external int b6;

  @Uint8()
  external int b7;
}

typedef _KnownNative = Int32 Function(
  Pointer<_Guid> id,
  Uint32 flags,
  Pointer<Void> token,
  Pointer<Pointer<Utf16>> out,
);
typedef _KnownDart = int Function(
  Pointer<_Guid> id,
  int flags,
  Pointer<Void> token,
  Pointer<Pointer<Utf16>> out,
);
typedef _FreeNative = Void Function(Pointer<Void> pointer);
typedef _FreeDart = void Function(Pointer<Void> pointer);

_KnownDart? _known;
_FreeDart? _free;

String? _lookup(UserFolder folder) {
  final known = _known ??= DynamicLibrary.open('shell32.dll')
      .lookupFunction<_KnownNative, _KnownDart>('SHGetKnownFolderPath');
  final free = _free ??= DynamicLibrary.open('ole32.dll')
      .lookupFunction<_FreeNative, _FreeDart>('CoTaskMemFree');
  final id = calloc<_Guid>();
  final out = calloc<Pointer<Utf16>>();
  try {
    _fill(id.ref, folder);
    final hr = known(id, 0, nullptr, out);
    if (hr != 0 || out.value == nullptr) return null;
    final path = out.value.toDartString();
    free(out.value.cast());
    out.value = nullptr;
    if (path.isEmpty) return null;
    return path;
  } finally {
    if (out.value != nullptr) free(out.value.cast());
    calloc.free(out);
    calloc.free(id);
  }
}

void _fill(_Guid guid, UserFolder folder) {
  final (data1, data2, data3, bytes) = switch (folder) {
    UserFolder.desktop => (
      0xB4BFCC3A,
      0xDB2C,
      0x424C,
      [0xB0, 0x29, 0x7F, 0xE9, 0x9A, 0x87, 0xC6, 0x41],
    ),
    UserFolder.documents => (
      0xFDD39AD0,
      0x238F,
      0x46AF,
      [0xAD, 0xB4, 0x6C, 0x85, 0x48, 0x03, 0x69, 0xC7],
    ),
    UserFolder.downloads => (
      0x374DE290,
      0x123F,
      0x4565,
      [0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B],
    ),
    UserFolder.pictures => (
      0x33E28130,
      0x4E1E,
      0x4676,
      [0x83, 0x5A, 0x98, 0x39, 0x5C, 0x3B, 0xC3, 0xBB],
    ),
    UserFolder.videos => (
      0x18989B1D,
      0x99B5,
      0x455B,
      [0x84, 0x1C, 0xAB, 0x7C, 0x74, 0xE4, 0xDD, 0xFC],
    ),
    UserFolder.music => (
      0x4BD8D571,
      0x6D19,
      0x48D3,
      [0xBE, 0x97, 0x42, 0x22, 0x20, 0x08, 0x0E, 0x43],
    ),
    UserFolder.home => (
      0x5E6C858F,
      0x0E22,
      0x4760,
      [0x9A, 0xFE, 0xEA, 0x33, 0x17, 0xB6, 0x71, 0x73],
    ),
  };
  guid.data1 = data1;
  guid.data2 = data2;
  guid.data3 = data3;
  guid.b0 = bytes[0];
  guid.b1 = bytes[1];
  guid.b2 = bytes[2];
  guid.b3 = bytes[3];
  guid.b4 = bytes[4];
  guid.b5 = bytes[5];
  guid.b6 = bytes[6];
  guid.b7 = bytes[7];
}
