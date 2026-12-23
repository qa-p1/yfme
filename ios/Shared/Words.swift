import CoreGraphics
import Foundation
import ImageIO
import Vision

#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

/// Apple's own reader of words in pictures, on the device alone. For iOS and macOS. The contract is in
/// `lib/system/words_reader.dart`.
enum Words {
    private static let queue = DispatchQueue(label: "io.github.qap1.yfme.words", qos: .utility)

    static func attach(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "yfme/words", binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            guard call.method == "read" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let about = call.arguments as? [String: Any], let path = about["path"] as? String else {
                result(FlutterError(code: "no_path", message: nil, details: nil))
                return
            }
            queue.async {
                let answer = autoreleasepool { () -> Any in
                    do {
                        return try read(path)
                    } catch {
                        // In the background an iPhone lets nobody use the part that reads.
                        return FlutterError(code: "not_read", message: nil, details: nil)
                    }
                }
                DispatchQueue.main.async { result(answer) }
            }
        }
    }

    private static func read(_ path: String) throws -> [[String: Any]] {
        guard let picture = upright(path) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let known = (try? request.supportedRecognitionLanguages()) ?? []
        if !known.isEmpty { request.recognitionLanguages = inOrder(known) }
        if #available(iOS 16.0, macOS 13.0, *) { request.automaticallyDetectsLanguage = true }
        try VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
        var lines: [[String: Any]] = []
        for seen in request.results ?? [] {
            guard let text = seen.topCandidates(1).first?.string, !text.isEmpty else { continue }
            // Vision counts from the bottom, yfme from the top.
            let at = seen.boundingBox
            let box: [Double] = [
                Double(at.minX), Double(1 - at.maxY), Double(at.width), Double(at.height),
            ]
            lines.append(["text": text, "box": box])
        }
        return lines
    }

    /// The languages of the person first: the reader goes by their order.
    private static func inOrder(_ known: [String]) -> [String] {
        func short(_ language: String) -> Substring { language.prefix { $0 != "-" && $0 != "_" } }
        var first: [String] = []
        for own in Locale.preferredLanguages {
            for language in known where short(language) == short(own) && !first.contains(language) {
                first.append(language)
            }
        }
        return first + known.filter { !first.contains($0) }
    }

    /// The picture as a person sees it, turned as the camera noted, and not larger than the reader needs.
    private static func upright(_ path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let how: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4000,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary)
    }
}
