import '../format.dart';
import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../paths.dart';

class KindTerm {
  const KindTerm(this.kind, this.token);
  final FileKind kind;
  final String token;
}

class ParsedQuery {
  const ParsedQuery({
    required this.names,
    required this.kinds,
    required this.extension,
    required this.minSize,
    required this.maxSize,
    required this.emptyOnly,
    required this.hiddenOnly,
    required this.olderThan,
    required this.newerThan,
  });

  final List<String> names;
  final List<KindTerm> kinds;
  final String? extension;
  final int? minSize;
  final int? maxSize;
  final bool emptyOnly;
  final bool hiddenOnly;

  /// A file must have been changed before this instant.
  final DateTime? olderThan;

  /// A file must have been changed after this instant.
  final DateTime? newerThan;

  bool get asksAge => olderThan != null || newerThan != null;

  bool get isEmpty =>
      names.isEmpty &&
      kinds.isEmpty &&
      extension == null &&
      minSize == null &&
      maxSize == null &&
      !emptyOnly &&
      !hiddenOnly &&
      !asksAge;

  bool matches(FileNode node) {
    if (asksAge && !_ageMatches(node)) return false;
    if (emptyOnly && !node.isLogicallyEmpty) return false;
    if (hiddenOnly && !node.name.startsWith('.')) return false;
    if (minSize != null && node.shownBytes < minSize!) return false;
    if (maxSize != null && node.shownBytes > maxSize!) return false;
    if (extension != null) {
      if (node.isDirectory || fileExtension(node.name) != extension) {
        return false;
      }
    }
    if (kinds.isNotEmpty) {
      final kind =
          node.kind == FileKind.application || node.kind == FileKind.cache
          ? node.kind
          : (node.isDirectory ? node.dominantKind : node.kind);
      final name = node.name.toLowerCase();
      final matched = kinds.any(
        (term) => kind == term.kind || name.contains(term.token),
      );
      if (!matched) return false;
    }
    for (final name in names) {
      if (!node.name.toLowerCase().contains(name)) return false;
    }
    return true;
  }

  bool _ageMatches(FileNode node) {
    if (node.synthetic) return false;
    if (node.isDirectory && !node.grouped) return false;
    final modified = node.modified;
    if (modified == null) return false;
    if (olderThan != null && !modified.isBefore(olderThan!)) return false;
    if (newerThan != null && !modified.isAfter(newerThan!)) return false;
    return true;
  }
}

class SearchSnapshot {
  const SearchSnapshot({
    required this.shown,
    required this.matchCount,
    required this.totalBytes,
    required this.totalsAreFiles,
    required this.highlight,
    required this.direct,
    required this.summary,
  });

  final List<FileNode> shown;
  final int matchCount;
  final int totalBytes;
  final bool totalsAreFiles;
  final Set<String> highlight;
  final Set<String> direct;
  final String summary;

  int get omitted => matchCount - shown.length;
}

