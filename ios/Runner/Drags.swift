import Flutter
import UIKit
import UniformTypeIdentifiers

/// Dragging to other apps beside yfme, and from them. The contract is in `lib/system/drag_out.dart`. Only an iPad lifts things: an iPhone
/// has no room for two apps, and there holding a thing is yfme's own.
final class Drags: NSObject {
    static let shared = Drags()

    private var channel: FlutterMethodChannel?

    /// What lies under the finger. iPadOS asks for it the moment it lifts it, which is too soon to ask Dart.
    private struct Under {
        let items: [NSItemProvider]
        let title: String
        let at: CGRect
        let since = Date()
    }
    private var under: Under?
    private var lifted: CGRect = .zero

    /// It was lifted, and neither moved on nor let go yet.
    private var held = false

    func attach(_ messenger: FlutterBinaryMessenger) {
        let c = FlutterMethodChannel(name: "io.github.qap1.yfme/drag", binaryMessenger: messenger)
        c.setMethodCallHandler { [weak self] call, result in
            switch call.method {
            case "ready":
                self?.under = Self.read(call.arguments as? [String: Any] ?? [:])
                self?.listen()
                result(nil)
            case "none":
                self?.under = nil
                result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        }
        channel = c
        listen()
    }

    /// On the view that Flutter draws in, once it is there.
    func listen() {
        guard let view = Self.view,
              !view.interactions.contains(where: { ($0 as? UIDropInteraction)?.delegate === self })
        else { return }
        let drag = UIDragInteraction(delegate: self)
        // Whether it is on by itself depends on the device and on the version of iOS.
        drag.isEnabled = UIDevice.current.userInterfaceIdiom == .pad
        view.addInteraction(drag)
        view.addInteraction(UIDropInteraction(delegate: self))
    }

    private static var view: UIView? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows) {
            if let flutter = window.rootViewController as? FlutterViewController { return flutter.view }
        }
        return nil
    }

    private static func read(_ a: [String: Any]) -> Under? {
        func number(_ name: String) -> Double { (a[name] as? NSNumber)?.doubleValue ?? 0 }
        let files = (a["files"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
        var items = files.filter { FileManager.default.fileExists(atPath: $0.path) }.compactMap { NSItemProvider(contentsOf: $0) }
        if files.isEmpty, let text = a["text"] as? String, !text.isEmpty {
            items = [provider(text)]
        }
        guard !items.isEmpty else { return nil }
        let at = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
        return Under(items: items, title: a["title"] as? String ?? "", at: at)
    }

    /// A link opens where it is dropped, and is text everywhere else.
    private static func provider(_ text: String) -> NSItemProvider {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // From iOS 17 on `URL` takes whole sentences too, and fills them with percent signs.
        guard word.rangeOfCharacter(from: .whitespacesAndNewlines) == nil, let url = URL(string: word), let scheme = url.scheme,
              ["http", "https"].contains(scheme.lowercased())
        else { return NSItemProvider(object: text as NSString) }
        let link = NSItemProvider(object: url as NSURL)
        link.registerObject(word as NSString, visibility: .all)
        return link
    }

    private func tell(_ what: String) { channel?.invokeMethod(what, arguments: nil) }

    /// Back where it was: it was only held. Said once for each time it was lifted.
    private func letGo() {
        guard held else { return }
        held = false
        tell("let")
    }
}

extension Drags: UIDragInteractionDelegate {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let u = under, let view = interaction.view, u.at.contains(session.location(in: view)),
              // yfme's own long press may have opened a page over it meanwhile. Later than this it is another one.
              u.since.timeIntervalSinceNow > -2
        else { return [] }
        lifted = u.at
        held = true
        return u.items.map { provider in
            let item = UIDragItem(itemProvider: provider)
            item.localObject = u.title
            return item
        }
    }

    func dragInteraction(
        _ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession
    ) -> UITargetedDragPreview? {
        guard let view = interaction.view else { return nil }
        let at = lifted.intersection(view.bounds)
        guard !at.isEmpty, let picture = view.resizableSnapshotView(from: at, afterScreenUpdates: false, withCapInsets: .zero)
        else { return nil }
        let about = UIDragPreviewParameters()
        about.backgroundColor = .clear
        about.visiblePath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: 22)
        let target = UIDragPreviewTarget(container: view, center: CGPoint(x: at.midX, y: at.midY))
        return UITargetedDragPreview(view: picture, parameters: about, target: target)
    }

    func dragInteraction(
        _ interaction: UIDragInteraction, willAnimateLiftWith animator: UIDragAnimating, session: UIDragSession
    ) {
        animator.addCompletion { [weak self] position in
            if position == .start { self?.letGo() }
        }
    }

    /// Also when it was lifted all the way and let go without a move. After a move `held` is off, and nothing is said.
    func dragInteraction(
        _ interaction: UIDragInteraction, item: UIDragItem, willAnimateCancelWith animator: UIDragAnimating
    ) {
        animator.addCompletion { [weak self] _ in self?.letGo() }
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) {
        held = false
        tell("begun")
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) {
        under = nil
        tell("over")
    }

    /// What is in yfme stays there.
    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: UIDragSession) -> Bool { false }
}

