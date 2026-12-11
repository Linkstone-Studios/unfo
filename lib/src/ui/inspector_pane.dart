import 'package:flutter/material.dart';

import '../format.dart';
import '../models/file_node.dart';
import '../platform/host_actions.dart';
import '../state/scan_controller.dart';
import '../theme.dart';
import 'stamp.dart';

class InspectorPane extends StatelessWidget {
  const InspectorPane({
    super.key,
    required this.controller,
    required this.onTrash,
    required this.onFocus,
    required this.onReveal,
    required this.onCopy,
    required this.onShowHit,
  });

  final ScanController controller;
  final Future<void> Function(FileNode node) onTrash;
  final ValueChanged<FileNode> onFocus;
  final ValueChanged<FileNode> onReveal;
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
              child: ListenableBuilder(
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
            ListenableBuilder(
              listenable: controller.hoverListenable,
              builder: (context, _) {
                return _ActionBar(
                  displayed:
                      controller.hovered ??
                      controller.selected ??
                      controller.current,
                  selected: controller.selected,
                  busy: controller.trashing,
                  onReveal: onReveal,
                  onTrash: onTrash,
                );
              },
            ),
          ],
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
                        '${formatBytes(node.size)} · ${formatPercent(node.size, scope)} of this folder',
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
    required this.busy,
    required this.onReveal,
    required this.onTrash,
  });

  final FileNode? displayed;
  final FileNode? selected;
  final bool busy;
  final ValueChanged<FileNode> onReveal;
  final Future<void> Function(FileNode node) onTrash;

  @override
  Widget build(BuildContext context) {
    final item = displayed;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: UnfoColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: item == null ? null : () => onReveal(item),
              icon: const Icon(Icons.folder_open, size: 18),
              label: Text(revealLabel()),
            ),
          ),
          if (selected != null && !selected!.synthetic) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: busy ? null : () => onTrash(selected!),
              style: TextButton.styleFrom(foregroundColor: UnfoColors.danger),
              child: Text(busy ? 'Moving…' : trashLabel),
            ),
          ],
        ],
      ),
    );
  }
}
