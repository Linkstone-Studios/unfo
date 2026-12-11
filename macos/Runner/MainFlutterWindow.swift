import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var hostChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let background = NSColor(srgbRed: 247.0 / 255.0, green: 241.0 / 255.0, blue: 228.0 / 255.0, alpha: 1)
    self.contentViewController = flutterViewController
    self.title = "Unfo"
    self.appearance = NSAppearance(named: .aqua)
    self.backgroundColor = background
    self.minSize = NSSize(width: 980, height: 640)
    if let screen = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
      let width = min(CGFloat(1280), screen.width * 0.88)
      let height = min(CGFloat(840), screen.height * 0.88)
      let frame = NSRect(
        x: screen.midX - width / 2,
        y: screen.midY - height / 2,
        width: width,
        height: height
      )
      self.setFrame(frame, display: true)
    }

    let channel = FlutterMethodChannel(
      name: "com.unfo/host",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard let path = call.arguments as? String, !path.isEmpty else {
        result(FlutterError(code: "bad_args", message: "Expected a file path.", details: nil))
        return
      }
      switch call.method {
      case "reveal":
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
          result(FlutterError(code: "missing", message: "That item is no longer there.", details: nil))
          return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        result(nil)
      case "moveToTrash":
        var trashed: NSURL?
        do {
          try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &trashed)
          result(trashed?.path ?? path)
        } catch {
          result(FlutterError(code: "trash_failed", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    hostChannel = channel

    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()
  }
}
