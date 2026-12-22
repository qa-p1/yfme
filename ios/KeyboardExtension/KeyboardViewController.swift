import UIKit

/// What was copied anywhere, one tap from any text field. It knows nothing of what is typed: letters go straight into the field and are
/// written down nowhere. "Full Access" is asked for only because iOS gives a keyboard no other way to the list that yfme writes for it.
@objc(KeyboardViewController)
final class KeyboardViewController: UIInputViewController {
    private enum Part: CaseIterable {
        case copies, pins, reels, search, letters

        var symbol: String {
            switch self {
            case .copies: return "doc.on.clipboard"
            case .pins: return "star"
            case .reels: return "film"
            case .search: return "magnifyingglass"
            case .letters: return "keyboard"
            }
        }

        var label: String {
            switch self {
            case .copies: return "Copied things"
            case .pins: return "Pinned"
            case .reels: return "Reels"
            case .search: return "Search what you copied"
            case .letters: return "Letters"
            }
        }
    }

    private static let tile: CGFloat = 74
    private static let gap: CGFloat = 8

    private var part = Part.copies
    private var copies: [CopyLine] = []
    private var reels: [CopyLine] = []
    private var sought = ""
    private var capitals = false
    private var signs = false
    private var message: String?
    private var again: Timer?

    private var tabs: [Part: UIButton] = [:]
    private let field = UILabel()
    private let fieldBox = UIView()
    private let list = UIStackView()
    private let lists = UIScrollView()
    private let letters = UIStackView()
    private var listHeight: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Look.line
        let all = UIStackView(arrangedSubviews: [head(), searchField(), listView(), letters, keys()])
        all.axis = .vertical
        all.spacing = Self.gap
        letters.axis = .vertical
        letters.spacing = 6
        all.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(all)
        NSLayoutConstraint.activate([
            all.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 10),
            all.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -10),
            all.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            all.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
        ])
        draw()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // yfme looks for this to know that the keyboard may read its lists.
        if hasFullAccess, let at = Group.lists?.appendingPathComponent("full") { try? Data().write(to: at) }
        copies = CopyLine.copies()
        reels = CopyLine.reels()
        draw()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Nothing that was looked for stays.
        again?.invalidate()
        sought = ""
        part = .copies
        capitals = false
        signs = false
        message = nil
    }

    // MARK: The row of buttons

    private func head() -> UIView {
        let mark = UILabel()
        mark.text = "yfme"
        mark.font = Look.font(18, 780, width: 76)
        mark.textColor = Look.ink
        mark.isAccessibilityElement = false
        let dot = UIView()
        dot.backgroundColor = Look.accent
        dot.layer.cornerRadius = 3.5
        let dotted = UIView()
        dotted.addSubview(dot)
        for v in [dot, dotted] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            dotted.widthAnchor.constraint(equalToConstant: 7),
            dot.widthAnchor.constraint(equalToConstant: 7),
            dot.heightAnchor.constraint(equalToConstant: 7),
            dot.leadingAnchor.constraint(equalTo: dotted.leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: dotted.centerYAnchor, constant: 4),
        ])
        let space = UIView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = UIStackView(arrangedSubviews: [mark, dotted, space])
        row.setCustomSpacing(2, after: mark)
        for p in Part.allCases {
            let b = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in self?.go(p) })
            b.setImage(UIImage(systemName: p.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
            b.tintColor = Look.ink
            b.accessibilityLabel = p.label
            b.layer.cornerRadius = 20
            b.widthAnchor.constraint(equalToConstant: 40).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            tabs[p] = b
            row.addArrangedSubview(b)
        }
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = .init(top: 0, leading: 8, bottom: 0, trailing: 8)
        return row
    }

    private func go(_ p: Part) {
        UIDevice.current.playInputClick()
        // The second tap on the glass or the letters closes them.
        part = part == p && (p == .search || p == .letters) ? .copies : p
        sought = ""
        message = nil
        draw()
    }

    private func searchField() -> UIView {
        fieldBox.backgroundColor = Look.surface
        fieldBox.layer.cornerRadius = 16
        field.font = Look.font(15)
        field.translatesAutoresizingMaskIntoConstraints = false
        fieldBox.addSubview(field)
        NSLayoutConstraint.activate([
            fieldBox.heightAnchor.constraint(equalToConstant: 40),
            field.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: 14),
            field.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: -14),
            field.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor),
        ])
        return fieldBox
    }

    private func draw() {
        for (p, b) in tabs {
            b.backgroundColor = p == part ? Look.raised : .clear
            b.accessibilityTraits = p == part ? [.button, .selected] : .button
        }
        fieldBox.isHidden = part != .search
        lists.isHidden = part == .letters
        letters.isHidden = part != .search && part != .letters
        listHeight?.constant = part == .search ? Self.tile : 2 * Self.tile + Self.gap
        if !letters.isHidden { drawLetters() }
        drawList()
    }

    // MARK: The list

    private func listView() -> UIView {
        list.axis = .vertical
        list.spacing = Self.gap
        list.translatesAutoresizingMaskIntoConstraints = false
        lists.showsVerticalScrollIndicator = false
        lists.addSubview(list)
        let h = lists.heightAnchor.constraint(equalToConstant: 2 * Self.tile + Self.gap)
        // iOS sets a height of its own for a moment while it shows a keyboard.
        h.priority = .init(999)
        listHeight = h
        NSLayoutConstraint.activate([
            h,
            list.leadingAnchor.constraint(equalTo: lists.contentLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: lists.contentLayoutGuide.trailingAnchor),
            list.topAnchor.constraint(equalTo: lists.contentLayoutGuide.topAnchor),
            list.bottomAnchor.constraint(equalTo: lists.contentLayoutGuide.bottomAnchor),
            list.widthAnchor.constraint(equalTo: lists.frameLayoutGuide.widthAnchor),
        ])
        return lists
    }

    private var newest: [CopyLine] { copies.sorted { $0.at > $1.at } }

    private func shown() -> ([CopyLine], String) {
        let nothing = "Nothing here yet. What you copy on any of your devices shows here."
        switch part {
        case .pins: return (copies.filter(\.pinned), "Nothing is pinned. Pin a copy in yfme, under Clipboard.")
        case .reels: return (reels, "No reels yet. Share one to yfme.")
        case .search:
            if sought.isEmpty { return (newest, nothing) }
            return ((newest + reels).filter { $0.fits(sought) }, "Nothing with these words.")
        case .copies, .letters:
            // The last copy first, then the pinned ones.
            let all = newest
            return (Array(all.prefix(1)) + all.dropFirst().filter(\.pinned) + all.dropFirst().filter { !$0.pinned }, nothing)
        }
    }

    private func drawList() {
        field.text = sought.isEmpty ? Part.search.label : sought
        field.textColor = sought.isEmpty ? Look.inkSoft : Look.ink
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        lists.contentOffset = .zero
        let (lines, empty) = shown()
        if let message {
            say(message)
        } else if !hasFullAccess {
            return say("Allow Full Access for yfme in Settings, General, Keyboard, Keyboards. It is only for showing your copies. Nothing you type is kept.")
        }
        if lines.isEmpty { return say(empty) }
        var i = 0
        while i < lines.count {
            let second = i + 1 < lines.count ? tile(lines[i + 1]) : UIView()
            let row = UIStackView(arrangedSubviews: [tile(lines[i]), second])
            row.distribution = .fillEqually
            row.spacing = Self.gap
            row.heightAnchor.constraint(equalToConstant: Self.tile).isActive = true
            list.addArrangedSubview(row)
            i += 2
        }
    }

    private func say(_ text: String) {
        let l = UILabel()
        l.text = text
        l.font = Look.font(14)
        l.textColor = Look.inkSoft
        l.numberOfLines = 0
        list.addArrangedSubview(l)
    }

    private func tile(_ line: CopyLine) -> UIView {
        let b = Key(back: Look.surface, corner: 16) { [weak self] in self?.paste(line) }
        let title = UILabel()
        title.text = line.title
        title.font = Look.font(14, 600)
        title.textColor = Look.ink
        title.numberOfLines = 2
        let about = UILabel()
        about.text = line.pinned ? "Pinned" : line.by.isEmpty ? ago(line.at) : "\(line.by), \(ago(line.at))"
        about.font = Look.font(12, 560)
        about.textColor = Look.inkSoft
        for v in [title, about] {
            v.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(v)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -12),
            title.topAnchor.constraint(equalTo: b.topAnchor, constant: 10),
            about.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            about.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            about.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -10),
            title.bottomAnchor.constraint(lessThanOrEqualTo: about.topAnchor, constant: -2),
        ])
        b.accessibilityLabel = "\(line.title), \(about.text ?? "")"
        return b
    }

    private func ago(_ at: Date) -> String {
        let gone = max(0, Int(-at.timeIntervalSinceNow))
        switch gone {
        case ..<60: return "now"
        case ..<3600: return "\(gone / 60) min"
        case ..<86_400: return "\(gone / 3600) h"
        default: return "\(gone / 86_400) d"
        }
    }

    private func paste(_ line: CopyLine) {
        if line.cut {
            // The list holds only its beginning, and half a text is worse than none.
            message = "It is long. Open yfme to copy all of it."
            return drawList()
        }
        textDocumentProxy.insertText(line.text)
    }

    // MARK: The keys

    private func keys() -> UIView {
        let usual = Key(back: Look.raised, corner: 9, text: "ABC") {}
        usual.accessibilityLabel = "Back to the usual keyboard"
        // iOS does both itself: a tap goes to the next keyboard, holding it shows all of them.
        usual.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        let space = Key(back: Look.surface, corner: 9, text: "space") { [weak self] in self?.write(" ") }
        let back = Key(back: Look.raised, corner: 9, symbol: "delete.left") { [weak self] in self?.less() }
        back.accessibilityLabel = "Delete"
        back.addAction(UIAction { [weak self] _ in self?.hold() }, for: .touchDown)
        back.addAction(UIAction { [weak self] _ in self?.again?.invalidate() }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        let enter = Key(back: Look.raised, corner: 9, symbol: "return") { [weak self] in self?.enter() }
        enter.accessibilityLabel = "Enter"
        let row = UIStackView(arrangedSubviews: [usual, space, back, enter])
        row.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true
        for k in [back, enter] { k.widthAnchor.constraint(equalTo: usual.widthAnchor).isActive = true }
        space.widthAnchor.constraint(equalTo: usual.widthAnchor, multiplier: 5 / 1.4).isActive = true
        return row
    }

    /// Held down it goes on, faster than a finger could.
    private func hold() {
        again?.invalidate()
        again = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.again = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in self?.less() }
        }
    }

    /// Into the field of the other app, or into the search.
    private func write(_ s: String) {
        if part == .search {
            sought += s
            drawList()
        } else {
            textDocumentProxy.insertText(s)
        }
        if capitals {
            capitals = false
            drawLetters()
        }
    }

    private func less() {
        guard part == .search else { return textDocumentProxy.deleteBackward() }
        if !sought.isEmpty { sought.removeLast() }
        drawList()
    }

    /// While something is looked for it takes the first one that was found.
    private func enter() {
        guard part == .search else { return textDocumentProxy.insertText("\n") }
        if !sought.isEmpty, let first = shown().0.first { paste(first) }
    }

    private func drawLetters() {
        letters.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows = signs ? ["1234567890", "@#€_&-+()/", "*\"':;!?.,"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for (n, r) in rows.enumerated() {
            let keys = r.map { c -> UIView in
                let s = capitals ? c.uppercased() : String(c)
                return Key(back: Look.surface, corner: 8, text: s) { [weak self] in self?.write(s) }
            }
            let middle = UIStackView(arrangedSubviews: keys)
            middle.distribution = .fillEqually
            middle.spacing = 5
            let row = UIStackView(arrangedSubviews: [middle])
            row.spacing = 11
            row.heightAnchor.constraint(equalToConstant: 42).isActive = true
            if n == 1, !signs {
                row.isLayoutMarginsRelativeArrangement = true
                row.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 16)
            }
            if n == 2 {
                let left = signs
                    ? Key(back: Look.raised, corner: 8, text: "=") { [weak self] in self?.write("=") }
                    : Key(back: capitals ? Look.surface : Look.raised, corner: 8, symbol: capitals ? "shift.fill" : "shift") { [weak self] in
                        self?.capitals.toggle()
                        self?.drawLetters()
                    }
                if !signs { left.accessibilityLabel = "Capitals" }
                let right = Key(back: Look.raised, corner: 8, text: signs ? "abc" : "?1") { [weak self] in
                    self?.signs.toggle()
                    self?.drawLetters()
                }
                for k in [left, right] { k.widthAnchor.constraint(equalToConstant: 44).isActive = true }
                row.insertArrangedSubview(left, at: 0)
                row.addArrangedSubview(right)
            }
            letters.addArrangedSubview(row)
        }
    }
}

