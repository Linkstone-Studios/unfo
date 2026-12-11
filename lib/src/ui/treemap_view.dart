import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../format.dart';
import '../models/file_node.dart';
import '../platform/host_actions.dart';
import '../theme.dart';
import '../treemap/layout.dart';
import 'stamp.dart';

class TreemapView extends StatefulWidget {
  const TreemapView({
    super.key,
    required this.root,
    required this.navToken,
    required this.dataToken,
    required this.scanSize,
    required this.highlight,
    required this.direct,
    required this.dim,
    required this.selectedPath,
    required this.scanning,
    required this.onHover,
    required this.onSelect,
    required this.onOpen,
    required this.onReveal,
    required this.onPreview,
    required this.onCopy,
    required this.onTrash,
  });

  final FileNode root;
  final int navToken;
  final int dataToken;
  final int scanSize;
  final Set<String> highlight;
  final Set<String> direct;
  final bool dim;
  final String? selectedPath;
  final bool scanning;
  final ValueChanged<FileNode?> onHover;
  final ValueChanged<FileNode?> onSelect;
  final ValueChanged<FileNode> onOpen;
  final ValueChanged<FileNode> onReveal;
  final ValueChanged<FileNode> onPreview;
  final ValueChanged<FileNode> onCopy;
  final Future<void> Function(FileNode node) onTrash;

  @override
  State<TreemapView> createState() => _TreemapViewState();
}

