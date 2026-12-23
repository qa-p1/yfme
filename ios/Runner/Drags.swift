import Flutter
import UIKit
import UniformTypeIdentifiers

/// Dragging to other apps beside yfme, and from them. The contract is in `lib/system/drag_out.dart`. On iPhones iOS leaves the lifting off.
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
        guard let view = Self.view, !view.interactions.contains(where: { $0 is UIDropInteraction }) else { return }
        view.addInteraction(UIDragInteraction(delegate: self))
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
            // A link opens where it is dropped, and is text everywhere else.
            if let url = URL(string: text), let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) {
                items = [NSItemProvider(object: url as NSURL)]
            } else {
                items = [NSItemProvider(object: text as NSString)]
            }
        }
        guard !items.isEmpty else { return nil }
        let at = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
        return Under(items: items, title: a["title"] as? String ?? "", at: at)
    }

    private func tell(_ what: String) { channel?.invokeMethod(what, arguments: nil) }
}

extension Drags: UIDragInteractionDelegate {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let u = under, let view = interaction.view, u.at.contains(session.location(in: view)),
              // yfme's own long press may have opened a page over it meanwhile. Later than this it is another one.
              u.since.timeIntervalSinceNow > -2
        else { return [] }
        lifted = u.at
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
            // Back where it was: it was only held.
            if position == .start { self?.tell("let") }
        }
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) { tell("begun") }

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
        // In the order they lay in, whichever comes first.
        var got = [[String: Any]?](repeating: nil, count: all.count)
        let group = DispatchGroup()
        for (i, p) in all.enumerated() {
            group.enter()
            Self.take(p, into: parcel.folder, number: i) { one in
                DispatchQueue.main.async {
                    got[i] = one
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            let items = got.compactMap { $0 }
            guard !items.isEmpty else { return parcel.throwAway() }
            do {
                try parcel.close(["items": items])
                Phone.shared.look()
            } catch {
                parcel.throwAway()
            }
        }
    }

    /// A file as a file, a web address or words as text. A dragged file has an address of its own, which nobody else could open.
    private static func take(
        _ p: NSItemProvider, into folder: URL, number: Int, done: @escaping ([String: Any]?) -> Void
    ) {
        if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in done(url.map { ["text": $0.absoluteString] }) }
            return
        }
        let words = p.registeredTypeIdentifiers.first.flatMap { UTType($0) }?.conforms(to: .text) ?? false
        if words, p.suggestedName == nil, p.canLoadObject(ofClass: String.self) {
            _ = p.loadObject(ofClass: String.self) { text, _ in done(text.map { ["text": $0] }) }
            return
        }
        guard let type = p.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .data) ?? false })
            ?? p.registeredTypeIdentifiers.first
        else { return done(nil) }
        p.loadFileRepresentation(forTypeIdentifier: type) { from, _ in
            // The file is gone as soon as this returns.
            guard let from else { return done(nil) }
            var name = p.suggestedName ?? from.deletingPathExtension().lastPathComponent
            let ending = from.pathExtension
            if !ending.isEmpty, !name.lowercased().hasSuffix("." + ending.lowercased()) { name += "." + ending }
            name = name.replacingOccurrences(of: "/", with: "_")
            // yfme reads only what lies in this very folder, where two may have one name.
            let to = folder.appendingPathComponent("\(number) \(name)")
            do {
                try FileManager.default.moveItem(at: from, to: to)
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
