import UIKit
import UniformTypeIdentifiers

/// "Share > yfdm": hands the shared link to the app and gets out of the way.
@objc(ShareViewController)
class ShareViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await forward() }
    }

    private func forward() async {
        var text: String?
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        outer: for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                    text = url.absoluteString
                    break outer
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let s = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    text = s
                }
            }
            if text == nil { text = item.attributedContentText?.string }
            if text != nil { break }
        }
        if let text, var c = URLComponents(string: "yfdm://add") {
            c.queryItems = [URLQueryItem(name: "url", value: text)]
            if let url = c.url { await MainActor.run { openApp(url) } }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Extensions can't call UIApplication.open directly; find the app in the
    /// responder chain and send it the same message.
    @MainActor private func openApp(_ url: URL) {
        typealias OpenFn = @convention(c) (AnyObject, Selector, URL, NSDictionary, AnyObject?) -> Void
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.isKind(of: UIApplication.self), r.responds(to: selector) {
                let fn = unsafeBitCast(r.method(for: selector), to: OpenFn.self)
                fn(r, selector, url, NSDictionary(), nil)
                return
            }
            responder = r.next
        }
    }
}
