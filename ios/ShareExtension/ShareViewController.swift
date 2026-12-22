import SwiftUI
import UIKit

/// "Share, yfme". Nothing is kept before "Keep it".
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let share = Share()

    override func viewDidLoad() {
        super.viewDidLoad()
        // Always dark, as Share is everywhere.
        overrideUserInterfaceStyle = .dark
        let page = UIHostingController(
            rootView: SharePage(share: share, keep: { [weak self] in self?.keep() }, close: { [weak self] in self?.leave() }))
        addChild(page)
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(page.view)
        page.didMove(toParent: self)
        // Pulling the page down must not lose what is still being taken in, nor leave half of it behind.
        isModalInPresentation = true
        share.take((extensionContext?.inputItems as? [NSExtensionItem]) ?? [])
    }

    private func keep() {
        share.keeping = true
        share.finish = { [weak self] in self?.done() }
        if share.coming == 0 { done() }
    }

    private func done() {
        if share.alone {
            if let url = share.handOver { open(url) }
        } else if !share.close() {
            // The page says why, and it can be tried again.
            share.keeping = false
            return
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func leave() {
        share.forget()
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }

    /// An extension may not open its app by itself. The app that shows it can, and it is found up the chain.
    private func open(_ url: URL) {
        typealias Open = @convention(c) (AnyObject, Selector, URL, NSDictionary, AnyObject?) -> Void
        let how = NSSelectorFromString("openURL:options:completionHandler:")
        var next: UIResponder? = self
        while let r = next {
            if r.isKind(of: UIApplication.self), r.responds(to: how), let m = r.method(for: how) {
                unsafeBitCast(m, to: Open.self)(r, how, url, NSDictionary(), nil)
                return
            }
            next = r.next
        }
    }
}
