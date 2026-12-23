import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Flutter's own class has nothing of this name to call.
    NSApp.servicesProvider = self
  }

  /// "Send to yfme" in the Services menu of any app, for the text or the link that is marked there. Files have an entry of their own,
  /// which is switched on in Settings. The program beside the app hands it to the yfme that runs, which is this one.
  @objc func sendToYfme(
    _ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>
  ) {
    guard let text = board.string(forType: .string) ?? board.string(forType: .URL), !text.isEmpty else {
      error.pointee = "There is no text to send."
      return
    }
    let send = Process()
    send.executableURL = Bundle.main.resourceURL?.appendingPathComponent("bin/yfme")
    // Through a pipe: a text may be long, or begin like an option.
    send.arguments = ["send", "-"]
    let pipe = Pipe()
    send.standardInput = pipe
    do {
      try send.run()
    } catch let e {
      error.pointee = e.localizedDescription as NSString
      return
    }
    // A program that ended before it read all of it must not end yfme too.
    _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    DispatchQueue.global(qos: .userInitiated).async {
      try? pipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
      try? pipe.fileHandleForWriting.close()
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // yfme goes on in the menu bar.
    return false
  }

  // A click on the Dock brings the window back.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { mainFlutterWindow?.makeKeyAndOrderFront(nil) }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