ParsedQuery parseQuery(String raw, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final names = <String>[];
  final kinds = <KindTerm>[];
  String? extension;
  int? minSize;
  int? maxSize;
  var emptyOnly = false;
  var hiddenOnly = false;
  DateTime? olderThan;
  DateTime? newerThan;

  for (final token in _tokenize(_normalize(raw))) {
    if (token.isEmpty) continue;
    final range = _range.firstMatch(token);
    if (range != null) {
      final low = _bytes(range.group(1)!, range.group(2)!);
      final high = _bytes(range.group(3)!, range.group(4)!);
      minSize = _max(minSize, low);
      maxSize = _min(maxSize, high);
      continue;
    }
    final size = _size.firstMatch(token);
    if (size != null) {
      final op = size.group(1);
      final bytes = _bytes(size.group(2)!, size.group(3)!);
      if (op == '<') {
        maxSize = _min(maxSize, bytes - 1);
      } else if (op == '<=') {
        maxSize = _min(maxSize, bytes);
      } else if (op == '>') {
        minSize = _max(minSize, bytes + 1);
      } else {
        minSize = _max(minSize, bytes);
      }
      continue;
    }
    final age = _age.firstMatch(token);
    if (age != null) {
      final days = int.parse(age.group(2)!);
      final cutoff = clock.subtract(Duration(days: days));
      if (age.group(1) == '>') {
        olderThan = _earlier(olderThan, cutoff);
      } else {
        newerThan = _later(newerThan, cutoff);
      }
      continue;
    }
    if (token == 'empty') {
      emptyOnly = true;
      continue;
    }
    if (token == 'hidden') {
      hiddenOnly = true;
      continue;
    }
    if (token.startsWith('ext:')) {
      extension = token.substring(4).replaceAll('.', '');
      continue;
    }
    if (token.startsWith('*.')) {
      extension = token.substring(2);
      continue;
    }
    if (RegExp(r'^\.[a-z0-9]+$').hasMatch(token)) {
      extension = token.substring(1);
      continue;
    }
    var word = token;
    if (word.startsWith('type:') || word.startsWith('kind:')) {
      word = word.substring(word.indexOf(':') + 1);
    }
    final kind = kindAliases[word];
    if (kind != null) {
      kinds.add(KindTerm(kind, word));
      continue;
    }
    names.add(word);
  }

  return ParsedQuery(
    names: names,
    kinds: kinds,
    extension: extension,
    minSize: minSize,
    maxSize: maxSize,
    emptyOnly: emptyOnly,
    hiddenOnly: hiddenOnly,
    olderThan: olderThan,
    newerThan: newerThan,
  );
}

SearchSnapshot? searchTree({
  required FileNode scope,
  required int scanSize,
  required String rawQuery,
  DateTime? now,
}) {
  final query = parseQuery(rawQuery, now: now);
  if (query.isEmpty) return null;

  final hits = <FileNode>[];
  final highlight = <String>{};
  final direct = <String>{};

  bool walk(FileNode node) {
    final self = node.path != scope.path && query.matches(node);
    if (self) {
      hits.add(node);
      direct.add(node.path);
    }
    var inBranch = self;
    for (final child in node.children) {
      if (walk(child)) inBranch = true;
    }
    if (inBranch) highlight.add(node.path);
    return inBranch;
  }

  walk(scope);

  final files = hits.where((node) => !node.isDirectory).toList();
  final int totalBytes;
  final bool totalsAreFiles;
  final int counted;
  if (files.isNotEmpty) {
    totalBytes = files.fold(0, (sum, node) => sum + node.size);
    totalsAreFiles = true;
    counted = files.length;
  } else {
    final folders = hits
        .where((node) => node.isDirectory)
        .map((node) => node.path)
        .toSet();
    final shallow = hits.where((node) {
      if (!node.isDirectory) return false;
      var parent = parentPath(node.path);
      while (parent != null) {
        if (folders.contains(parent)) return false;
        parent = parentPath(parent);
      }
      return true;
    }).toList();
    totalBytes = shallow.fold(0, (sum, node) => sum + node.size);
    totalsAreFiles = false;
    counted = shallow.length;
  }

  final sorted = [...hits]..sort((a, b) => b.size.compareTo(a.size));
  final shown = sorted.length > 300 ? sorted.sublist(0, 300) : sorted;
  final summary = _summary(
    matchCount: hits.length,
    counted: counted,
    totalBytes: totalBytes,
    totalsAreFiles: totalsAreFiles,
    scopeSize: scope.size,
    scanSize: scanSize,
  );

  return SearchSnapshot(
    shown: shown,
    matchCount: hits.length,
    totalBytes: totalBytes,
    totalsAreFiles: totalsAreFiles,
    highlight: highlight,
    direct: direct,
    summary: summary,
  );
}

String _summary({
  required int matchCount,
  required int counted,
  required int totalBytes,
  required bool totalsAreFiles,
  required int scopeSize,
  required int scanSize,
}) {
  if (matchCount == 0) return 'No matches in this folder';
  final noun = totalsAreFiles
      ? '${formatCount(counted)} ${counted == 1 ? 'file' : 'files'}'
      : '${formatCount(counted)} ${counted == 1 ? 'folder' : 'folders'}';
  final ofFolder = formatPercent(totalBytes, scopeSize);
  final ofScan = scanSize > 0 && scanSize != scopeSize
      ? ' · ${formatPercent(totalBytes, scanSize)} of the scan'
      : '';
  return '$noun · ${formatBytes(totalBytes)} · $ofFolder of this folder$ofScan';
}

