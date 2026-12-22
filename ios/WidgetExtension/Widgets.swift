import SwiftUI
import WidgetKit

@main
struct YfmeWidgets: WidgetBundle {
    var body: some Widget {
        Last()
        Drop()
    }
}

/// What `lib/system/widgets.dart` wrote. Never a hidden thing, and nothing while yfme is locked.
struct Shown: TimelineEntry {
    var date = Date()
    var text = ""
    var by = ""
    var next = ""
    var when: Date?

    static func now() -> Shown {
        guard let id = Group.id, let kept = UserDefaults(suiteName: id) else { return Shown() }
        let at = kept.string(forKey: "when").flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) }
        return Shown(
            text: kept.string(forKey: "text") ?? "", by: kept.string(forKey: "by") ?? "", next: kept.string(forKey: "next") ?? "", when: at)
    }

    /// The same without a reminder that has rung.
    func after(_ at: Date) -> Shown {
        var s = self
        s.date = at
        if let when, when <= at {
            s.next = ""
            s.when = nil
        }
        return s
    }
}

struct Reader: TimelineProvider {
    func placeholder(in context: Context) -> Shown { Shown(text: "Meet at the bakery, 14 Mill Lane", by: "Desk PC") }

    func getSnapshot(in context: Context, completion: @escaping (Shown) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Shown.now().after(Date()))
    }

    /// yfme asks for a new one after each change. By itself only the reminder goes away.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Shown>) -> Void) {
        let now = Shown.now()
        var all = [now.after(Date())]
        if let when = now.when, when > Date() { all.append(now.after(when)) }
        completion(Timeline(entries: all, policy: .never))
    }
}

private func page(_ name: String) -> URL { URL(string: "yfme://\(name)")! }

private extension View {
    /// iOS 17 draws the background itself, and takes it away on the lock screen.
    @ViewBuilder func onPage() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { Color(uiColor: Look.page) }
        } else {
            padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: Look.page))
        }
    }
}

private var small: [WidgetFamily] {
    if #available(iOS 16.0, *) { return [.accessoryCircular, .accessoryRectangular, .accessoryInline] }
    return []
}

// MARK: The last copy, with drop, find and record

struct Last: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Last", provider: Reader()) { LastView(shown: $0) }
            .configurationDisplayName("yfme")
            .description("Drop, find, record, and your last copy.")
            .supportedFamilies([.systemSmall, .systemMedium] + Array(small.dropFirst()))
    }
}

struct LastView: View {
    let shown: Shown
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if #available(iOS 16.0, *), family == .accessoryInline {
            Text(line)
        } else if #available(iOS 16.0, *), family == .accessoryRectangular {
            VStack(alignment: .leading) {
                Text(shown.by.isEmpty ? "yfme" : shown.by).font(.headline)
                Text(line).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(page("clipboard"))
            .onPage()
        } else {
            home.onPage()
        }
    }

    private var line: String { shown.text.isEmpty ? "Nothing copied yet" : shown.text }

    private var home: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Wordmark(size: 18)
                Spacer()
                if family != .systemSmall, let when = shown.when, !shown.next.isEmpty {
                    Link(destination: page("remember")) {
                        (Text(shown.next + ", ") + Text(when, style: Calendar.current.isDateInToday(when) ? .time : .date))
                            .font(.yf(12, 560)).foregroundColor(Color(uiColor: Look.inkSoft)).lineLimit(1)
                    }
                }
            }
            if family == .systemSmall {
                copy.widgetURL(page("clipboard"))
            } else {
                Link(destination: page("clipboard")) { copy }
                HStack(spacing: 8) {
                    way("drop", "plus", "Drop", loud: true)
                    way("search", "magnifyingglass", "Find")
                    way("voice", "mic", "Record")
                }
                .frame(height: 44)
            }
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(shown.text.isEmpty ? "What you copy on any device shows here" : shown.text)
                .font(.yf(15, 600)).foregroundColor(Color(uiColor: Look.ink)).lineLimit(family == .systemSmall ? 4 : 2)
            Spacer(minLength: 0)
            if !shown.by.isEmpty { Text(shown.by).font(.yf(12, 560)).foregroundColor(Color(uiColor: Look.inkSoft)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privacySensitive()
    }

    private func way(_ to: String, _ symbol: String, _ label: String, loud: Bool = false) -> some View {
        Link(destination: page(to)) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(label).font(.yf(14, 600))
            }
            .foregroundColor(Color(uiColor: loud ? Look.onAccent : Look.ink))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: loud ? Look.accent : Look.surface), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

// MARK: Only "Drop"

struct Drop: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Drop", provider: Reader()) { _ in DropView() }
            .configurationDisplayName("Drop")
            .description("Opens yfme where you drop something.")
            .supportedFamilies([.systemSmall] + Array(small.prefix(1)))
    }
}

struct DropView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        SwiftUI.Group {
            if #available(iOS 16.0, *), family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "plus").font(.title2)
                }
            } else {
                VStack(alignment: .leading) {
                    Wordmark(size: 18)
                    Spacer()
                    HStack {
                        Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                        Text("Drop").font(.yf(17, 640))
                    }
                    .foregroundColor(Color(uiColor: Look.onAccent))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color(uiColor: Look.accent), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drop something in yfme")
        .widgetURL(page("drop"))
        .onPage()
    }
}
