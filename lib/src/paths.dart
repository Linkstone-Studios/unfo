/// Path helpers that behave the same on Windows and POSIX.
String basename(String path) {
  var value = path;
  if (value.length > 1 && (value.endsWith('/') || value.endsWith(r'\'))) {
    value = value.substring(0, value.length - 1);
  }
  final slash = value.lastIndexOf('/');
  final back = value.lastIndexOf(r'\');
  final index = slash > back ? slash : back;
  if (index < 0) return value;
  final name = value.substring(index + 1);
  return name.isEmpty ? value : name;
}

String? parentPath(String path) {
  if (path == '/' || RegExp(r'^[A-Za-z]:\\?$').hasMatch(path)) return null;
  var value = path;
  if (value.length > 1 && (value.endsWith('/') || value.endsWith(r'\'))) {
    value = value.substring(0, value.length - 1);
  }
  final slash = value.lastIndexOf('/');
  final back = value.lastIndexOf(r'\');
  final index = slash > back ? slash : back;
  if (index < 0) return null;
  if (index == 0) return '/';
  final parent = value.substring(0, index);
  if (RegExp(r'^[A-Za-z]:$').hasMatch(parent)) return '$parent\\';
  return parent;
}

/// True when [path] is strictly inside [ancestor].
bool isUnder(String ancestor, String path) {
  if (path == ancestor) return false;
  if (ancestor == '/') return path.startsWith('/') && path != '/';
  var prefix = ancestor;
  if (!prefix.endsWith('/') && !prefix.endsWith(r'\')) {
    final separator = ancestor.contains(r'\') && !ancestor.contains('/')
        ? r'\'
        : '/';
    prefix = '$prefix$separator';
  }
  return path.startsWith(prefix);
}

bool isDiskRoot(String path) {
  final normalized = path.replaceAll(r'\', '/');
  if (normalized == '/') return true;
  return RegExp(r'^[A-Za-z]:/?$').hasMatch(normalized);
}

/// Path of the block that groups the crowded tail of [parent].
String groupedPath(String parent) {
  final separator = parent.contains(r'\') && !parent.contains('/') ? r'\' : '/';
  return '$parent$separator\u0000unfo-smaller';
}

/// Extension without the dot. Dotfiles such as `.gitignore` have none.
String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}
