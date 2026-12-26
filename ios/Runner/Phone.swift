import Flutter
import UIKit
import UniformTypeIdentifiers

/// What Dart asks of an iPhone, and what the iPhone tells. The contracts are in `lib/system/phone_extras.dart` and
/// `lib/system/share_in.dart`.
final class Phone: NSObject {
    static let shared = Phone()

    private var channel: FlutterMethodChannel?
    private var share: FlutterMethodChannel?
    private var listening = false
    private var waiting: [(String, [String: Any])] = []
    private var shield: [UIView] = []
    private var secure = false

    /// Whether copies made here go into the chat at all.
    private(set) var watches = false

    func attach(_ messenger: FlutterBinaryMessenger) {
        listening = false
        let c = FlutterMethodChannel(name: "yfme/phone", binaryMessenger: messenger)
        c.setMethodCallHandler { [weak self] call, result in self?.asked(call, result) }
        channel = c
        let s = FlutterMethodChannel(name: "io.github.qap1.yfme/share", binaryMessenger: messenger)
        s.setMethodCallHandler { call, result in
            switch call.method {
            // Everything comes through the Inbox, or as a link.
            case "first", "close", "shown": result(nil)
            case "inbox":
                Parcel.tidy()
                result(Group.inbox?.path)
            // yfme itself is open: the page goes, and no window.
            case "done": result(false)
            default: result(FlutterMethodNotImplemented)
            }
        }
        share = s
        Words.attach(messenger)
        Drags.shared.attach(messenger)
    }

    func start() {
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(away), name: UIScene.willDeactivateNotification, object: nil)
        c.addObserver(self, selector: #selector(back), name: UIScene.didActivateNotification, object: nil)
    }

    /// Tells Dart something, or keeps it until Dart listens.
    func tell(_ what: String, _ about: [String: Any]) {
        guard listening, let channel else {
            if waiting.count < 50 { waiting.append((what, about)) }
            return
        }
        channel.invokeMethod(what, arguments: about)
    }

    /// Something lies in the Inbox while yfme is open.
    func look() { share?.invokeMethod("look", arguments: nil) }

    private func asked(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let a = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "state":
            result(["keyboard": keyboard()])
            listening = true
            let all = waiting
            waiting = []
            for (what, about) in all { tell(what, about) }
        // Everything an iPhone has is turned on in its settings.
        case "turn": result(keyboard())
        case "settings":
            if let page = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(page) }
            result(nil)
        case "put": result(Clip.put(a))
        case "read": result(Clip.read())
        case "watch":
            watches = a["on"] as? Bool ?? false
            result(nil)
            PasteOffer.shared.look()
        case "writing":
            PasteOffer.shared.hide()
            result(nil)
        case "secure":
            secure = a["on"] as? Bool ?? false
            result(nil)
        case "group": result(Group.id)
        case "lists":
            DispatchQueue.global(qos: .utility).async {
                Self.bring()
                DispatchQueue.main.async { result(nil) }
            }
        case "outside":
            switch a["what"] as? String {
            case "pick": Outside.shared.pick(result)
            case "forget":
                Outside.shared.forget()
                result(nil)
            default: result(Outside.shared.at())
            }
        case "places": result(Places.shared.watch(a["places"] as? [[String: Any]] ?? []))
        default: result(FlutterMethodNotImplemented)
        }
    }

    /// iOS keeps the names of the keyboards that are on where every app can see them.
    private func keyboard() -> [String: Any?] {
        let all = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? []
        let own = (Bundle.main.bundleIdentifier ?? "") + ".keyboard"
        let on = all.contains { $0.hasPrefix(own) }
        // The keyboard writes this down when it may reach the group, which is all that "Full Access" is needed for.
        let full = Group.lists.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("full").path) } ?? false
        return ["on": on, "missing": on && !full ? "full_access" : nil]
    }

    /// The files of the keyboard, from yfme's own folder into the group.
    private static func bring() {
        guard let to = Group.lists,
              let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return }
        for name in ["copies.json", "reels.json", "into.json"] {
            let from = home.appendingPathComponent("keyboard/\(name)")
            let at = to.appendingPathComponent(name)
            if let data = try? Data(contentsOf: from) {
                try? data.write(to: at, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } else {
                // The chat was removed from this device.
                try? FileManager.default.removeItem(at: at)
            }
        }
    }

    // MARK: Nothing in the app switcher

    @objc private func away(_ n: Notification) {
        PasteOffer.shared.hide()
        guard secure, let scene = n.object as? UIWindowScene else { return }
        for w in scene.windows {
            let v = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            v.frame = w.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            w.addSubview(v)
            shield.append(v)
        }
    }

    @objc private func back(_ n: Notification) {
        shield.forEach { $0.removeFromSuperview() }
        shield = []
        PasteOffer.shared.look()
        Drags.shared.listen()
    }
}