class _TreemapViewState extends State<TreemapView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Listenable _repaint;
  final _mapTick = _Tick();
  final _cursor = ValueNotifier<Offset>(Offset.zero);
  final _labels = _Labels();
  final _fillPaint = Paint();
  final _strokePaint = Paint()..style = PaintingStyle.stroke;
  final _paperPaint = Paint()..color = UnfoColors.paper;
  final List<_Placed> _placed = [];
  final List<_Ghost> _ghostDraw = [];

  var _rewinding = false;
  var _epoch = 0;
  String? _cacheKey;
  List<TreemapTile>? _cache;
  (int, double, double, double)? _placedKey;
  Size _layoutSize = Size.zero;
  final Map<String, _Stamp> _from = {};
  Map<String, _Stamp> _painted = {};
  List<_GhostSpec> _ghosts = const [];
  _Zoom? _zoom;
  int? _ghostNav;
  String _previousRoot = '';
  String? _hoverPath;
  FileNode? _hoverNode;
  DateTime? _lastFileTap;
  String? _lastFilePath;
  String? _chromeSelected;
  bool? _chromeDim;
  Set<String>? _chromeHighlight;
  Set<String>? _chromeDirect;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      value: 1,
    );
    _anim.addStatusListener(_onAnimationStatus);
    _repaint = Listenable.merge([_anim, _mapTick]);
  }

  @override
  void didUpdateWidget(TreemapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final navigated =
        widget.navToken != oldWidget.navToken ||
        widget.root.path != oldWidget.root.path;
    final dataChanged = widget.dataToken != oldWidget.dataToken;
    if (!navigated && !dataChanged) return;
    _rewinding = true;
    if (navigated) {
      _previousRoot = oldWidget.root.path;
      _from
        ..clear()
        ..addAll(_painted);
      _cacheKey = null;
      _ghostNav = null;
      _hoverPath = null;
      _hoverNode = null;
      _anim.stop();
      _anim.value = 0;
      _anim.forward();
    } else {
      _from.clear();
      _cacheKey = null;
      _ghostNav = null;
      _ghosts = const [];
      if (_anim.value != 1) _anim.value = 1;
    }
    _rewinding = false;
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (_rewinding || !mounted || status != AnimationStatus.completed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _rewinding = true;
    _anim.removeStatusListener(_onAnimationStatus);
    _anim.dispose();
    _mapTick.dispose();
    _cursor.dispose();
    _labels.clear();
    super.dispose();
  }

  double get _travel {
    if (!_anim.isAnimating && (_from.isEmpty || _anim.value == 1)) return 1;
    return Curves.easeInOutCubic.transform(_anim.value.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.width < 8 || size.height < 8) return const SizedBox.expand();
        _sync(size);
        final hover = _hoverNode;
        final empty = (_cache?.isEmpty ?? true) && _ghosts.isEmpty;
        return MouseRegion(
          cursor: hover == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          onHover: (event) => _move(event.localPosition),
          onExit: (_) => _clearHover(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _tap,
            onSecondaryTapUp: _menu,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: _anim.isAnimating,
                      painter: _MapPainter(
                        epoch: _epoch,
                        repaint: _repaint,
                        paintMap: _paintMap,
                      ),
                    ),
                  ),
                ),
                if (empty)
                  Center(
                    child: Text(
                      _emptyMessage(),
                      style: const TextStyle(color: UnfoColors.muted),
                    ),
                  ),
                if (hover != null)
                  ValueListenableBuilder<Offset>(
                    valueListenable: _cursor,
                    builder: (context, cursor, child) {
                      return Positioned(
                        left: _cardLeft(size, cursor),
                        top: _cardTop(size, cursor),
                        child: child!,
                      );
                    },
                    child: IgnorePointer(
                      child: _HoverCard(
                        node: hover,
                        folderSize: widget.root.size,
                        scanSize: widget.scanSize,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _sync(Size size) {
    final key =
        '${widget.root.path}|${widget.dataToken}|${size.width.toStringAsFixed(1)}|${size.height.toStringAsFixed(1)}';
    var changed = false;
    if (_cacheKey != key || _cache == null) {
      _cache = layoutTreemap(widget.root, size);
      _cacheKey = key;
      _ghostNav = null;
      _ensureGhosts(_cache!, size);
      changed = true;
    }
    if (widget.selectedPath != _chromeSelected ||
        widget.dim != _chromeDim ||
        !_sameMembers(widget.highlight, _chromeHighlight) ||
        !_sameMembers(widget.direct, _chromeDirect)) {
      _chromeSelected = widget.selectedPath;
      _chromeDim = widget.dim;
      _chromeHighlight = widget.highlight;
      _chromeDirect = widget.direct;
      changed = true;
    }
    if (changed || _layoutSize != size) {
      if (changed) _epoch++;
      _layoutSize = size;
    }
  }

  void _paintMap(Canvas canvas, Size size) {
    if (size != _layoutSize) _sync(size);
    final travel = _travel;
    _ensurePlaced(size, travel);
    if (_labels.length > 900) _labels.clear();
    _draw(canvas, size, travel);
  }

  void _ensurePlaced(Size size, double travel) {
    final key = (_epoch, travel, size.width, size.height);
    if (_placedKey == key) return;
    _placedKey = key;
    _fillPlaced(size, travel);
  }

  void _fillPlaced(Size size, double travel) {
    final tiles = _cache ?? const <TreemapTile>[];
    _placed.clear();
    _ghostDraw.clear();
    _zoom = null;
    final painted = <String, _Stamp>{};
    if (travel >= 1) {
      for (final tile in tiles) {
        final color = colorFor(tile.node);
        painted[tile.node.path] = _Stamp(_norm(tile.rect, size), color);
        _placed.add(
          _Placed(
            node: tile.node,
            rect: tile.rect,
            color: color,
            opacity: 1,
            reservesHeader: tile.reservesHeader,
          ),
        );
      }
      _painted = painted;
      return;
    }

    final history = _from.isNotEmpty;
    for (final tile in tiles) {
      final norm = _norm(tile.rect, size);
      final hadOwn = history && _from.containsKey(tile.node.path);
      final ancestor = hadOwn || !history ? null : _ancestor(tile.node.path);
      final from = hadOwn ? _from[tile.node.path]!.rect : (ancestor ?? norm);
      final shown = _lerp(from, norm, travel);
      final opacity = hadOwn
          ? 1.0
          : (ancestor != null ? 0.45 + 0.55 * travel : travel);
      final color = colorFor(tile.node);
      painted[tile.node.path] = _Stamp(shown, color);
      _placed.add(
        _Placed(
          node: tile.node,
          rect: _pixel(shown, size),
          color: color,
          opacity: opacity,
          reservesHeader: tile.reservesHeader,
        ),
      );
    }
    _painted = painted;
    for (final ghost in _ghosts) {
      _ghostDraw.add(
        _Ghost(
          _pixel(_lerp(ghost.from, ghost.to, travel), size),
          ghost.color,
          1 - travel,
        ),
      );
    }
    final entered = _from[widget.root.path];
    if (entered != null) {
      _zoom = _Zoom(
        _pixel(_lerp(entered.rect, const _NRect(0, 0, 1, 1), travel), size),
        entered.color,
      );
    }
  }

  void _draw(Canvas canvas, Size size, double travel) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, _paperPaint);
    final opening = _zoom;
    if (opening != null) {
      _fillPaint.color = opening.color;
      canvas.drawRect(opening.rect, _fillPaint);
    }
    for (final ghost in _ghostDraw) {
      if (ghost.opacity < 0.03) continue;
      final rect = _gap(ghost.rect);
      _fillPaint.color = ghost.color.withValues(alpha: ghost.opacity * 0.55);
      canvas.drawRect(rect, _fillPaint);
    }
    final hover = _hoverPath;
    final dim = widget.dim;
    final highlight = widget.highlight;
    for (final tile in _placed) {
      _drawTile(
        canvas,
        tile,
        hover: hover,
        dim: dim,
        highlight: highlight,
        travel: travel,
      );
    }
    _drawStrokes(canvas, hover);
  }

  void _drawTile(
    Canvas canvas,
    _Placed tile, {
    required String? hover,
    required bool dim,
    required Set<String> highlight,
    required double travel,
  }) {
    final lit = !dim || highlight.contains(tile.node.path);
    var field = tile.color;
    if (!lit) {
      field = Color.lerp(field, UnfoColors.paper, 0.72)!;
    } else if (tile.node.path == hover) {
      field = Color.lerp(field, Colors.white, 0.14)!;
    }
    final opacity = tile.opacity.clamp(0.0, 1.0);
    final rect = _gap(tile.rect);
    final face = creamFace(rect, header: tile.reservesHeader);
    _fillPaint.color = field.withValues(alpha: opacity);
    canvas.drawRect(rect, _fillPaint);
    if (face != null && opacity > 0.35) {
      final ivory = Color.lerp(
        UnfoColors.ivory,
        UnfoColors.paper,
        lit ? 0 : 0.72,
      )!;
      _fillPaint.color = ivory.withValues(alpha: opacity);
      canvas.drawRect(face, _fillPaint);
    }
    if (face != null &&
        opacity > 0.88 &&
        rect.shortestSide >= 68 &&
        face.shortestSide >= 28) {
      paintPerforations(canvas, rect, alpha: lit ? opacity : opacity * 0.45);
    }
    if (opacity > 0.5) {
      _label(
        canvas,
        tile,
        face ?? rect,
        field,
        onFace: face != null,
        lit: lit,
        travel: travel,
      );
    }
  }

  void _drawStrokes(Canvas canvas, String? hover) {
    final selected = widget.selectedPath;
    final direct = widget.direct;
    for (final tile in _placed) {
      final isSelected = tile.node.path == selected;
      final isHovered = tile.node.path == hover;
      final matched = direct.contains(tile.node.path);
      if (!isSelected && !isHovered && !matched) continue;
      final rect = _gap(tile.rect);
      if (isSelected) {
        _stroke(canvas, rect.deflate(1.1), 2.4, UnfoColors.ink);
        _stroke(canvas, rect.deflate(3.2), 1.15, UnfoColors.ivory);
      } else {
        _stroke(
          canvas,
          rect.deflate(1.1),
          matched ? 1.8 : 1.4,
          matched ? UnfoColors.red : UnfoColors.ink.withValues(alpha: 0.7),
        );
      }
    }
  }

  void _stroke(Canvas canvas, Rect rect, double width, Color color) {
    _strokePaint
      ..strokeWidth = width
      ..color = color;
    canvas.drawRect(rect, _strokePaint);
  }

  void _ensureGhosts(List<TreemapTile> tiles, Size size) {
    if (_ghostNav == widget.navToken) return;
    _ghostNav = widget.navToken;
    if (_from.isEmpty) {
      _ghosts = const [];
      return;
    }
    final live = <String>{for (final tile in tiles) tile.node.path};
    final shared = _previousRoot == widget.root.path
        ? null
        : _ghostTarget(tiles, size);
    final specs = <_GhostSpec>[];
    for (final entry in _from.entries) {
      if (live.contains(entry.key) || entry.key == widget.root.path) continue;
      final area = entry.value.rect.w * entry.value.rect.h;
      if (area < 0.00008) continue;
      specs.add(
        _GhostSpec(
          entry.value.rect,
          shared ?? entry.value.rect,
          entry.value.color,
        ),
      );
    }
    specs.sort((a, b) => (b.from.w * b.from.h).compareTo(a.from.w * a.from.h));
    _ghosts = specs.length > 400 ? specs.sublist(0, 400) : specs;
  }

  _NRect _ghostTarget(List<TreemapTile> tiles, Size size) {
    for (final tile in tiles) {
      if (tile.node.path == _previousRoot) return _norm(tile.rect, size);
    }
    final entered = _from[widget.root.path];
    if (entered != null) return entered.rect;
    return const _NRect(0.42, 0.42, 0.16, 0.16);
  }

  _NRect? _ancestor(String path) {
    var parent = _parent(path);
    while (parent != null) {
      final stamp = _from[parent];
      if (stamp != null) return stamp.rect;
      parent = _parent(parent);
    }
    return null;
  }

  /// Sliding inside one block only moves the card. The stamps repaint when
  /// the block under the pointer changes.
  void _move(Offset position) {
    final hit = _hit(position);
    final path = hit?.node.path;
    final pathChanged = path != _hoverPath;
    if (pathChanged) {
      _hoverPath = path;
      _hoverNode = hit?.node;
      widget.onHover(hit?.node);
      _mapTick.ping();
    }
    if (_hoverNode != null) _cursor.value = position;
    if (pathChanged) setState(() {});
  }

  void _clearHover() {
    if (_hoverNode == null && _hoverPath == null) return;
    _hoverPath = null;
    _hoverNode = null;
    widget.onHover(null);
    _mapTick.ping();
    setState(() {});
  }

  void _tap(TapUpDetails details) {
    final hit = _hit(details.localPosition);
    if (hit == null) return;
    if (hit.node.isDirectory && hit.node.children.isNotEmpty) {
      widget.onOpen(hit.node);
      return;
    }
    widget.onSelect(hit.node);
    final now = DateTime.now();
    if (_lastFilePath == hit.node.path &&
        _lastFileTap != null &&
        now.difference(_lastFileTap!) < const Duration(milliseconds: 400)) {
      widget.onReveal(hit.node);
    }
    _lastFileTap = now;
    _lastFilePath = hit.node.path;
  }

  Future<void> _menu(TapUpDetails details) async {
    final hit = _hit(details.localPosition);
    if (hit == null) return;
    widget.onSelect(hit.node);
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(details.globalPosition.dx, details.globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    );
    final choice = await showMenu<String>(
      context: context,
      position: position,
      color: UnfoColors.raised,
      items: [
        if (!hit.node.synthetic)
          const PopupMenuItem(value: 'preview', child: Text('Preview')),
        PopupMenuItem(value: 'reveal', child: Text(revealLabel())),
        if (hit.node.isDirectory && hit.node.hasChildren)
          const PopupMenuItem(value: 'focus', child: Text('Open')),
        const PopupMenuItem(value: 'copy', child: Text('Copy path')),
        if (!hit.node.synthetic)
          PopupMenuItem(value: 'trash', child: Text('Move to $trashLabel')),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'focus':
        widget.onOpen(hit.node);
      case 'preview':
        widget.onPreview(hit.node);
      case 'reveal':
        widget.onReveal(hit.node);
      case 'copy':
        widget.onCopy(hit.node);
      case 'trash':
        await widget.onTrash(hit.node);
    }
  }

  _Placed? _hit(Offset position) {
    for (var i = _placed.length - 1; i >= 0; i--) {
      final tile = _placed[i];
      if (tile.rect.width < 2 || tile.rect.height < 2) continue;
      if (tile.rect.contains(position)) return tile;
    }
    return null;
  }

  double _cardLeft(Size size, Offset cursor) {
    const width = 300.0;
    var left = cursor.dx + 16;
    if (left + width > size.width - 8) left = cursor.dx - width - 16;
    if (left < 8) left = 8;
    return left;
  }

  double _cardTop(Size size, Offset cursor) {
    const height = 168.0;
    var top = cursor.dy + 18;
    if (top + height > size.height - 8) top = cursor.dy - height - 12;
    if (top < 8) top = 8;
    return top;
  }

  String _emptyMessage() {
    if (widget.scanning && widget.root.children.isEmpty) {
      return 'Reading this folder…';
    }
    if (widget.root.fileCount > 0 && widget.root.size == 0) {
      return 'These files are empty, so they take no space on the map.';
    }
    if (widget.root.skipCount > 0) return 'Nothing here could be read.';
    return 'This folder is empty.';
  }

  void _label(
    Canvas canvas,
    _Placed tile,
    Rect rect,
    Color field, {
    required bool onFace,
    required bool lit,
    required double travel,
  }) {
    if (rect.width < 36 || rect.height < 14) return;
    canvas.save();
    canvas.clipRect(rect);
    final base = onFace ? stampInk(tile.color) : _ink(field);
    final ink = lit ? base : base.withValues(alpha: 0.55);
    final quiet = ink.withValues(alpha: onFace ? 0.72 : 0.86);
    final name = tile.node.name;
    final pad = onFace ? 7.0 : 6.0;
    if (onFace &&
        !tile.reservesHeader &&
        rect.width >= 140 &&
        rect.height >= 58) {
      _denomination(
        canvas,
        rect,
        name,
        formatBytes(tile.node.size),
        ink,
        travel,
      );
      canvas.restore();
      return;
    }
    final singleLine = tile.reservesHeader || rect.height < 36;
    if (singleLine) {
      final sizeLabel = formatBytes(tile.node.size);
      final showSize = rect.width >= 132;
      final nameWidth = _snap(
        showSize ? rect.width - 78 : rect.width - pad * 2,
        travel,
        16,
      );
      _text(
        canvas,
        rect.left + pad,
        0,
        nameWidth,
        name,
        _snap(rect.height < 20 ? 11 : 12, travel, 1),
        FontWeight.w600,
        ink,
        centerIn: rect,
      );
      if (showSize) {
        _text(
          canvas,
          rect.right - 68,
          0,
          _snap(60, travel, 16),
          sizeLabel,
          11,
          FontWeight.w500,
          quiet,
          align: TextAlign.right,
          centerIn: rect,
        );
      }
    } else if (rect.height >= 40 && rect.width >= 64) {
      final width = _snap(rect.width - pad * 2, travel, 16);
      _text(
        canvas,
        rect.left + pad,
        rect.top + 6,
        width,
        name,
        _snap(rect.width > 180 ? 13 : 12, travel, 1),
        FontWeight.w600,
        ink,
      );
      _text(
        canvas,
        rect.left + pad,
        rect.top + 22,
        width,
        formatBytes(tile.node.size),
        11,
        FontWeight.w500,
        quiet,
      );
    } else {
      _text(
        canvas,
        rect.left + pad,
        0,
        _snap(rect.width - pad * 2, travel, 16),
        name,
        11,
        FontWeight.w600,
        ink,
        centerIn: rect,
      );
    }
    canvas.restore();
  }

  void _denomination(
    Canvas canvas,
    Rect rect,
    String name,
    String bytes,
    Color ink,
    double travel,
  ) {
    final nameSize = _snap(
      (rect.shortestSide * 0.05).clamp(12.0, 18.0),
      travel,
      1,
    );
    final bytesSize = _snap(
      (rect.shortestSide * 0.13).clamp(16.0, 42.0),
      travel,
      1,
    );
    final width = _snap(rect.width - 28, travel, 16);
    final namePainter = _labels.line(
      text: name,
      family: 'Outfit',
      size: nameSize,
      weight: FontWeight.w600,
      color: ink,
      maxWidth: width,
      align: TextAlign.center,
    );
    final bytesPainter = _labels.line(
      text: bytes,
      family: 'Fraunces',
      size: bytesSize,
      weight: FontWeight.w600,
      color: ink,
      maxWidth: width,
      align: TextAlign.center,
      height: 1,
      letterSpacing: -0.4,
    );
    const gap = 6.0;
    final total = namePainter.height + gap + bytesPainter.height;
    final top = rect.top + (rect.height - total) / 2;
    namePainter.paint(
      canvas,
      Offset(rect.left + (rect.width - namePainter.width) / 2, top),
    );
    bytesPainter.paint(
      canvas,
      Offset(
        rect.left + (rect.width - bytesPainter.width) / 2,
        top + namePainter.height + gap,
      ),
    );
  }

  void _text(
    Canvas canvas,
    double x,
    double y,
    double maxWidth,
    String value,
    double size,
    FontWeight weight,
    Color color, {
    TextAlign align = TextAlign.left,
    Rect? centerIn,
  }) {
    if (maxWidth < 8) return;
    final painter = _labels.line(
      text: value,
      family: 'Outfit',
      size: size,
      weight: weight,
      color: color,
      maxWidth: maxWidth,
      align: align,
    );
    final top = centerIn == null
        ? y
        : centerIn.top + (centerIn.height - painter.height) / 2;
    painter.paint(canvas, Offset(x, top));
  }

  Color _ink(Color fill) {
    return fill.computeLuminance() > 0.34 ? UnfoColors.ink : UnfoColors.ivory;
  }
}

class _HoverCard extends StatelessWidget {
  const _HoverCard({
    required this.node,
    required this.folderSize,
    required this.scanSize,
  });

  final FileNode node;
  final int folderSize;
  final int scanSize;

  @override
  Widget build(BuildContext context) {
    final ofScan = scanSize > 0 && scanSize != folderSize
        ? ' · ${formatPercent(node.size, scanSize)} of the scan'
        : '';
    final where = actionablePath(node);
    final hint = node.isDirectory
        ? (node.hasChildren ? 'Click to open' : 'Empty folder')
        : 'Double-click to ${revealLabel().toLowerCase()}';
    final ink = stampInk(colorFor(node));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: UnfoColors.ivory,
          border: Border.all(color: colorFor(node), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: UnfoColors.ink.withValues(alpha: 0.14),
              offset: const Offset(4, 4),
              blurRadius: 0,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(height: 6, color: colorFor(node)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    describeNode(node).toUpperCase(),
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      color: ink,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    node.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Fraunces',
                      color: UnfoColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${spaceLabel(node)} · ${formatPercent(node.size, folderSize)} of this folder$ofScan',
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: UnfoColors.ink,
                      fontSize: 13,
                    ),
                  ),
                  if (node.isDirectory)
                    Text(
                      '${formatCount(node.fileCount)} ${node.fileCount == 1 ? 'file' : 'files'}',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        color: UnfoColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    where,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: UnfoColors.faint,
                      fontSize: 11,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hint,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: UnfoColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.epoch,
    required this.paintMap,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final int epoch;
  final void Function(Canvas canvas, Size size) paintMap;

  @override
  void paint(Canvas canvas, Size size) => paintMap(canvas, size);

  @override
  bool shouldRepaint(covariant _MapPainter oldDelegate) {
    return oldDelegate.epoch != epoch;
  }
}

class _Tick extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _Labels {
  final Map<int, TextPainter> _cache = {};

  int get length => _cache.length;

  TextPainter line({
    required String text,
    required String family,
    required double size,
    required FontWeight weight,
    required Color color,
    required double maxWidth,
    required TextAlign align,
    double height = 1.05,
    double letterSpacing = 0,
  }) {
    final key = Object.hash(
      text,
      family,
      (size * 10).round(),
      weight.value,
      color.toARGB32(),
      (maxWidth * 10).round(),
      align.index,
      (height * 100).round(),
      (letterSpacing * 10).round(),
    );
    final cached = _cache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: family,
          color: color,
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: letterSpacing == 0 ? null : letterSpacing,
        ),
      ),
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    _cache[key] = painter;
    return painter;
  }

  void clear() {
    for (final painter in _cache.values) {
      painter.dispose();
    }
    _cache.clear();
  }
}

class _NRect {
  const _NRect(this.l, this.t, this.w, this.h);
  final double l;
  final double t;
  final double w;
  final double h;
}

class _Stamp {
  const _Stamp(this.rect, this.color);
  final _NRect rect;
  final Color color;
}

class _Placed {
  const _Placed({
    required this.node,
    required this.rect,
    required this.color,
    required this.opacity,
    required this.reservesHeader,
  });

  final FileNode node;
  final Rect rect;
  final Color color;
  final double opacity;
  final bool reservesHeader;
}

class _GhostSpec {
  const _GhostSpec(this.from, this.to, this.color);
  final _NRect from;
  final _NRect to;
  final Color color;
}

class _Ghost {
  const _Ghost(this.rect, this.color, this.opacity);
  final Rect rect;
  final Color color;
  final double opacity;
}

class _Zoom {
  const _Zoom(this.rect, this.color);
  final Rect rect;
  final Color color;
}

final _rootDrive = RegExp(r'^[A-Za-z]:\\?$');
final _bareDrive = RegExp(r'^[A-Za-z]:$');

String? _parent(String path) {
  if (path == '/' || _rootDrive.hasMatch(path)) return null;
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
  if (_bareDrive.hasMatch(parent)) return '$parent\\';
  return parent;
}

_NRect _norm(Rect rect, Size size) {
  if (size.width <= 0 || size.height <= 0) return const _NRect(0, 0, 0, 0);
  return _NRect(
    rect.left / size.width,
    rect.top / size.height,
    rect.width / size.width,
    rect.height / size.height,
  );
}

Rect _pixel(_NRect rect, Size size) {
  return Rect.fromLTWH(
    rect.l * size.width,
    rect.t * size.height,
    rect.w * size.width,
    rect.h * size.height,
  );
}

_NRect _lerp(_NRect a, _NRect b, double t) {
  return _NRect(
    a.l + (b.l - a.l) * t,
    a.t + (b.t - a.t) * t,
    a.w + (b.w - a.w) * t,
    a.h + (b.h - a.h) * t,
  );
}

Rect _gap(Rect rect) {
  if (rect.width < 8 || rect.height < 8) return rect;
  return rect.deflate(treemapGap);
}

double _snap(double value, double travel, double step) {
  if (travel >= 1 || step <= 0) return value;
  return (value / step).round() * step;
}

bool _sameMembers(Set<String> next, Set<String>? previous) {
  if (previous == null) return false;
  if (identical(next, previous) || next.length != previous.length) {
    return identical(next, previous);
  }
  for (final value in next) {
    if (!previous.contains(value)) return false;
  }
  return true;
}
