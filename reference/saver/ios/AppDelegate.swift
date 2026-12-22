import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "YfdmCookies") {
      let channel = FlutterMethodChannel(name: "yfdm/cookies", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "get",
              let args = call.arguments as? [String: Any],
              let url = args["url"] as? String,
              let host = URL(string: url)?.host else {
          result(FlutterMethodNotImplemented)
          return
        }
        let site = host.split(separator: ".").suffix(2).joined(separator: ".")
        // Cookies the in-app sign-in browser holds for this site, for the extractor.
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
          let list: [[String: Any]] = cookies
            .filter { $0.domain.hasSuffix(site) }
            .map { c in [
              "name": c.name,
              "value": c.value,
              "domain": "." + site,
              "path": c.path,
              "secure": c.isSecure,
              "expires": Int(c.expiresDate?.timeIntervalSince1970 ?? 0),
            ] }
          result(list)
        }
      }
    }
  }
}