/// The folder outside of yfme that the person picked for the copy of the chat. Everything inside an app goes when it is deleted, and
/// an app may write into another place only where a person let it. The iPhone gives a bookmark for that, which is kept.
final class Outside: NSObject, UIDocumentPickerDelegate {
    static let shared = Outside()
    private static let key = "outside.bookmark"
    private var open: URL?
    private var waits: FlutterResult?

    /// Its path, once the iPhone let yfme in again. Nil when none was picked, or when it is gone.
    func at() -> [String: Any]? {
        if let open { return ["folder": open.path] }
        guard let kept = UserDefaults.standard.data(forKey: Self.key) else { return nil }
        var old = false
        guard let url = try? URL(resolvingBookmarkData: kept, bookmarkDataIsStale: &old),
              url.startAccessingSecurityScopedResource()
        else { return ["gone": true] }
        open = url
        if old { keep(url) }
        return ["folder": url.path]
    }

    func pick(_ result: @escaping FlutterResult) {
        guard waits == nil, let top = Self.top() else { return result(nil) }
        waits = result
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.delegate = self
        top.present(p, animated: true)
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.key)
        open?.stopAccessingSecurityScopedResource()
        open = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, url.startAccessingSecurityScopedResource() else { return done(nil) }
        // The one before stays open: the core may still write into it, and lets go of it by itself.
        open = url
        keep(url)
        done(["folder": url.path])
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(nil) }

    private func done(_ what: [String: Any]?) {
        waits?(what)
        waits = nil
    }

    private func keep(_ url: URL) {
        guard let b = try? url.bookmarkData() else { return }
        UserDefaults.standard.set(b, forKey: Self.key)
    }

    private static func top() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var at = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = at?.presentedViewController { at = next }
        return at
    }
}

/// The iPhone's clipboard.
enum Clip {
    /// What the clipboard counted when yfme last put something there or looked. Another number: somebody copied something since.
    private static let key = "clip.seen"
    private static var seen: Int? {
        get { UserDefaults.standard.object(forKey: key) as? Int }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Something was copied on this iPhone that yfme has not seen. Asking this shows no question to anybody.
    static var isNew: Bool {
        let b = UIPasteboard.general
        return b.changeCount != seen && (b.hasStrings || b.hasURLs || b.hasImages)
    }

    static func markSeen() { seen = UIPasteboard.general.changeCount }

    static func put(_ a: [String: Any]) -> Bool {
        let board = UIPasteboard.general
        // A copy that came by itself never takes the place of one the person made here.
        if a["follow"] as? Bool == true, let seen, seen != board.changeCount { return false }
        let paths = (a["picture"] as? String).map { [$0] } ?? a["files"] as? [String] ?? []
        if !paths.isEmpty {
            let all = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !all.isEmpty else { return false }
            board.itemProviders = all.compactMap { NSItemProvider(contentsOf: $0) }
        } else if let text = a["text"] as? String, !text.isEmpty {
            board.string = text
        } else {
            return false
        }
        markSeen()
        return true
    }

    /// For "Paste" in yfme. iOS may ask the person first.
    static func read() -> [String: Any]? {
        let board = UIPasteboard.general
        defer { markSeen() }
        if board.hasImages, let png = board.data(forPasteboardType: UTType.png.identifier) ?? board.image?.pngData(),
           let at = keep(png) {
            return ["picture": at]
        }
        if let text = board.string ?? board.url?.absoluteString, !text.isEmpty { return ["text": text] }
        return nil
    }

    static func keep(_ png: Data) -> String? {
        let at = FileManager.default.temporaryDirectory.appendingPathComponent("copied-\(UUID().uuidString).png")
        do {
            try png.write(to: at)
            return at.path
        } catch {
            return nil
        }
    }
}
