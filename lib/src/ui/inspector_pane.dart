import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../format.dart';
import '../models/file_node.dart';
import '../models/folder_note.dart';
import '../models/large_file.dart';
import '../platform/host_actions.dart';
import '../state/scan_controller.dart';
import 'preview_target.dart';
import '../theme.dart';
import 'stamp.dart';

class InspectorPane extends StatelessWidget {
  const InspectorPane({
    super.key,
    required this.controller,
    required this.onTrash,
    required this.onTrashFile,
    required this.onFocus,
    required this.onReveal,
    required this.onRevealPath,
    required this.onPreview,
    required this.onCopy,
    required this.onShowHit,
  });

  final ScanController controller;
  final Future<void> Function(FileNode node) onTrash;
  final Future<void> Function(LargeFile file) onTrashFile;
  final ValueChanged<FileNode> onFocus;
  final ValueChanged<FileNode> onReveal;
  final ValueChanged<String> onRevealPath;
  final ValueChanged<String> onPreview;
  final ValueChanged<FileNode> onCopy;
  final ValueChanged<FileNode> onShowHit;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    return Material(
      color: UnfoColors.card,
      surfaceTintColor: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(left: BorderSide(color: UnfoColors.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SideSwitch(controller: controller),
            if (snapshot != null)
              Expanded(
                flex: 5,
                child: _Results(
                  controller: controller,
                  onShowHit: onShowHit,
                  onFocus: onFocus,
                ),
              ),
            Expanded(
              flex: snapshot == null ? 1 : 4,
              child: controller.side == SideView.largest
                  ? _LargestList(controller: controller)
                  : ListenableBuilder(
                      listenable: controller.hoverListenable,
                      builder: (context, _) {
                        final displayed =
                            controller.hovered ??
                            controller.selected ??
                            controller.current;
                        if (displayed == null) {
                          return const Center(
                            child: Text(
                              'Choose a folder to begin.',
                              style: TextStyle(color: UnfoColors.muted),
                            ),
                          );
                        }
                        return _Details(
                          node: displayed,
                          controller: controller,
                          onFocus: onFocus,
                          onReveal: onReveal,
                          onCopy: onCopy,
                        );
                      },
                    ),
            ),
            _SelectionPicture(controller: controller),
            ListenableBuilder(
              listenable: controller.hoverListenable,
              builder: (context, _) {
                final listing = controller.side == SideView.largest;
                final file = listing ? controller.highlightedFile : null;
                final displayed = listing
                    ? controller.selected
                    : controller.hovered ??
                          controller.selected ??
                          controller.current;
                return _ActionBar(
                  displayed: displayed,
                  selected: controller.selected,
                  file: file,
                  busy: controller.trashing,
                  onReveal: onReveal,
                  onRevealPath: onRevealPath,
                  onPreview: onPreview,
                  onTrash: onTrash,
                  onTrashFile: onTrashFile,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionPicture extends StatefulWidget {
  const _SelectionPicture({required this.controller});

  final ScanController controller;

  @override
  State<_SelectionPicture> createState() => _SelectionPictureState();
}

class _SelectionPictureState extends State<_SelectionPicture> {
  Timer? _wait;
  String? _path;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onPointer);
    widget.controller.hoverListenable.addListener(_onPointer);
    _path = _existing(_candidate(widget.controller));
  }

  @override
  void didUpdateWidget(_SelectionPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_onPointer);
    oldWidget.controller.hoverListenable.removeListener(_onPointer);
    widget.controller.addListener(_onPointer);
    widget.controller.hoverListenable.addListener(_onPointer);
    _onPointer();
  }

  @override
  void dispose() {
    _wait?.cancel();
    widget.controller.removeListener(_onPointer);
    widget.controller.hoverListenable.removeListener(_onPointer);
    super.dispose();
  }

  void _onPointer() {
    final next = _candidate(widget.controller);
    if (next == _path) return;
    _wait?.cancel();
    final resting = widget.controller.hovered == null;
    if (next == null || resting) {
      _show(next);
      return;
    }
    _wait = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      _show(_candidate(widget.controller));
    });
  }

  void _show(String? next) {
    final path = _existing(next);
    if (path == _path) return;
    setState(() {
      _path = path;
      _failed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    if (path == null || _failed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: UnfoColors.inset,
          borderRadius: const BorderRadius.all(Radius.circular(3)),
          border: Border.all(color: UnfoColors.line),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(3)),
          child: SizedBox(
            key: const Key('inline-preview'),
            height: 140,
            width: double.infinity,
            child: Image.file(
              File(path),
              key: ValueKey(path),
              fit: BoxFit.contain,
              cacheWidth: 640,
              cacheHeight: 280,
              errorBuilder: (context, error, stackTrace) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _path == path && !_failed) {
                    setState(() => _failed = true);
                  }
                });
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
  }
}

String? _candidate(ScanController controller) {
  if (controller.side == SideView.largest) {
    final file = controller.highlightedFile;
    if (file == null || file.isDirectory || !showsInlinePreview(file.name)) {
      return null;
    }
    return file.path;
  }
  final node = controller.hovered ?? controller.selected;
  if (node == null ||
      node.isDirectory ||
      node.synthetic ||
      !showsInlinePreview(node.name)) {
    return null;
  }
  return actionablePath(node);
}

String? _existing(String? path) {
  if (path == null || !File(path).existsSync()) return null;
  return path;
}

class _SideSwitch extends StatelessWidget {
  const _SideSwitch({required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(
        children: [
          _SideTab(
            label: 'This folder',
            selected: controller.side == SideView.folder,
            onTap: controller.showFolder,
          ),
          const SizedBox(width: 6),
          _SideTab(
            label: 'Largest',
            selected: controller.side == SideView.largest,
            onTap: controller.showLargest,
          ),
        ],
      ),
    );
  }
}

class _SideTab extends StatelessWidget {
  const _SideTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? UnfoColors.inset : Colors.transparent,
      borderRadius: const BorderRadius.all(Radius.circular(3)),
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(3)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? UnfoColors.ink : UnfoColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _LargestList extends StatelessWidget {
  const _LargestList({required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final files = controller.largest;
    if (files.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Text(
          controller.scanning
              ? 'The largest files appear when the scan finishes.'
              : 'This scan has no files to list.',
          style: const TextStyle(color: UnfoColors.muted, height: 1.35),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Biggest files in this scan',
            style: TextStyle(color: UnfoColors.faint, fontSize: 11),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (context, index) {
              final file = files[index];
              return _LargeRow(controller: controller, file: file);
            },
          ),
        ),
      ],
    );
  }
}

class _LargeRow extends StatelessWidget {
  const _LargeRow({required this.controller, required this.file});

  final ScanController controller;
  final LargeFile file;

  @override
  Widget build(BuildContext context) {
    final selected =
        controller.highlightedPath == file.path ||
        controller.selected?.path == file.path;
    final changed = formatChanged(file.modified);
    final note = folderNote(file.path, isDirectory: file.isDirectory);
    return Material(
      color: selected ? UnfoColors.inset : Colors.transparent,
      child: InkWell(
        onTap: () => controller.showLargeFile(file),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MiniStamp(color: kindColor(file.kind), size: 10),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: UnfoColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatBytes(file.size),
                    style: const TextStyle(
                      color: UnfoColors.muted,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (changed.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  changed,
                  style: const TextStyle(color: UnfoColors.faint, fontSize: 12),
                ),
              ],
              if (note != null) ...[
                const SizedBox(height: 2),
                Text(
                  note,
                  style: const TextStyle(
                    color: UnfoColors.muted,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.controller,
    required this.onShowHit,
    required this.onFocus,
  });

  final ScanController controller;
  final ValueChanged<FileNode> onShowHit;
  final ValueChanged<FileNode> onFocus;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                snapshot.summary,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              const Text(
                'Totals add matching files, so a folder is not counted twice. A size-only search with no matching files adds the folders instead.',
                style: TextStyle(
                  color: UnfoColors.faint,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: snapshot.shown.isEmpty
              ? const Center(
                  child: Text(
                    'Nothing in this folder matches.',
                    style: TextStyle(color: UnfoColors.muted),
                  ),
                )
              : ListView.builder(
                  itemCount:
                      snapshot.shown.length + (snapshot.omitted > 0 ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= snapshot.shown.length) {
                      return Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          '${formatCount(snapshot.omitted)} more not shown. The largest matches are listed.',
                          style: const TextStyle(
                            color: UnfoColors.faint,
                            fontSize: 11,
                          ),
                        ),
                      );
                    }
                    final node = snapshot.shown[index];
                    final scope = controller.current?.size ?? 0;
                    final changed = formatChanged(node.modified);
                    final detail = changed.isEmpty
                        ? '${formatBytes(node.size)} · ${formatPercent(node.size, scope)} of this folder'
                        : '${formatBytes(node.size)} · $changed · ${formatPercent(node.size, scope)} of this folder';
                    return ListTile(
                      dense: true,
                      selected: controller.selected?.path == node.path,
                      selectedTileColor: UnfoColors.bg,
                      leading: MiniStamp(color: colorFor(node), size: 14),
                      title: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        detail,
                        style: const TextStyle(
                          color: UnfoColors.faint,
                          fontSize: 11,
                        ),
                      ),
                      trailing: node.isDirectory
                          ? IconButton(
                              tooltip: 'Focus',
                              onPressed: () => onFocus(node),
                              icon: const Icon(
                                Icons.center_focus_strong,
                                size: 18,
                              ),
                            )
                          : null,
                      onTap: () => onShowHit(node),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.node,
    required this.controller,
    required this.onFocus,
    required this.onReveal,
    required this.onCopy,
  });

  final FileNode node;
  final ScanController controller;
  final ValueChanged<FileNode> onFocus;
  final ValueChanged<FileNode> onReveal;
  final ValueChanged<FileNode> onCopy;

  @override
  Widget build(BuildContext context) {
    final looking = controller.hovered != null
        ? 'Under the pointer'
        : controller.selected != null
        ? 'Selected'
        : 'This folder';
    final folderSize = controller.current?.size ?? 0;
    final scanSize = controller.root?.size ?? 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      children: [
        Row(
          children: [
            MiniStamp(color: colorFor(node), size: 16),
            const SizedBox(width: 8),
            Text(
              looking,
              style: const TextStyle(color: UnfoColors.faint, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(node.name, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          describeNode(node),
          style: const TextStyle(color: UnfoColors.muted),
        ),
        if (folderNote(node.path, isDirectory: node.isDirectory || node.grouped)
            case final note?) ...[
          const SizedBox(height: 8),
          Text(
            note,
            style: const TextStyle(
              color: UnfoColors.ink,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          formatBytes(node.shownBytes),
          style: const TextStyle(
            fontFamily: 'Fraunces',
            color: UnfoColors.ink,
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.6,
            height: 1.05,
          ),
        ),
        if (node.duplicate)
          const Text(
            'Already counted on the first copy in this scan.',
            style: TextStyle(color: UnfoColors.faint, fontSize: 12),
          )
        else if (node.logicalSize > 0 && node.logicalSize != node.size)
          Text(
            '${formatBytes(node.logicalSize)} of file data',
            style: const TextStyle(color: UnfoColors.faint, fontSize: 12),
          )
        else if (node.shownBytes >= 1000)
          Text(
            '${formatCount(node.shownBytes)} bytes',
            style: const TextStyle(color: UnfoColors.faint, fontSize: 12),
          ),
        if (node.synthetic)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'The largest items in this folder are shown on their own. This is the rest.',
              style: TextStyle(color: UnfoColors.muted, fontSize: 12),
            ),
          ),
        if (node.grouped)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'The files inside this package are included in the size above.',
              style: TextStyle(color: UnfoColors.muted, fontSize: 12),
            ),
          ),
        if (!node.duplicate) ...[
          const SizedBox(height: 12),
          _Meter(
            label: 'Of this folder',
            part: node.size,
            whole: folderSize,
            color: colorFor(node),
          ),
          const SizedBox(height: 8),
          _Meter(
            label: 'Of the scan',
            part: node.size,
            whole: scanSize,
            color: colorFor(node),
          ),
        ],
        if (node.isDirectory || node.synthetic) ...[
          const SizedBox(height: 12),
          Text(
            '${formatCount(node.fileCount)} ${node.fileCount == 1 ? 'file' : 'files'}',
            style: const TextStyle(color: UnfoColors.muted),
          ),
          if (node.skipCount > 0)
            Text(
              '${formatCount(node.skipCount)} could not be read',
              style: const TextStyle(color: UnfoColors.danger, fontSize: 12),
            ),
        ],
        const SizedBox(height: 12),
        SelectableText(
          actionablePath(node),
          style: const TextStyle(
            color: UnfoColors.muted,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => onReveal(node),
              icon: const Icon(Icons.folder_open, size: 18),
              label: Text(revealLabel()),
            ),
            if (node.isDirectory && node.hasChildren)
              OutlinedButton(
                onPressed: () => onFocus(node),
                child: const Text('Open'),
              ),
            OutlinedButton(
              onPressed: () => onCopy(node),
              child: const Text('Copy path'),
            ),
          ],
        ),
        if (node.isDirectory && node.children.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'Largest inside',
            style: TextStyle(color: UnfoColors.faint, fontSize: 11),
          ),
          const SizedBox(height: 6),
          for (final child in node.children.take(6))
            InkWell(
              onTap: () {
                if (child.isDirectory && child.hasChildren) {
                  onFocus(child);
                } else {
                  controller.select(child);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    MiniStamp(color: colorFor(child), size: 10),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        child.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatBytes(child.size),
                      style: const TextStyle(
                        color: UnfoColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({
    required this.label,
    required this.part,
    required this.whole,
    required this.color,
  });

  final String label;
  final int part;
  final int whole;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fraction = whole <= 0 ? 0.0 : (part / whole).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: UnfoColors.muted, fontSize: 12),
              ),
            ),
            Text(
              formatPercent(part, whole),
              style: const TextStyle(color: UnfoColors.text, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 7,
            backgroundColor: UnfoColors.inset,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.displayed,
    required this.selected,
    required this.file,
    required this.busy,
    required this.onReveal,
    required this.onRevealPath,
    required this.onPreview,
    required this.onTrash,
    required this.onTrashFile,
  });

  final FileNode? displayed;
  final FileNode? selected;
  final LargeFile? file;
  final bool busy;
  final ValueChanged<FileNode> onReveal;
  final ValueChanged<String> onRevealPath;
  final ValueChanged<String> onPreview;
  final Future<void> Function(FileNode node) onTrash;
  final Future<void> Function(LargeFile file) onTrashFile;

  @override
  Widget build(BuildContext context) {
    final item = displayed;
    final listed = file;
    final previewPath = previewTarget(
      listing: file != null,
      listed: listed,
      displayed: item,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: UnfoColors.line)),
      ),
      child: Row(
        children: [
          if (previewPath != null) ...[
            Tooltip(
              message: 'Space',
              child: TextButton(
                onPressed: () => onPreview(previewPath),
                child: const Text('Preview'),
              ),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: FilledButton.icon(
              onPressed: listed != null
                  ? () => onRevealPath(listed.path)
                  : item == null
                  ? null
                  : () => onReveal(item),
              icon: const Icon(Icons.folder_open, size: 18),
              label: Text(revealLabel()),
            ),
          ),
          if (listed != null || (selected != null && !selected!.synthetic)) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: busy
                  ? null
                  : listed != null
                  ? () => onTrashFile(listed)
                  : () => onTrash(selected!),
              style: TextButton.styleFrom(foregroundColor: UnfoColors.danger),
              child: Text(busy ? 'Moving…' : trashLabel),
            ),
          ],
        ],
      ),
    );
  }
}
