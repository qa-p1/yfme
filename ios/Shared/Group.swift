import Foundation

/// The folder that yfme shares with its share sheet, its keyboard and its widgets.
enum Group {
    private static let own = "group.io.github.qap1.yfme"

    /// The group's name, or nil when there is none. A tool that installs yfme with somebody's own Apple ID gives the group a name of its
    /// own, and says it in Info.plist or in the profile it puts into the app.
    static let id: String? = {
        let told = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let all = told + inProfile() + [own]
        let names = all.filter { $0.contains("yfme") } + all
        return names.first { folder(of: $0) != nil }
    }()

    static var folder: URL? { id.flatMap(folder(of:)) }

    private static func folder(of id: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    /// The groups that the profile allows. The profile is a signed file with a plain list inside.
    private static func inProfile() -> [String] {
        guard let at = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let all = try? Data(contentsOf: at),
              let from = all.range(of: Data("<?xml".utf8)),
              let to = all.range(of: Data("</plist>".utf8), in: from.lowerBound..<all.endIndex),
              let list = try? PropertyListSerialization.propertyList(
                  from: all.subdata(in: from.lowerBound..<to.upperBound), options: [], format: nil) as? [String: Any],
              let rights = list["Entitlements"] as? [String: Any]
        else { return [] }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }

    /// Where the share sheet and the keyboard leave things for yfme. `lib/system/share_in.dart` takes them.
    static var inbox: URL? { made("Inbox") }

    /// The lists of `lib/system/keyboard.dart`, brought here by yfme.
    static var lists: URL? { made("keyboard") }

    private static func made(_ name: String) -> URL? {
        guard let at = folder?.appendingPathComponent(name, isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: at, withIntermediateDirectories: true)
        return at
    }

    static func list(_ name: String) -> Any? {
        guard let at = lists?.appendingPathComponent(name), let data = try? Data(contentsOf: at) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}

/// One share on its way to yfme: a folder with the files, and `share.json`, which is written last. Without that yfme leaves it alone.
struct Parcel {
    let folder: URL

    init?() {
        guard let inbox = Group.inbox else { return nil }
        // yfme takes them in the order they came.
        let now = Int(Date().timeIntervalSince1970 * 1000)
        folder = inbox.appendingPathComponent("\(now)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
    }

    func close(_ list: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: list)
        try data.write(to: folder.appendingPathComponent("share.json"), options: .atomic)
    }

    func throwAway() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Those that were never finished, because iOS ended the share sheet.
    static func tidy() {
        guard let inbox = Group.inbox,
              let all = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.creationDateKey])
        else { return }
        for at in all where !FileManager.default.fileExists(atPath: at.appendingPathComponent("share.json").path) {
            let made = (try? at.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
            if made < Date(timeIntervalSinceNow: -86_400) { try? FileManager.default.removeItem(at: at) }
        }
    }
}
