import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

const stampRedAsset = 'assets/brand/stamp_red.png';
const stampSageAsset = 'assets/brand/stamp_sage.png';
const stampBlueAsset = 'assets/brand/stamp_blue.png';

const kStampSheet = [stampSageAsset, stampRedAsset, stampBlueAsset];

/// Width of the perforated margin on a treemap block.
const stampMargin = 12.0;

/// Cream name band inside a nested folder's header.
const stampHeaderBand = 18.0;

const _sheetPattern = [
  [0, 1, 2, 1, 0, 2, 0, 1],
  [2, 0, 1, 2, 1, 0, 2, 0],
  [1, 2, 0, 1, 2, 1, 0, 2],
];

class UnfoMark extends StatelessWidget {
  const UnfoMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      stampRedAsset,
      width: size,
      height: size,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      gaplessPlayback: true,
    );
  }
}

/// Cropped sheet of the logo stamps, fading into the page. This is the splash.
class StampSheet extends StatelessWidget {
  const StampSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const tile = 124.0;
        final cols = math.max(1, (constraints.maxWidth / tile).ceil());
        final rows = math.max(1, (constraints.maxHeight / tile).ceil());
        final paper = UnfoColors.paper;
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (var r = 0; r < rows; r++)
                for (var c = 0; c < cols; c++)
                  Positioned(
                    left: c * tile,
                    top: r * tile,
                    width: tile,
                    height: tile,
                    child: Image.asset(
                      kStampSheet[_sheetPattern[r % 3][c % 8]],
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      paper.withValues(alpha: 0),
                      paper.withValues(alpha: 0.2),
                      paper,
                    ],
                    stops: const [0.42, 0.72, 1],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class MiniStamp extends StatelessWidget {
  const MiniStamp({super.key, required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _MiniStampPainter(color),
    );
  }
}

class _MiniStampPainter extends CustomPainter {
  const _MiniStampPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = color);
    canvas.drawRect(
      rect.deflate(size.shortestSide * 0.26),
      Paint()..color = UnfoColors.ivory,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniStampPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class StampShell extends StatelessWidget {
  const StampShell({
    super.key,
    required this.color,
    required this.child,
    this.onTap,
    this.emphasized = false,
  });

  final Color color;
  final Widget child;
  final VoidCallback? onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _StampShellPainter(color: color, emphasized: emphasized),
      child: Padding(
        padding: const EdgeInsets.all(stampMargin),
        child: Material(
          color: UnfoColors.ivory,
          child: InkWell(
            onTap: onTap,
            hoverColor: color.withValues(alpha: 0.07),
            splashColor: color.withValues(alpha: 0.14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _StampShellPainter extends CustomPainter {
  const _StampShellPainter({required this.color, required this.emphasized});

  final Color color;
  final bool emphasized;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = color);
    canvas.drawRect(
      rect.deflate(stampMargin),
      Paint()..color = UnfoColors.ivory,
    );
    paintPerforations(canvas, rect);
    if (!emphasized) return;
    canvas.drawRect(
      rect.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = UnfoColors.ink,
    );
  }

  @override
  bool shouldRepaint(covariant _StampShellPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.emphasized != emphasized;
  }
}

/// Ivory face inside [rect], or null when the block is too small to be a stamp.
///
/// A header face is only the name band, so nested children keep the field color.
Rect? creamFace(Rect rect, {bool header = false}) {
  if (rect.width < stampMargin * 2 + 24 || rect.height < stampMargin * 2 + 14) {
    return null;
  }
  if (header) {
    if (rect.height < stampMargin + stampHeaderBand) return null;
    final face = Rect.fromLTWH(
      rect.left + stampMargin,
      rect.top + stampMargin,
      rect.width - stampMargin * 2,
      stampHeaderBand,
    );
    if (face.width < 24) return null;
    return face;
  }
  final face = rect.deflate(stampMargin);
  if (face.width < 28 || face.height < 16) return null;
  return face;
}

void paintPerforations(Canvas canvas, Rect rect, {double alpha = 1}) {
  if (alpha < 0.05 || rect.width < 40 || rect.height < 40) return;
  final paint = Paint()
    ..color = const Color(0xFF000000).withValues(alpha: 0.92 * alpha);
  const radius = 2.25;
  const pitch = 8.0;
  const centerInset = 6.1;
  final box = rect.deflate(centerInset);
  if (box.width < pitch || box.height < pitch) return;

  void edge(Offset start, Offset end) {
    final delta = end - start;
    final length = delta.distance;
    if (length < 1) return;
    final count = math.max(1, (length / pitch).round());
    for (var i = 0; i <= count; i++) {
      canvas.drawCircle(start + delta * (i / count), radius, paint);
    }
  }

  edge(box.topLeft, box.topRight);
  edge(box.topRight, box.bottomRight);
  edge(box.bottomRight, box.bottomLeft);
  edge(box.bottomLeft, box.topLeft);
}
