import SwiftUI

/// Share, as in `prototype/screens/Share.png`, with what is known without yfme running. yfme finds out the rest when it saves.
struct SharePage: View {
    @ObservedObject var share: Share
    let keep: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    preview
                    Text(title).font(.yf(28, 700, width: 82)).foregroundColor(ink).accessibilityAddTraits(.isHeader)
                    if !name.isEmpty { Text(name).font(.yf(15)).foregroundColor(soft).lineLimit(4) }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: share.problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle")
                            .foregroundColor(Color(uiColor: share.problem == nil ? Look.accent : Look.warn))
                        Text(share.problem ?? promise).font(.yf(13)).foregroundColor(soft)
                    }
                    if !share.alone { choices } else { why }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            button
        }
        .background(Color(uiColor: Look.page).ignoresSafeArea())
    }

    private var ink: Color { Color(uiColor: Look.ink) }
    private var soft: Color { Color(uiColor: Look.inkSoft) }
    private var card: Color { Color(uiColor: Look.surface) }

    // MARK: What it is

    private var word: String {
        guard let f = share.files.first else {
            guard let url = share.link else { return "text" }
            let at = (url.host ?? "") + url.path
            let films = ["instagram.com/reel", "instagram.com/p/", "tiktok.com", "youtu.be", "youtube.com/watch", "youtube.com/shorts"]
            return films.contains { at.contains($0) } ? "reel" : "page"
        }
        let sorts = Set(share.files.map { $0.mime.split(separator: "/").first.map(String.init) ?? "" })
        if sorts.count > 1 { return "thing" }
        if f.mime.hasPrefix("image/") { return "photo" }
        if f.mime.hasPrefix("video/") { return "video" }
        return f.mime.hasPrefix("audio/") ? "sound" : "file"
    }

    private var title: String {
        if share.items.isEmpty { return share.coming > 0 ? "One moment" : "Nothing to keep" }
        let n = share.files.count
        return n > 1 ? "Keep \(n) \(word)s" : "Keep this \(word)"
    }

    private var name: String {
        if share.files.count == 1 { return share.files[0].name }
        if !share.files.isEmpty || !share.subject.isEmpty { return share.subject }
        return share.words
    }

    private var promise: String {
        switch word {
        case "reel": return "Video, caption and sound will be saved, so it stays even if the post is deleted."
        case "page": return "The page is saved as text with its pictures, so it stays even if the site goes away."
        case "text": return "It is on all your devices, and you find it by any word in it."
        default: return "It comes in as it is, in full quality. The original stays where it is."
        }
    }

    private var symbol: String {
        switch word {
        case "photo": return "photo"
        case "video", "reel": return "film"
        case "sound": return "waveform"
        case "page": return "link"
        case "text": return "text.alignleft"
        default: return "doc"
        }
    }

    private var preview: some View {
        ZStack(alignment: .topTrailing) {
            SwiftUI.Group {
                if let p = share.picture {
                    Image(uiImage: p).resizable().scaledToFill()
                } else if share.coming > 0, share.items.isEmpty {
                    ProgressView()
                } else {
                    Image(systemName: symbol).font(.system(size: 44)).foregroundColor(Color(uiColor: Look.accent))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: share.picture == nil ? 150 : 260)
            .background(card)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityHidden(true)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 17, weight: .medium)).foregroundColor(ink)
                    .frame(width: 44, height: 44).background(Color(uiColor: Look.raised), in: Circle())
            }
            .accessibilityLabel("Close")
            .padding(8)
        }
    }

    // MARK: What becomes of it

    private var why: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Why are you keeping it?").font(.yf(13)).foregroundColor(soft)
            TextField("", text: $share.note).font(.yf(15)).foregroundColor(ink).submitLabel(.done)
                .accessibilityLabel("Why are you keeping it?")
        }
        .padding(14)
        .background(card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private var choices: some View {
        why
        if !share.collections.isEmpty {
            Text("Put it in").font(.yf(19, 640, width: 90)).foregroundColor(ink).padding(.top, 6).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(share.collections) { chip($0) } }
            }
        }
        VStack(spacing: 6) {
            Toggle(isOn: $share.remind) { row("bell", "Remind me", share.remind ? nil : "Off") }
            if share.remind {
                DatePicker("When", selection: $share.when, in: Date()...).font(.yf(15)).foregroundColor(ink).padding(.leading, 52)
            }
            if !share.devices.isEmpty {
                HStack {
                    row("laptopcomputer.and.iphone", share.to.isEmpty ? "On all devices" : "Only on one", size)
                    Spacer()
                    Picker("Where", selection: $share.to) {
                        Text("All devices").tag("")
                        ForEach(share.devices) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
        }
        .tint(Color(uiColor: Look.accent))
        .padding(16)
        .background(card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func row(_ symbol: String, _ title: String, _ detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundColor(Color(uiColor: Look.accentText)).frame(width: 40, height: 40)
                .background(Color(uiColor: Look.accentSoft), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.yf(15, 600)).foregroundColor(ink)
                if let detail, !detail.isEmpty { Text(detail).font(.yf(13)).foregroundColor(soft) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func chip(_ c: Share.Choice) -> some View {
        let on = share.chosen.contains(c.id)
        return Button {
            if on { share.chosen.remove(c.id) } else { share.chosen.insert(c.id) }
        } label: {
            Text(c.name).font(.yf(15, 600)).foregroundColor(Color(uiColor: on ? Look.onAccent : Look.ink))
                .padding(.horizontal, 15).frame(minHeight: 44)
                .background(Color(uiColor: on ? Look.accent : Look.surface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var size: String {
        let all = share.files.reduce(Int64(0)) { $0 + $1.size }
        return all == 0 ? "" : ByteCountFormatter.string(fromByteCount: all, countStyle: .file)
    }

    private var ready: Bool { !share.keeping && (!share.items.isEmpty || share.coming > 0) }

    private var button: some View {
        Button(action: keep) {
            HStack(spacing: 10) {
                if share.keeping { ProgressView().tint(Color(uiColor: Look.onAccent)) } else { Image(systemName: "arrow.down") }
                // It closes at once, unless the other app is still handing the file over.
                Text(share.keeping ? "Taking it in" : "Keep it").font(.yf(17, 640))
                Spacer()
                Text(size).font(.yf(15))
            }
            .foregroundColor(Color(uiColor: Look.onAccent))
            .padding(.horizontal, 22)
            .frame(maxWidth: 520, minHeight: 58)
            .background(Color(uiColor: Look.accent), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .disabled(!ready)
        .opacity(ready || share.keeping ? 1 : 0.4)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