final _agePhrase = RegExp(
  r'\b(older than|newer than|unchanged for|not changed in|not changed for)\s+(a|an|\d+)\s+(day|days|week|weeks|month|months|year|years)\b',
);
final _age = RegExp(r'^age([<>])(\d+)d$');

int _dayCount(String unit) {
  switch (unit) {
    case 'week':
    case 'weeks':
      return 7;
    case 'month':
    case 'months':
      return 30;
    case 'year':
    case 'years':
      return 365;
    default:
      return 1;
  }
}

DateTime _earlier(DateTime? current, DateTime next) =>
    current == null || next.isBefore(current) ? next : current;

DateTime _later(DateTime? current, DateTime next) =>
    current == null || next.isAfter(current) ? next : current;

final _size = RegExp(
  r'^(>=|<=|>|<)?(\d+(?:\.\d+)?)(bytes|kb|mb|gb|tb|kib|mib|gib|tib|b)$',
);
final _range = RegExp(
  r'^(\d+(?:\.\d+)?)(bytes|kb|mb|gb|tb|kib|mib|gib|tib|b)\.\.(\d+(?:\.\d+)?)(bytes|kb|mb|gb|tb|kib|mib|gib|tib|b)$',
);

String _normalize(String input) {
  var text = input.trim().toLowerCase();
  text = text.replaceAllMapped(_agePhrase, (match) {
    final word = match.group(1)!;
    final countWord = match.group(2)!;
    final unit = match.group(3)!;
    final count = countWord == 'a' || countWord == 'an'
        ? 1
        : int.parse(countWord);
    final days = count * _dayCount(unit);
    final older =
        word == 'older than' ||
        word == 'unchanged for' ||
        word == 'not changed in' ||
        word == 'not changed for';
    return 'age${older ? '>' : '<'}${days}d';
  });
  text = text.replaceAll(
    RegExp(r'\b(larger than|bigger than|greater than|at least|over)\b'),
    '>=',
  );
  text = text.replaceAll(
    RegExp(r'\b(smaller than|less than|at most|under)\b'),
    '<=',
  );
  text = text.replaceAllMapped(
    RegExp(r'(\d+(?:\.\d+)?)\s*(bytes|kb|mb|gb|tb|kib|mib|gib|tib|b)\b'),
    (match) => '${match[1]}${match[2]}',
  );
  text = text.replaceAllMapped(RegExp(r'(>=|<=|>|<)\s+'), (match) => match[1]!);
  text = text.replaceAll(RegExp(r'\s*\.\.\s*'), '..');
  return text.trim();
}

List<String> _tokenize(String input) {
  final tokens = <String>[];
  final current = StringBuffer();
  var quoted = false;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (char == '"') {
      quoted = !quoted;
      continue;
    }
    if (!quoted && (char == ' ' || char == '\t' || char == '\n')) {
      if (current.isNotEmpty) {
        tokens.add(current.toString());
        current.clear();
      }
      continue;
    }
    current.write(char);
  }
  if (current.isNotEmpty) tokens.add(current.toString());
  return tokens;
}

int _bytes(String number, String unit) {
  final value = double.parse(number);
  return (value * _multiplier(unit)).round();
}

int _multiplier(String unit) {
  switch (unit) {
    case 'kb':
      return 1000;
    case 'mb':
      return 1000000;
    case 'gb':
      return 1000000000;
    case 'tb':
      return 1000000000000;
    case 'kib':
      return 1024;
    case 'mib':
      return 1024 * 1024;
    case 'gib':
      return 1024 * 1024 * 1024;
    case 'tib':
      return 1024 * 1024 * 1024 * 1024;
    default:
      return 1;
  }
}

int _max(int? current, int next) =>
    current == null || next > current ? next : current;

int _min(int? current, int next) =>
    current == null || next < current ? next : current;
