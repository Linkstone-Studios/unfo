import Cocoa
import FlutterMacOS
import Quartz

class MainFlutterWindow: NSWindow {
  private var hostChannel: FlutterMethodChannel?
  private let quickLook = QuickLookSource()

  override func awakeFromNib() {
    // The page is the title bar. Traffic lights stay, drawn on the Flutter view.
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    styleMask.insert(.fullSizeContentView)
    isMovableByWindowBackground = true

    let flutterViewController = FlutterViewController()
    let background = NSColor(srgbRed: 247.0 / 255.0, green: 241.0 / 255.0, blue: 228.0 / 255.0, alpha: 1)
    flutterViewController.backgroundColor = background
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
      if call.method == "dragWindow" {
        self.dragWindow()
        result(nil)
        return
      }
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
      case "preview":
        self.preview(path: path, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    hostChannel = channel

    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()
  }

  /// Moves the window from a Flutter drag region. A double-click zooms.
  ///
  /// The mouse event is captured now. `performDrag` runs on the next turn so
  /// it is not re-entrant inside Flutter's pointer dispatch.
  private func dragWindow() {
    guard let event = NSApp.currentEvent else { return }
    guard event.type == .leftMouseDown || event.type == .leftMouseDragged else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if event.clickCount >= 2 {
        self.performZoom(nil)
        return
      }
      self.performDrag(with: event)
    }
  }

  private func preview(path: String, result: @escaping FlutterResult) {
    guard FileManager.default.fileExists(atPath: path) else {
      result(FlutterError(code: "missing", message: "That item is no longer there.", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path)
    guard let panel = QLPreviewPanel.shared() else {
      result(FlutterError(code: "preview_failed", message: "Quick Look is not available.", details: nil))
      return
    }
    if panel.isVisible && quickLook.urls.first?.path == url.path {
      panel.orderOut(nil)
      result(nil)
      return
    }
    quickLook.urls = [url]
    panel.dataSource = quickLook
    panel.delegate = quickLook
    if panel.isVisible {
      panel.reloadData()
    } else {
      panel.makeKeyAndOrderFront(nil)
    }
    result(nil)
  }

  @objc override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
    return !quickLook.urls.isEmpty
  }

  @objc override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
    panel.dataSource = quickLook
    panel.delegate = quickLook
  }

  @objc override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
    panel.dataSource = nil
    panel.delegate = nil
  }
}

final class QuickLookSource: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
  var urls: [URL] = []

  func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
    return urls.count
  }

  func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
    return urls[index] as QLPreviewItem
  }
}
