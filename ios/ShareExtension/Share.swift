import ImageIO
import UIKit
import UniformTypeIdentifiers

/// What another app shares, on its way into the Inbox. Files are moved there by iOS itself and never read into memory, so a film of many
/// gigabytes is as good as a photo.
final class Share: ObservableObject {
    struct Item {
        var text: String?
        var file: String?
        var name = ""
        var mime = ""
        var size: Int64 = 0
    }

    struct Choice: Identifiable, Hashable {
        let id: String
        let name: String
    }

    @Published var items: [Item] = []
    @Published var picture: UIImage?
    /// How many are still on their way.
    @Published var coming = 0
    @Published var problem: String?
    @Published var keeping = false
    @Published var note = ""
    @Published var chosen: Set<String> = []
    @Published var remind = false
    @Published var when = Share.nextMorning()
    /// Empty is all devices.
    @Published var to = ""

    private(set) var subject = ""
    let collections: [Choice]
    let devices: [Choice]
    private let parcel = Parcel()

    /// Without a shared folder only words can go to yfme, inside a link.
    var alone: Bool { parcel == nil }

    init() {
        let into = Group.list("into.json") as? [String: Any]
        func read(_ name: String) -> [Choice] {
            (into?[name] as? [[String: Any]] ?? []).compactMap { j in
                guard let id = j["id"] as? String, let name = j["name"] as? String else { return nil }
                return Choice(id: id, name: name)
            }
        }
        collections = read("collections")
        devices = read("devices")
    }

    private static func nextMorning() -> Date {
        let c = Calendar.current
        let tomorrow = c.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return c.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    var files: [Item] { items.filter { $0.file != nil } }
    var words: String { items.compactMap(\.text).joined(separator: "\n") }
    var link: URL? {
        guard files.isEmpty, let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let all = words
        let found = finder.matches(in: all, range: NSRange(all.startIndex..., in: all)).compactMap(\.url)
        return found.first { $0.scheme == "https" || $0.scheme == "http" }
    }

    // MARK: Taking it in

    func take(_ all: [NSExtensionItem]) {
        for item in all {
            subject = subject.isEmpty ? item.attributedTitle?.string ?? "" : subject
            for p in item.attachments ?? [] { take(p) }
            // Some apps put the words only here, beside a picture or a link.
            if let s = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                add(text: s)
            }
        }
        if coming == 0, items.isEmpty { problem = "The other app gave yfme nothing." }
    }

    private func take(_ p: NSItemProvider) {
        let isFile = p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        if !isFile, p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            coming += 1
            _ = p.loadObject(ofClass: URL.self) { [weak self] url, _ in
                self?.came { $0.add(text: url?.absoluteString ?? "") }
            }
            return
        }
        let kinds = p.registeredTypeIdentifiers.compactMap { UTType($0) }
        if !isFile, let first = kinds.first, first.conforms(to: .text), !first.conforms(to: .vCard) {
            coming += 1
            _ = p.loadObject(ofClass: String.self) { [weak self] text, _ in
                self?.came { $0.add(text: text ?? "") }
            }
            return
        }
        guard let parcel else {
            problem = "This iPhone gives yfme no folder to share. Open yfme and drop it there."
            return
        }
        // The first one that is a real file is the original. The others are made from it.
        let kind = kinds.first { $0.conforms(to: .data) && $0 != .fileURL && $0 != .url } ?? .data
        coming += 1
        p.loadFileRepresentation(forTypeIdentifier: kind.identifier) { [weak self] url, error in
            // The file is there only until this ends, so it is moved now, whatever its size.
            let got = url.flatMap { Self.move($0, called: p.suggestedName, kind: kind, into: parcel.folder) }
            let full = (error as NSError?)?.code == NSFileWriteOutOfSpaceError
            let small = got.flatMap { Self.small(parcel.folder.appendingPathComponent($0.file ?? "")) }
            self?.came { s in
                if let got { s.items.append(got) }
                if s.picture == nil { s.picture = small }
                if got == nil {
                    s.problem = full ? "This device is full. Free some space, then share it again." : "The other app did not give yfme the file."
                }
            }
        }
    }

    private func came(_ what: @escaping (Share) -> Void) {
        DispatchQueue.main.async {
            what(self)
            self.coming -= 1
            if self.coming == 0, self.keeping { self.finish?() }
        }
    }

    private func add(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Apps like to give the same link twice, once inside of the words.
        guard !t.isEmpty, !items.contains(where: { $0.text?.contains(t) ?? false }) else { return }
        items.removeAll { $0.text.map(t.contains) ?? false }
        items.append(Item(text: t))
    }

    private static func move(_ from: URL, called: String?, kind: UTType, into folder: URL) -> Item? {
        var name = (called ?? from.lastPathComponent).replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty || name == "share.json" { name = "file" }
        let ending = from.pathExtension.isEmpty ? kind.preferredFilenameExtension ?? "" : from.pathExtension
        if (name as NSString).pathExtension.isEmpty, !ending.isEmpty { name += "." + ending }
        var to = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: to.path) {
            let plain = (name as NSString).deletingPathExtension
            let end = (name as NSString).pathExtension
            to = folder.appendingPathComponent("\(plain) (\(n))" + (end.isEmpty ? "" : "." + end))
            n += 1
        }
        do {
            do {
                try FileManager.default.moveItem(at: from, to: to)
            } catch {
                // Not everything may be moved. A copy on the same disk takes no space either.
                try FileManager.default.copyItem(at: from, to: to)
            }
            let size = (try? to.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            let mime = UTType(filenameExtension: to.pathExtension)?.preferredMIMEType ?? kind.preferredMIMEType ?? ""
            return Item(file: to.lastPathComponent, name: to.lastPathComponent, mime: mime, size: Int64(size))
        } catch {
            return nil
        }
    }

    /// A small picture, made without opening the large one.
    private static func small(_ at: URL) -> UIImage? {
        guard let s = CGImageSourceCreateWithURL(at as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let how: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 900, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, how as CFDictionary).map { UIImage(cgImage: $0) }
    }

    // MARK: Keeping it

    /// Called when everything is there and written down.
    var finish: (() -> Void)?

    /// Writes the list, which makes it whole. False when that did not work.
    func close() -> Bool {
        guard let parcel, !items.isEmpty else { return false }
        var keep: [String: Any] = ["note": note, "collections": Array(chosen)]
        if !to.isEmpty { keep["to"] = to }
        if remind { keep["remind"] = ["at": Int(when.timeIntervalSince1970 * 1000), "text": note.isEmpty ? subject : note] }
        let list: [[String: Any]] = items.map { i in
            if let t = i.text { return ["text": t] }
            return ["path": i.file ?? "", "name": i.name, "mime": i.mime, "size": i.size]
        }
        do {
            try parcel.close(["items": list, "subject": subject, "keep": keep])
            return true
        } catch {
            problem = "This device is full. Free some space, then try again."
            return false
        }
    }

    func forget() { parcel?.throwAway() }

    /// The link that hands words over when there is no shared folder.
    var handOver: URL? {
        var c = URLComponents()
        c.scheme = "yfme"
        c.host = "share"
        c.queryItems = [URLQueryItem(name: "text", value: note.isEmpty ? words : "\(words)\n\(note)")]
        return c.url
    }
}