/// Lets the keys click, if the person has that switched on.
extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

/// Something that can be pressed.
private final class Key: UIControl {
    private let back: UIColor

    init(back: UIColor, corner: CGFloat, text: String? = nil, symbol: String? = nil, tap: @escaping () -> Void) {
        self.back = back
        super.init(frame: .zero)
        backgroundColor = back
        layer.cornerRadius = corner
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = text
        var inside: UIView?
        if let text {
            let l = UILabel()
            l.text = text
            l.font = Look.font(text.count == 1 ? 20 : 18)
            l.textColor = Look.ink
            l.textAlignment = .center
            l.adjustsFontSizeToFitWidth = true
            inside = l
        } else if let symbol {
            let i = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19)))
            i.tintColor = Look.ink
            i.contentMode = .center
            inside = i
        }
        if let inside {
            inside.translatesAutoresizingMaskIntoConstraints = false
            addSubview(inside)
            NSLayoutConstraint.activate([
                inside.centerXAnchor.constraint(equalTo: centerXAnchor),
                inside.centerYAnchor.constraint(equalTo: centerYAnchor),
                inside.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
            ])
        }
        addAction(UIAction { _ in
            UIDevice.current.playInputClick()
            tap()
        }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? Look.line.blended(with: back) : back }
    }
}

private extension UIColor {
    /// Half of each, for a key that is pressed.
    func blended(with other: UIColor) -> UIColor {
        UIColor { t in
            var a = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
            var b = a
            self.resolvedColor(with: t).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
            other.resolvedColor(with: t).getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
            return UIColor(red: (a.0 + b.0) / 2, green: (a.1 + b.1) / 2, blue: (a.2 + b.2) / 2, alpha: 1)
        }
    }
}
