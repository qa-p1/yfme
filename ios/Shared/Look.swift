import CoreText
import SwiftUI
import UIKit

/// yfme's colours and letters for what iOS draws without Flutter. They are the ones of `docs/design.md`.
enum Look {
    static let page = both(0xF2E9F3, 0x150A18)
    static let surface = both(0xFFFFFF, 0x211226)
    static let raised = both(0xF9F3FA, 0x2F1C35)
    static let ink = both(0x240F29, 0xF7EAF9)
    static let inkSoft = both(0x65506B, 0xC5ADCB)
    static let line = both(0xE3D3E6, 0x452C4D)
    static let accent = both(0x9C2BB0, 0xE79BF5)
    static let onAccent = both(0xFFFFFF, 0x2A0A31)
    static let accentSoft = both(0xF5DAF9, 0x55245F)
    static let accentText = both(0x7B1C8C, 0xF3C2FB)
    static let warn = both(0xB92E1A, 0xFF8A78)

    private static func both(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? one(dark) : one(light) }
    }

    private static func one(_ c: UInt32) -> UIColor {
        UIColor(
            red: CGFloat(c >> 16 & 0xFF) / 255, green: CGFloat(c >> 8 & 0xFF) / 255, blue: CGFloat(c & 0xFF) / 255, alpha: 1)
    }

    /// The app's own font lies in the app. An extension lies in `yfme.app/PlugIns`.
    private static let name: String? = {
        var app = Bundle.main.bundleURL
        if app.pathExtension == "appex" { app = app.deletingLastPathComponent().deletingLastPathComponent() }
        let at = app.appendingPathComponent(
            "Frameworks/App.framework/flutter_assets/packages/yf_kit/fonts/BricolageGrotesque.ttf")
        guard let all = CTFontManagerCreateFontDescriptorsFromURL(at as CFURL) as? [CTFontDescriptor], let first = all.first
        else { return nil }
        // It may be there already, which is no problem.
        CTFontManagerRegisterFontsForURL(at as CFURL, .process, nil)
        return CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String
    }()

    /// The two ways the font changes, by the names that are numbers in it: `wght` and `wdth`.
    private static let weightAxis = 0x7767_6874
    private static let widthAxis = 0x7764_7468

    static func font(_ size: CGFloat, _ weight: Int = 430, width: Int = 100) -> UIFont {
        guard let name else { return .systemFont(ofSize: size, weight: weight >= 560 ? .semibold : .regular) }
        let how = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let d = UIFontDescriptor(fontAttributes: [.name: name, how: [weightAxis: weight, widthAxis: width]])
        return UIFont(descriptor: d, size: size)
    }
}

extension Font {
    static func yf(_ size: CGFloat, _ weight: Int = 430, width: Int = 100) -> Font {
        Font(Look.font(size, weight, width: width) as CTFont)
    }
}

/// `yfme` and its dot.
struct Wordmark: View {
    var size: CGFloat = 18

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            Text("yfme").font(.yf(size, 780, width: 76)).foregroundColor(Color(uiColor: Look.ink))
            Circle().fill(Color(uiColor: Look.accent)).frame(width: size * 0.39, height: size * 0.39)
                .padding(.bottom, size * 0.28)
        }
        .accessibilityElement()
        .accessibilityLabel("yfme")
    }
}
