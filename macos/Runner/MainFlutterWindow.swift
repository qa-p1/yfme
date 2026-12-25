import Cocoa
import desktop_multi_window
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    Words.attach(flutterViewController.engine.binaryMessenger)
    Frames.attach(flutterViewController.engine.binaryMessenger)
    // The picker and the popup have engines of their own.
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
    }

    super.awakeFromNib()
  }
}

/// Changes the size of a window from outside of Dart. While a window changes its size, Flutter waits for the new picture and does the
/// work of all engines meanwhile. Within a call from Dart the work of a second engine takes the thread away from the first one, and that
/// ends the program.
enum Frames {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "yfme/frames", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "set", let a = call.arguments as? [String: Any], let address = a["window"] as? Int,
        let width = a["width"] as? Double, let height = a["height"] as? Double
      else { return result(FlutterMethodNotImplemented) }
      // Flutter's own waiting never does what stands in this queue, so it cannot end up within another change.
      DispatchQueue.main.async {
        guard
          let window = NSApp.windows.first(where: {
            Int(bitPattern: Unmanaged.passUnretained($0).toOpaque()) == address
          })
        else { return result(FlutterError(code: "gone", message: "The window is not there.", details: nil)) }
        // The page takes the place of the title too. Later calls find it done and change no size.
        if a["bare"] as? Bool == true { window.styleMask.insert(.fullSizeContentView) }
        var frame = window.frame
        let top = frame.maxY
        frame.size = NSSize(width: width, height: height)
        frame.origin.y = top - height
        // From Dart the distance to the top of the first screen comes in, on a Mac it counts from below.
        if let x = a["x"] as? Double, let y = a["y"] as? Double, let screen = NSScreen.screens.first {
          frame.origin = NSPoint(x: x, y: screen.frame.height - y - height)
        }
        window.setFrame(frame, display: true)
        result(nil)
      }
    }
  }
}