extension Drags: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        // yfme does not take in what is its own.
        session.localDragSession == nil && Group.inbox != nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: session.localDragSession == nil ? .copy : .cancel)
    }

    /// Everything goes through the Inbox, as from the share sheet, and yfme then asks where it should go.
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let parcel = Parcel() else { return }
        let all = session.items.map(\.itemProvider)
        let got = Got(all.count)
        let group = DispatchGroup()
        for (i, p) in all.enumerated() {
            group.enter()
            Self.take(p, into: parcel.folder, number: i) { one in
                DispatchQueue.main.async {
                    got.each[i] = one
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            let items = got.each.compactMap { $0 }
            guard !items.isEmpty else { return parcel.throwAway() }
            do {
                try parcel.close(["items": items])
                Phone.shared.look()
            } catch {
                parcel.throwAway()
            }
        }
    }

    /// In the order they lay in, whichever comes first. Only the main thread touches it.
    private final class Got {
        var each: [[String: Any]?]
        init(_ count: Int) { each = Array(repeating: nil, count: count) }
    }

    /// A file as a file, a web address or words as text. A dragged file has an address of its own, which nobody else could open. A picture
    /// from a web page brings its address along, behind the picture itself.
    private static func take(
        _ p: NSItemProvider, into folder: URL, number: Int, done: @escaping ([String: Any]?) -> Void
    ) {
        let kinds = p.registeredTypeIdentifiers.compactMap { UTType($0) }
        func shown(_ t: UTType) -> Bool { t.conforms(to: .image) || t.conforms(to: .audiovisualContent) || t.conforms(to: .pdf) }
        let isFile = p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        let leads = kinds.first { shown($0) || $0.conforms(to: .url) }
        if !isFile, let leads, !shown(leads) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in done(url.map { ["text": $0.absoluteString] }) }
            return
        }
        // Marked words come in many forms, often a page of the web first. A card of a person is words only by its kind.
        let words = leads == nil && !kinds.contains { $0.conforms(to: .vCard) || $0.conforms(to: .calendarEvent) }
        if !isFile, words, p.suggestedName == nil, p.canLoadObject(ofClass: String.self) {
            _ = p.loadObject(ofClass: String.self) { text, _ in done(text.map { ["text": $0] }) }
            return
        }
        let kind = kinds.first { $0.conforms(to: .data) && !$0.conforms(to: .url) }
        guard let type = kind?.identifier ?? p.registeredTypeIdentifiers.first else { return done(nil) }
        p.loadFileRepresentation(forTypeIdentifier: type) { from, _ in
            // The file is gone as soon as this returns.
            guard let from else { return done(nil) }
            var name = p.suggestedName ?? from.deletingPathExtension().lastPathComponent
            let ending = from.pathExtension
            if !ending.isEmpty, !name.lowercased().hasSuffix("." + ending.lowercased()) { name += "." + ending }
            name = name.replacingOccurrences(of: "/", with: "_")
            // yfme reads only what lies in this very folder, where two may have one name. Its own name goes into the list.
            let to = folder.appendingPathComponent(ending.isEmpty ? "\(number)" : "\(number).\(ending)")
            do {
                do {
                    try FileManager.default.moveItem(at: from, to: to)
                } catch {
                    // Not everything may be moved. A copy on the same disk takes no space either.
                    try FileManager.default.copyItem(at: from, to: to)
                }
                done([
                    "path": to.lastPathComponent, "name": name, "take": true,
                    "mime": UTType(type)?.preferredMIMEType ?? "",
                ])
            } catch {
                done(nil)
            }
        }
    }
}
