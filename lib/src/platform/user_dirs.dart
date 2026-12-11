import 'dart:io';

/// Reads `~/.config/user-dirs.dirs`. Missing files and unreadable files yield
/// an empty map so the caller can fall back to the usual home folders.
Map<String, String> loadUserDirs(String home) {
  final config = Platform.environment['XDG_CONFIG_HOME'];
  final path = config != null && config.isNotEmpty
      ? '$config/user-dirs.dirs'
      : '$home/.config/user-dirs.dirs';
  final file = File(path);
  if (!file.existsSync()) return const {};
  try {
    return parseUserDirs(file.readAsStringSync(), home);
  } catch (_) {
    return const {};
  }
}

/// Parses the freedesktop `user-dirs.dirs` format. `$HOME` is expanded with
/// [home]. Quoted values lose their quotes.
Map<String, String> parseUserDirs(String contents, String home) {
  final dirs = <String, String>{};
  for (final raw in contents.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    if (key.isEmpty) continue;
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      value = value.substring(1, value.length - 1);
    }
    value = value.replaceAll(r'$HOME', home);
    if (value.isEmpty) continue;
    dirs[key] = value;
  }
  return dirs;
}
