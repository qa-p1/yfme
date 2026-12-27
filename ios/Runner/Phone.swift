import Flutter
import AVFoundation
import Security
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
            case "pick": Outside.shared.pick(copy: true, result)
            case "folder": Outside.shared.pick(copy: false, result)
            case "adopt": Outside.shared.adopt(a["folder"] as? String ?? "", result)
            case "enter": Outside.shared.enterAll { result($0) }
            case "forget":
                Outside.shared.forget()
                result(nil)
            default: result(Outside.shared.at())
            }
        case "recorded":
            let sound = AVAudioSession.sharedInstance()
            try? sound.setPreferredSampleRate(48000)
            try? sound.setCategory(.playback, mode: .default)
            try? sound.setActive(false, options: .notifyOthersOnDeactivation)
            result(nil)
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
        Outside.shared.enterAll { _ in }
    }
}

/// Folders outside of yfme that the person picked: the one for the copy that stays when yfme is deleted, and those for a backup,
/// for bringing in, for taking out and for folders that are watched. An iPhone lets yfme into them again after a start only with
/// a bookmark, and only once yfme has asked to be let in.
final class Outside: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = Outside()
    private static let key = "outside.bookmark"
    private static let others = "folders.bookmarks"
    private var open: URL?
    /// Those that yfme is in now, by the path the core knows. Used on `line` alone.
    private var inside: [String: URL] = [:]
    private var moved: [String: String] = [:]
    private let line = DispatchQueue(label: "folders")

    private var waits: FlutterResult?
    private var forCopy = false
    private weak var picker: UIDocumentPickerViewController?

    /// Its path, once the iPhone let yfme in again. Nil when none was picked, or when it is gone.
    func at() -> [String: Any]? {
        if let open { return ["folder": open.path] }
        // yfme was deleted and installed again: what it kept inside is gone, and what lies in the iPhone's safe is not.
        let safe = Safe.read()
        guard let kept = UserDefaults.standard.data(forKey: Self.key) ?? safe?.bookmark else { return nil }
        guard let (url, old) = Self.enter(kept) else { return ["gone": true, "name": safe?.name ?? ""] }
        open = url
        if old || UserDefaults.standard.data(forKey: Self.key) == nil { keep(url) }
        return ["folder": url.path]
    }

    /// Lets yfme into all the other folders again, also into one on a disk that was plugged in just now. Those that have another
    /// path than before come back as `[before: now]`.
    func enterAll(_ then: @escaping ([String: String]) -> Void) {
        line.async {
            var kept = Self.bookmarks
            for (path, b) in kept where self.inside[path] == nil {
                guard let (url, old) = Self.enter(b) else { continue }
                self.inside[url.path] = url
                if url.path != path {
                    self.moved[path] = url.path
                    kept[path] = nil
                }
                if old || url.path != path { kept[url.path] = (try? url.bookmarkData()) ?? b }
            }
            Self.bookmarks = kept
            let moved = self.moved
            DispatchQueue.main.async { then(moved) }
        }
    }

    /// Answers with `folder`, with nil when nothing was picked, with `held` when nothing was picked inside LiveContainer, where
    /// "Open" may do nothing, and with `failed` when yfme was not let in.
    func pick(copy: Bool, _ result: @escaping FlutterResult) {
        if waits != nil {
            // One is on the screen. One that went without a word must not hold up the next.
            if picker?.viewIfLoaded?.window != nil { return result(nil) }
            done(nil)
        }
        guard let top = Self.top() else { return result(["failed": true]) }
        RealName.use()
        waits = result
        forCopy = copy
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.delegate = self
        // Right where it was, so that "Open" is all there is to tap.
        if let kept = UserDefaults.standard.data(forKey: Self.key) ?? Safe.read()?.bookmark { p.directoryURL = Self.place(kept) }
        picker = p
        top.present(p, animated: true)
        p.presentationController?.delegate = self
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.key)
        Safe.forget()
        open?.stopAccessingSecurityScopedResource()
        open = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, Self.enter(url) else { return done(["failed": true]) }
        if forCopy {
            // The one before stays open: the core may still write into it, and lets go of it by itself.
            open = url
            keep(url)
        } else {
            line.async {
                self.inside[url.path] = url
                if let b = try? url.bookmarkData() { Self.bookmarks[url.path] = b }
            }
        }
        done(["folder": url.path])
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { away() }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { away() }

    private func away() { done(RealName.isGuest ? ["held": true] : nil) }

    private func done(_ what: [String: Any]?) {
        let to = waits
        waits = nil
        to?(what)
    }

    private func keep(_ url: URL) {
        guard let b = try? url.bookmarkData() else { return }
        UserDefaults.standard.set(b, forKey: Self.key)
        Safe.keep(Safe.Folder(bookmark: b, name: url.lastPathComponent))
    }

    /// The folder that a chat was brought back from is where it is saved from now on. Not one on a disk that is unplugged later.
    func adopt(_ path: String, _ result: @escaping FlutterResult) {
        if open?.path == path { return result(true) }
        line.async {
            let url = self.inside[path]
            DispatchQueue.main.async {
                guard let url, !path.contains("/LiveFiles/") else { return result(false) }
                self.open = url
                self.keep(url)
                result(true)
            }
        }
    }

    private static func place(_ kept: Data) -> URL? {
        var old = false
        return try? URL(resolvingBookmarkData: kept, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &old)
    }

    private static var bookmarks: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: others) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: others) }
    }

    /// Some folders need no asking, and then the iPhone says no to it. What counts is whether yfme can look inside.
    private static func enter(_ url: URL) -> Bool {
        url.startAccessingSecurityScopedResource() || FileManager.default.isReadableFile(atPath: url.path)
    }

    private static func enter(_ kept: Data) -> (URL, Bool)? {
        var old = false
        guard let url = try? URL(resolvingBookmarkData: kept, bookmarkDataIsStale: &old), enter(url) else { return nil }
        return (url, old)
    }

    private static func top() -> UIViewController? {
        let all = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = all.first { $0.activationState == .foregroundActive } ?? all.first { $0.activationState == .foregroundInactive }
        var at = (scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first)?.rootViewController
        while let next = at?.presentedViewController, !next.isBeingDismissed { at = next }
        return at
    }
}

