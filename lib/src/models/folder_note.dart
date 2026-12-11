import '../paths.dart';

/// Explains a path people often hesitate to remove.
///
/// Ordinary documents, photos, and project files return `null`. The sentence
/// says whether the item can be created again, or what deleting it would lose.
String? folderNote(String path, {required bool isDirectory}) {
  final parts = _segments(path);
  if (parts.isEmpty) return null;
  final name = parts.last;

  if (_hasPair(parts, 'mobilesync', 'backup')) {
    return 'A backup of an iPhone or iPad. Removing it deletes that backup.';
  }
  if (_isDockerDisk(name, parts)) {
    return "Docker's disk. Removing it deletes images and containers.";
  }
  if (parts.contains('deriveddata')) {
    return "Xcode's build data. The next build creates it again.";
  }
  if (parts.contains('coresimulator')) {
    return 'iOS Simulator data. Removing it deletes that simulator. Xcode can create one again.';
  }
  if (parts.contains('node_modules')) {
    return 'Project packages. They can be downloaded again.';
  }
  if (name == '.npm' ||
      name == '.pnpm-store' ||
      name == 'pnpm-store' ||
      parts.contains('.npm') ||
      parts.contains('.pnpm-store')) {
    return 'A package cache. The package manager can download it again.';
  }
  if (parts.contains('.pub-cache')) {
    return 'Downloaded Dart packages. They can be fetched again.';
  }
  if (parts.contains('.gradle')) {
    return "Gradle's build cache. The next build creates it again.";
  }
  if (_hasPair(parts, 'library', 'caches') || parts.contains('.cache')) {
    return 'A cache. Apps create it again as they run.';
  }
  if (!isDirectory && _installers.contains(fileExtension(name))) {
    return 'An installer. If the app is already installed, this file is only the installer.';
  }
  if (!isDirectory && fileExtension(name) == 'iso') {
    return 'A disk image. If you already installed from it, this file is only the image.';
  }
  return null;
}

const _installers = {'dmg', 'pkg', 'msi'};

bool _isDockerDisk(String name, List<String> parts) {
  if (name == 'docker.raw') return true;
  return name.endsWith('.vhdx') && parts.contains('docker');
}

List<String> _segments(String path) {
  return [
    for (final part in path.split(RegExp(r'[/\\]')))
      if (part.isNotEmpty) part.toLowerCase(),
  ];
}

bool _hasPair(List<String> parts, String parent, String child) {
  for (var i = 0; i < parts.length - 1; i++) {
    if (parts[i] == parent && parts[i + 1] == child) return true;
  }
  return false;
}
