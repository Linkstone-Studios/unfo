import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _channel = MethodChannel('com.unfo/host');

/// Quiet paper above the first control, where the traffic lights sit.
///
/// The buttons occupy the top of the window. The logo and the rest of the
/// header start below this band, on the same left inset as the page, instead
/// of sliding sideways to clear the cluster.
const macTrafficLightBand = 36.0;

/// Height reserved for the traffic lights. Zero on Windows and Linux.
double windowTopBand() => Platform.isMacOS ? macTrafficLightBand : 0;

/// Asks AppKit to drag the window, or zoom it on a double-click.
void dragWindow() {
  _channel
      .invokeMethod<void>('dragWindow')
      .then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          if (error is MissingPluginException) return;
          Error.throwWithStackTrace(error, stack);
        },
      );
}

/// Empty chrome that moves the window. Widgets above this one keep their clicks.
class WindowDragRegion extends StatelessWidget {
  const WindowDragRegion({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final content = child ?? const SizedBox.expand();
    if (!Platform.isMacOS) return content;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (event.buttons != kPrimaryButton) return;
        dragWindow();
      },
      child: content,
    );
  }
}