/// The iPhone's safe keeps what an app put in it when the app is deleted. In it lies which folder the chat is saved in, and nothing
/// of the chat.
enum Safe {
    struct Folder: Codable {
        let bookmark: Data
        let name: String
    }

    private static let place: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "yfme folder",
        kSecAttrAccount: "copy",
    ]

    static func read() -> Folder? {
        var q = place
        q[kSecReturnData] = true
        var got: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &got) == errSecSuccess, let d = got as? Data else { return nil }
        return try? PropertyListDecoder().decode(Folder.self, from: d)
    }

    static func keep(_ f: Folder) {
        guard let d = try? PropertyListEncoder().encode(f) else { return }
        SecItemDelete(place as CFDictionary)
        var q = place
        q[kSecValueData] = d
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func forget() { SecItemDelete(place as CFDictionary) }
}

/// The page that picks files works for the app whose name it is told, and that name must be the one yfme was signed with. When
/// somebody signs yfme anew under another name, or runs it inside LiveContainer, the name in its own papers is a different one,
/// and "Open" does nothing at all. Then the page is told the signed name. Everywhere else nothing is touched.
enum RealName {
    /// Inside LiveContainer, which runs apps without installing them.
    static let isGuest = getenv("LC_HOME_PATH") != nil
        || UserDefaults.standard.responds(to: NSSelectorFromString("lcGuestAppId"))

    private static var used = false

    static func use() {
        guard !used else { return }
        used = true
        guard let real = signed, real != Bundle.main.bundleIdentifier else { return }
        let name = "DOCConfiguration"
        if NSClassFromString(name) == nil {
            _ = dlopen("/System/Library/PrivateFrameworks/DocumentManager.framework/DocumentManager", RTLD_LAZY)
        }
        let set = NSSelectorFromString("setHostIdentifier:")
        guard let page = NSClassFromString(name), let m = class_getInstanceMethod(page, set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, NSString?) -> Void
        let before = unsafeBitCast(method_getImplementation(m), to: Setter.self)
        let instead: @convention(block) (AnyObject, NSString?) -> Void = { me, told in
            before(me, set, told == nil ? nil : real as NSString)
        }
        method_setImplementation(m, imp_implementationWithBlock(instead))
    }

    /// The name in the signature, without the ten letters of the team before it.
    private static let signed: String? = {
        typealias Make = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias Read = @convention(c) (CFTypeRef, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFTypeRef>?
        let all = UnsafeMutableRawPointer(bitPattern: -2)
        guard let make = dlsym(all, "SecTaskCreateFromSelf"), let read = dlsym(all, "SecTaskCopyValueForEntitlement"),
              let me = unsafeBitCast(make, to: Make.self)(nil)?.takeRetainedValue(),
              let full = unsafeBitCast(read, to: Read.self)(me, "application-identifier" as CFString, nil)?
              .takeRetainedValue() as? String,
              let dot = full.firstIndex(of: ".")
        else { return nil }
        let name = String(full[full.index(after: dot)...])
        return name.isEmpty || name.contains("*") ? nil : name
    }()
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
