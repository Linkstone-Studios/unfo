import '../paths.dart';

enum FileKind {
  video,
  image,
  audio,
  archive,
  diskImage,
  document,
  code,
  application,
  cache,
  folder,
  other,
}

const _video = {
  'mp4',
  'mov',
  'm4v',
  'avi',
  'mkv',
  'webm',
  'wmv',
  'flv',
  'mpg',
  'mpeg',
  'ts',
  'm2ts',
  '3gp',
  'ogv',
  'vob',
};
const _image = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'heic',
  'heif',
  'tif',
  'tiff',
  'bmp',
  'raw',
  'cr2',
  'nef',
  'arw',
  'dng',
  'svg',
  'ico',
  'psd',
  'ai',
  'jp2',
};
const _audio = {
  'mp3',
  'wav',
  'aac',
  'flac',
  'm4a',
  'aiff',
  'aif',
  'ogg',
  'wma',
  'alac',
  'opus',
  'mid',
  'midi',
};
const _archive = {
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'tgz',
  'bz2',
  'xz',
  'zst',
  'pkg',
  'deb',
  'rpm',
  'cab',
  'lz',
  'lz4',
};
const _disk = {
  'dmg',
  'iso',
  'img',
  'toast',
  'cdr',
  'vhd',
  'vhdx',
  'vmdk',
  'qcow2',
};
const _document = {
  'pdf',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'pages',
  'numbers',
  'key',
  'rtf',
  'txt',
  'md',
  'csv',
  'odt',
  'ods',
  'odp',
  'tex',
  'epub',
};
const _code = {
  'dart',
  'js',
  'ts',
  'tsx',
  'jsx',
  'py',
  'java',
  'c',
  'cpp',
  'cc',
  'h',
  'hpp',
  'rs',
  'go',
  'rb',
  'php',
  'swift',
  'kt',
  'kts',
  'cs',
  'json',
  'yaml',
  'yml',
  'xml',
  'html',
  'css',
  'scss',
  'sh',
  'zsh',
  'bash',
  'toml',
  'sql',
  'lua',
  'vue',
  'svelte',
  'gradle',
};
const _app = {'exe', 'msi', 'apk', 'ipa', 'appimage'};
const _cacheNames = {
  'node_modules',
  '.git',
  'caches',
  'cache',
  'deriveddata',
  'pods',
  '.pub-cache',
  '__pycache__',
  '.gradle',
  '.npm',
  'site-packages',
};

FileKind kindForName(String name, {required bool isDirectory}) {
  if (isDirectory) return _kindForDirectory(name);
  final extension = fileExtension(name);
  if (_video.contains(extension)) return FileKind.video;
  if (_image.contains(extension)) return FileKind.image;
  if (_audio.contains(extension)) return FileKind.audio;
  if (_disk.contains(extension)) return FileKind.diskImage;
  if (_archive.contains(extension)) return FileKind.archive;
  if (_document.contains(extension)) return FileKind.document;
  if (_code.contains(extension)) return FileKind.code;
  if (_app.contains(extension)) return FileKind.application;
  return FileKind.other;
}

FileKind _kindForDirectory(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.app') || lower.endsWith('.bundle')) {
    return FileKind.application;
  }
  if (_cacheNames.contains(lower)) return FileKind.cache;
  return FileKind.folder;
}

/// Packages whose contents are one block. The bytes are still summed.
bool isOpaquePackage(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.app') ||
      lower.endsWith('.bundle') ||
      lower.endsWith('.photoslibrary') ||
      lower.endsWith('.musiclibrary') ||
      lower.endsWith('.tvlibrary') ||
      lower.endsWith('.sparsebundle');
}

String kindLabel(FileKind kind) {
  switch (kind) {
    case FileKind.video:
      return 'Video';
    case FileKind.image:
      return 'Image';
    case FileKind.audio:
      return 'Audio';
    case FileKind.archive:
      return 'Archive';
    case FileKind.diskImage:
      return 'Disk image';
    case FileKind.document:
      return 'Document';
    case FileKind.code:
      return 'Code';
    case FileKind.application:
      return 'App';
    case FileKind.cache:
      return 'Cache';
    case FileKind.folder:
      return 'Folder';
    case FileKind.other:
      return 'File';
  }
}

/// Word used when a search token should match this kind.
String kindToken(FileKind kind) {
  switch (kind) {
    case FileKind.video:
      return 'video';
    case FileKind.image:
      return 'image';
    case FileKind.audio:
      return 'audio';
    case FileKind.archive:
      return 'archive';
    case FileKind.diskImage:
      return 'disk';
    case FileKind.document:
      return 'document';
    case FileKind.code:
      return 'code';
    case FileKind.application:
      return 'app';
    case FileKind.cache:
      return 'cache';
    case FileKind.folder:
      return 'folder';
    case FileKind.other:
      return 'file';
  }
}

const kindAliases = <String, FileKind>{
  'video': FileKind.video,
  'videos': FileKind.video,
  'movie': FileKind.video,
  'movies': FileKind.video,
  'image': FileKind.image,
  'images': FileKind.image,
  'photo': FileKind.image,
  'photos': FileKind.image,
  'picture': FileKind.image,
  'pictures': FileKind.image,
  'audio': FileKind.audio,
  'music': FileKind.audio,
  'archive': FileKind.archive,
  'archives': FileKind.archive,
  'zip': FileKind.archive,
  'document': FileKind.document,
  'documents': FileKind.document,
  'docs': FileKind.document,
  'doc': FileKind.document,
  'code': FileKind.code,
  'app': FileKind.application,
  'apps': FileKind.application,
  'application': FileKind.application,
  'applications': FileKind.application,
  'disk': FileKind.diskImage,
  'dmg': FileKind.diskImage,
  'cache': FileKind.cache,
  'caches': FileKind.cache,
};
