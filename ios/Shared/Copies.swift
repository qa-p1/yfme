import Foundation

/// One line of the keyboard's list.
struct CopyLine {
    let id: String
    let title: String
    let text: String
    let by: String
    let at: Date
    var pinned = false
    /// The file holds only the beginning of a long text.
    var cut = false

    /// What was copied on any device. The core writes it (`keyboard_file`): never a hidden thing, never a secret.
    static func copies() -> [CopyLine] {
        read("copies.json") { j in
            let text = j["text"] as? String ?? ""
            let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return CopyLine(
                id: j["id"] as? String ?? "", title: String(flat.prefix(120)), text: text, by: j["by"] as? String ?? "",
                at: time(j["at"]), pinned: j["pinned"] as? Bool ?? false,
                // As in the core: a longer text is only begun there.
                cut: j["more"] as? Bool ?? (text.unicodeScalars.count >= 4000))
        }
    }

    static func reels() -> [CopyLine] {
        read("reels.json") { j in
            CopyLine(
                id: j["id"] as? String ?? "", title: j["title"] as? String ?? "", text: j["url"] as? String ?? "",
                by: j["by"] as? String ?? "", at: time(j["at"]))
        }
    }

    private static func time(_ v: Any?) -> Date {
        Date(timeIntervalSince1970: ((v as? NSNumber)?.doubleValue ?? 0) / 1000)
    }

    private static func read(_ name: String, _ of: ([String: Any]) -> CopyLine) -> [CopyLine] {
        (Group.list(name) as? [[String: Any]] ?? []).map(of).filter { !$0.text.isEmpty }
    }

    /// Every word from its start, without accents, as the search in yfme does.
    func fits(_ words: String) -> Bool {
        func parts(_ s: String) -> [String] {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        }
        let all = parts("\(title) \(text.prefix(1000)) \(by)")
        return parts(words).allSatisfy { w in all.contains { $0.hasPrefix(w) } }
    }
}
