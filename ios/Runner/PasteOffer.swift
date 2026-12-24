import UIKit
import UniformTypeIdentifiers

/// "Send what you copied", for a moment when yfme comes to the front and something new was copied on this iPhone. It is iOS's own paste
/// button, so nobody is asked again whether yfme may paste. Before iOS 16 nothing was asked, and yfme takes it by itself.
final class PasteOffer: NSObject {
    static let shared = PasteOffer()

    private var view: UIView?
    private var timer: Timer?

    /// The box, what is free under it, and a little between.
    private static let overBox: CGFloat = 90

    func look() {
        guard Phone.shared.watches, view == nil, Clip.isNew, let window = Self.window else { return }
        guard #available(iOS 16.0, *) else {
            if let got = Clip.read() { Phone.shared.tell("copied", got) }
            return
        }
        let v = OfferView { [weak self] in self?.hide() }
        v.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(v)
        NSLayoutConstraint.activate([
            v.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            // Over the box of the chat, with or without the keyboard. At the top it lay on the name and the menu.
            v.bottomAnchor.constraint(equalTo: window.keyboardLayoutGuide.topAnchor, constant: -Self.overBox),
            v.widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor, constant: -32),
        ])
        view = v
        UIAccessibility.post(notification: .layoutChanged, argument: v)
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.hide() }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        // Offered once. The next copy is offered again.
        if view != nil { Clip.markSeen() }
        view?.removeFromSuperview()
        view = nil
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
    }
}

@available(iOS 16.0, *)
private final class OfferView: UIView {
    private let done: () -> Void

    init(done: @escaping () -> Void) {
        self.done = done
        super.init(frame: .zero)
        // This is what the button hands to `paste(itemProviders:)` below.
        pasteConfiguration = UIPasteConfiguration(
            acceptableTypeIdentifiers: [UTType.png, UTType.image, UTType.url, UTType.utf8PlainText, UTType.plainText].map(\.identifier))
        backgroundColor = Look.surface
        layer.cornerRadius = 22
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let words = UILabel()
        words.text = "Send what you copied"
        words.font = Look.font(15, 600)
        words.textColor = Look.ink
        words.numberOfLines = 2

        let how = UIPasteControl.Configuration()
        how.baseBackgroundColor = Look.accent
        how.baseForegroundColor = Look.onAccent
        how.cornerStyle = .capsule
        how.displayMode = .labelOnly
        let paste = UIPasteControl(configuration: how)
        paste.target = self

        let close = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in self?.done() })
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.tintColor = Look.inkSoft
        close.accessibilityLabel = "Close"

        let row = UIStackView(arrangedSubviews: [words, paste, close])
        row.spacing = 12
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func paste(itemProviders: [NSItemProvider]) {
        guard let p = itemProviders.first else { return done() }
        if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                let png = data.flatMap(UIImage.init(data:))?.pngData()
                if let at = png.flatMap(Clip.keep) { Self.tell(["picture": at]) }
            }
        } else if p.canLoadObject(ofClass: String.self) {
            _ = p.loadObject(ofClass: String.self) { text, _ in
                if let text, !text.isEmpty { Self.tell(["text": text]) }
            }
        } else if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { Self.tell(["text": url.absoluteString]) }
            }
        }
        done()
    }

    private static func tell(_ what: [String: Any]) {
        DispatchQueue.main.async { Phone.shared.tell("copied", what) }
    }
}
