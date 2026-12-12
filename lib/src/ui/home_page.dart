import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../models/file_kind.dart';
import '../models/file_node.dart';
import '../models/large_file.dart';
import '../models/space_gap.dart';
import '../paths.dart';
import '../platform/host_actions.dart';
import '../platform/trash_holding.dart';
import '../state/scan_controller.dart';
import '../theme.dart';
import 'inspector_pane.dart';
import 'preview_target.dart';
import 'stamp.dart';
import 'treemap_view.dart';
import 'welcome_view.dart';
import 'window_chrome.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final ScanController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    _searchFocus.addListener(_onSearchFocus);
  }

  void _onSearchFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_onController);
    _searchFocus.removeListener(_onSearchFocus);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onController() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final spaceBanner = _spaceBanner(controller);
    final trashBytes = _trashBannerBytes(controller);
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _escape,
          const SingleActivator(LogicalKeyboardKey.enter): _enter,
          const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true):
              controller.goUp,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _searchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _searchFocus.requestFocus,
          if (!_searchFocus.hasFocus)
            const SingleActivator(LogicalKeyboardKey.space): _previewSelection,
        },
        child: Focus(
          autofocus: true,
          child: controller.root == null
              ? WelcomeView(
                  onScan: _scan,
                  onChoose: _chooseFolder,
                  error: controller.error,
                )
              : Column(
                  children: [
                    _Toolbar(
                      controller: controller,
                      search: _search,
                      searchFocus: _searchFocus,
                      onSearchChanged: _queueSearch,
                      onClearSearch: _clearSearch,
                      onHome: _confirmHome,
                      onChoose: _chooseFolder,
                      onRescan: () => _scan(controller.root!.path),
                      onReveal: () {
                        final current = controller.current;
                        if (current != null) _reveal(current);
                      },
                    ),
                    if (controller.scanning)
                      _ProgressStrip(
                        controller: controller,
                        onCancel: controller.cancelScan,
                      ),
                    if (controller.stoppedEarly && !controller.scanning)
                      const _Banner(
                        message:
                            'Scan stopped. The map shows what was read so far.',
                      ),
                    if (controller.error != null && controller.root != null)
                      _Banner(message: controller.error!),
                    if (!controller.scanning && controller.skippedSeen > 0)
                      _SkipBanner(controller: controller),
                    if (spaceBanner != null) _Banner(message: spaceBanner),
                    if (trashBytes != null) _TrashBanner(bytes: trashBytes),
                    if (controller.linksSeen > 0)
                      _Banner(
                        message:
                            '${formatCount(controller.linksSeen)} symbolic links were not followed, so their targets are not counted twice.',
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final sideBySide = constraints.maxWidth >= 980;
                          final map = Column(
                            children: [
                              Expanded(child: _map(controller)),
                              _Legend(
                                root: controller.current!,
                                onKind: (kind) => _applyQuery(kindToken(kind)),
                              ),
                            ],
                          );
                          final inspector = InspectorPane(
                            controller: controller,
                            onTrash: _trash,
                            onTrashFile: _trashFile,
                            onFocus: controller.focus,
                            onReveal: _reveal,
                            onRevealPath: _revealPath,
                            onPreview: _previewPath,
                            onCopy: _copy,
                            onShowHit: controller.showHit,
                          );
                          if (sideBySide) {
                            return Row(
                              children: [
                                Expanded(child: map),
                                SizedBox(width: 340, child: inspector),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              Expanded(flex: 3, child: map),
                              SizedBox(height: 280, child: inspector),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _map(ScanController controller) {
    final current = controller.current;
    if (current == null) return const SizedBox.expand();
    return TreemapView(
      root: current,
      navToken: controller.navToken,
      dataToken: controller.dataToken,
      scanSize: controller.root?.size ?? current.size,
      highlight: controller.snapshot?.highlight ?? const {},
      direct: controller.snapshot?.direct ?? const {},
      dim: controller.snapshot != null,
      selectedPath: controller.selected?.path,
      scanning: controller.scanning,
      onHover: controller.hover,
      onSelect: controller.select,
      onOpen: controller.focus,
      onReveal: _reveal,
      onPreview: _previewNode,
      onCopy: _copy,
      onTrash: _trash,
    );
  }

  void _queueSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      widget.controller.setQuery(value);
    });
  }

  void _applyQuery(String value) {
    _debounce?.cancel();
    _search.text = value;
    _search.selection = TextSelection.collapsed(offset: value.length);
    widget.controller.setQuery(value);
    _searchFocus.requestFocus();
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    widget.controller.setQuery('');
  }

  void _escape() {
    if (widget.controller.query.isNotEmpty || _search.text.isNotEmpty) {
      _clearSearch();
      _searchFocus.unfocus();
      return;
    }
    widget.controller.goUp();
  }

  void _enter() {
    if (_searchFocus.hasFocus) {
      _debounce?.cancel();
      widget.controller.setQuery(_search.text);
      final shown = widget.controller.snapshot?.shown ?? const [];
      if (shown.isNotEmpty) widget.controller.showHit(shown.first);
      return;
    }
    final selected = widget.controller.selected;
    if (selected == null) {
      final file = widget.controller.highlightedFile;
      if (file != null) _revealPath(file.path);
      return;
    }
    if (selected.isDirectory && selected.hasChildren) {
      widget.controller.focus(selected);
      return;
    }
    _reveal(selected);
  }

  Future<void> _confirmHome() async {
    final scanning = widget.controller.scanning;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Back to the start?'),
          content: Text(
            scanning
                ? 'The scan stops. Unfo leaves this folder and returns to the start screen.'
                : 'Unfo leaves this folder and returns to the start screen.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Go to the start'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    _clearSearch();
    await widget.controller.closeScan();
  }

  Future<void> _chooseFolder() async {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final selected = await getDirectoryPath(
      initialDirectory: home,
      confirmButtonText: 'Scan',
    );
    if (!mounted || selected == null) return;
    await _scan(selected);
  }

  Future<void> _scan(String path) {
    return widget.controller.scan(path);
  }

  Future<void> _trashFile(LargeFile file) {
    return _confirmTrash(
      name: file.name,
      path: file.path,
      size: file.size,
      move: () => widget.controller.moveLargeToTrash(file),
    );
  }

  Future<void> _trash(FileNode node) {
    return _confirmTrash(
      name: node.name,
      path: node.path,
      size: node.size,
      move: () => widget.controller.moveNodeToTrash(node),
    );
  }

  Future<void> _confirmTrash({
    required String name,
    required String path,
    required int size,
    required Future<String?> Function() move,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Move “$name” to the $trashLabel?'),
          content: Text(
            '${formatBytes(size)} will leave its current folder and sit in the $trashLabel until you empty it.\n\n$path',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: UnfoColors.danger,
                foregroundColor: UnfoColors.ivory,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text('Move to $trashLabel'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final error = await move();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? 'Moved $name to the $trashLabel.')),
    );
  }

  void _previewSelection() {
    final controller = widget.controller;
    final listing = controller.side == SideView.largest;
    final path = previewTarget(
      listing: listing,
      listed: listing ? controller.highlightedFile : null,
      displayed: listing
          ? controller.selected
          : controller.hovered ?? controller.selected,
    );
    if (path == null) return;
    _previewPath(path);
  }

  Future<void> _previewNode(FileNode node) =>
      _previewPath(actionablePath(node));

  Future<void> _previewPath(String path) async {
    try {
      await previewItem(path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _reveal(FileNode node) => _revealPath(actionablePath(node));

  Future<void> _revealPath(String path) async {
    try {
      await revealInFileManager(path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _copy(FileNode node) async {
    await Clipboard.setData(ClipboardData(text: actionablePath(node)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied the path.')));
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.search,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onHome,
    required this.onChoose,
    required this.onRescan,
    required this.onReveal,
  });

  final ScanController controller;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onHome;
  final VoidCallback onChoose;
  final VoidCallback onRescan;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final volume = controller.volume;
    final files = controller.scanning
        ? controller.filesSeen
        : controller.root?.fileCount ?? 0;
    final bytes = controller.scanning
        ? controller.bytesSeen
        : controller.root?.size ?? 0;
    final rootPath = controller.root?.path;
    final diskUsed =
        !controller.scanning && rootPath != null && isDiskRoot(rootPath)
        ? volumeUsedBytes(volume)
        : null;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: UnfoColors.paper,
        border: Border(bottom: BorderSide(color: UnfoColors.line)),
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: WindowDragRegion()),
          Padding(
            padding: EdgeInsets.fromLTRB(12, 8 + windowTopBand(), 12, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return _toolbarRow(
                  context,
                  constraints.maxWidth,
                  files: files,
                  bytes: bytes,
                  freeBytes: volume?.availableBytes,
                  diskUsed: diskUsed,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbarRow(
    BuildContext context,
    double rowWidth, {
    required int files,
    required int bytes,
    required int? freeBytes,
    required int? diskUsed,
  }) {
    return Row(
      children: [
        Tooltip(
          message: 'Start screen',
          child: InkWell(
            onTap: onHome,
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UnfoMark(size: 28),
                  SizedBox(width: 8),
                  Text(
                    'Unfo',
                    style: TextStyle(
                      fontFamily: 'Fraunces',
                      color: UnfoColors.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Enclosing folder',
          onPressed: controller.canGoUp ? controller.goUp : null,
          icon: const Icon(Icons.arrow_upward),
        ),
        Expanded(child: _Crumbs(controller: controller)),
        const SizedBox(width: 12),
        IgnorePointer(
          child: _CountLabel(
            files: files,
            bytes: bytes,
            freeBytes: freeBytes,
            diskUsed: diskUsed,
            width: _countSlotWidth(context, rowWidth),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 220,
          child: ListenableBuilder(
            listenable: search,
            builder: (context, _) {
              return TextField(
                controller: search,
                focusNode: searchFocus,
                onChanged: onSearchChanged,
                textAlignVertical: TextAlignVertical.center,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  color: UnfoColors.ink,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Names, >500mb, older than 1 year',
                  hintStyle: const TextStyle(
                    fontFamily: 'Outfit',
                    color: UnfoColors.faint,
                    fontSize: 13,
                  ),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: onClearSearch,
                          icon: const Icon(Icons.close, size: 16),
                        ),
                  filled: true,
                  fillColor: UnfoColors.inset,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: UnfoColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: UnfoColors.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(
                      color: UnfoColors.ocean,
                      width: 1.4,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        IconButton(
          tooltip: revealLabel(),
          onPressed: onReveal,
          icon: const Icon(Icons.my_location),
        ),
        IconButton(
          tooltip: 'Scan again',
          onPressed: controller.scanning ? null : onRescan,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Choose a folder',
          onPressed: onChoose,
          icon: const Icon(Icons.folder_open),
        ),
      ],
    );
  }
}

/// Room kept for the title, up button, search field, and action buttons.
/// The totals use whatever is left, up to the width of a full count, so a
/// narrow window ellipsizes the totals instead of shoving the search aside.
const _countReserved = 128.0 + 48 + 8 + 12 + 12 + 220 + 48 * 3;

double _countSlotWidth(BuildContext context, double rowWidth) {
  final style = DefaultTextStyle.of(context).style.merge(_CountLabel.style);
  final natural = _CountLabel.naturalWidth(style);
  final room = rowWidth - _countReserved;
  final cap = room < 0 ? 0.0 : room;
  return natural < cap ? natural : cap;
}

/// Right-hand file totals. The slot width stays constant so the search
/// field and toolbar buttons do not slide while a scan reports new totals.
class _CountLabel extends StatelessWidget {
  const _CountLabel({
    required this.files,
    required this.bytes,
    required this.freeBytes,
    required this.diskUsed,
    required this.width,
  });

  final int files;
  final int bytes;
  final int? freeBytes;
  final int? diskUsed;
  final double width;

  static const style = TextStyle(
    color: UnfoColors.muted,
    fontSize: 12,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static final Map<int, double> _natural = {};

  static double naturalWidth(TextStyle style) {
    final key = Object.hash(
      style.fontFamily,
      style.fontSize,
      style.fontWeight,
      style.letterSpacing,
    );
    final cached = _natural[key];
    if (cached != null) return cached;
    var width = 0.0;
    for (final unit in ['B', 'KB', 'MB', 'GB', 'TB', 'PB']) {
      final painter = TextPainter(
        text: TextSpan(
          text:
              '8,888,888,888 files · 888.8 $unit mapped · 888.8 $unit on disk',
          style: style,
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width > width) width = painter.width;
      painter.dispose();
    }
    final measured = width.ceilToDouble();
    _natural[key] = measured;
    return measured;
  }

  @override
  Widget build(BuildContext context) {
    final counted = '${formatCount(files)} files · ${formatBytes(bytes)}';
    final summary = diskUsed == null
        ? (freeBytes == null
              ? counted
              : '$counted · ${formatBytes(freeBytes!)} free')
        : '$counted mapped · ${formatBytes(diskUsed!)} on disk';
    return SizedBox(
      width: width,
      child: Text(
        summary,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: style,
      ),
    );
  }
}

class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      hitTestBehavior: HitTestBehavior.deferToChild,
      child: Row(
        children: [
          for (var i = 0; i < controller.stack.length; i++) ...[
            if (i > 0)
              const Icon(
                Icons.chevron_right,
                size: 16,
                color: UnfoColors.faint,
              ),
            if (i == controller.stack.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  controller.stack[i].name,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: UnfoColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              TextButton(
                onPressed: () => controller.jumpTo(i),
                child: Text(controller.stack[i].name),
              ),
          ],
        ],
      ),
    );
  }
}

class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({required this.controller, required this.onCancel});

  final ScanController controller;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${formatCount(controller.filesSeen)} files · ${formatBytes(controller.bytesSeen)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: UnfoColors.text,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      tailPath(controller.statusPath ?? 'Starting…'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: UnfoColors.faint,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: onCancel, child: const Text('Stop')),
            ],
          ),
        ),
      ],
    );
  }
}

/// Trash worth mentioning. A few kilobytes are not a reason for a banner.
const _trashBannerFloor = 1000 * 1000;

int? _trashBannerBytes(ScanController controller) {
  final bytes = controller.trashHolding;
  if (bytes == null || bytes < _trashBannerFloor) return null;
  return bytes;
}

String? _spaceBanner(ScanController controller) {
  final root = controller.root;
  if (root == null || !isDiskRoot(root.path)) return null;
  final volume = controller.volume;
  if (controller.scanning || volume == null) return hiddenSpaceNote(root.path);
  final gap = measureSpaceGap(
    scanned: root.size,
    totalBytes: volume.totalBytes,
    availableBytes: volume.availableBytes,
  );
  if (gap == null) return null;
  return spaceGapText(
    gap,
    skipped: controller.skippedSeen > 0,
    cause: unseenCause(),
  );
}

class _TrashBanner extends StatelessWidget {
  const _TrashBanner({required this.bytes});

  final int bytes;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: UnfoColors.inset,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'The $trashLabel is holding ${formatBytes(bytes)}. Emptying it is what frees that space.',
              style: const TextStyle(color: UnfoColors.muted, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () async {
              try {
                await openTrash();
              } catch (error) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('$error')));
              }
            },
            child: Text('Open $trashLabel'),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: UnfoColors.inset,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        message,
        style: const TextStyle(color: UnfoColors.muted, fontSize: 12),
      ),
    );
  }
}

class _SkipBanner extends StatelessWidget {
  const _SkipBanner({required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final count = controller.skippedSeen;
    final mac = Platform.isMacOS;
    return Container(
      width: double.infinity,
      color: UnfoColors.inset,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              mac
                  ? '$count locations could not be read. Full Disk Access includes Mail, backups, and other protected folders.'
                  : '$count locations could not be read because the system denied access.',
              style: const TextStyle(color: UnfoColors.muted, fontSize: 12),
            ),
          ),
          if (controller.skipSamples.isNotEmpty)
            TextButton(
              onPressed: () => _showSkipped(context),
              child: const Text('Show'),
            ),
          if (mac)
            TextButton(
              onPressed: openFullDiskAccessSettings,
              child: const Text('Full Disk Access'),
            ),
        ],
      ),
    );
  }

  void _showSkipped(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Could not read'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final path in controller.skipSamples)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SelectableText(
                        path,
                        style: const TextStyle(
                          fontSize: 12,
                          color: UnfoColors.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.root, required this.onKind});

  final FileNode root;
  final ValueChanged<FileKind> onKind;

  @override
  Widget build(BuildContext context) {
    final kinds = <FileKind>{};
    for (final child in root.children) {
      kinds.add(displayKind(child));
    }
    if (kinds.isEmpty) return const SizedBox(height: 8);
    final ordered = FileKind.values.where(kinds.contains).toList();
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final kind in ordered)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                backgroundColor: UnfoColors.ivory,
                side: const BorderSide(color: UnfoColors.line),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(3)),
                ),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MiniStamp(color: kindColor(kind)),
                    const SizedBox(width: 6),
                    Text(
                      kindLabel(kind),
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12,
                        color: UnfoColors.ink,
                      ),
                    ),
                  ],
                ),
                onPressed: () => onKind(kind),
              ),
            ),
        ],
      ),
    );
  }
}
