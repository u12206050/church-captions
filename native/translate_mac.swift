// Apple's translation, made callable from C. It works without a network once macOS has the languages
// (System Settings, General, Language & Region, Translation Languages).
import Foundation
import Translation

private final class Box: @unchecked Sendable {
    var text: String?
    var code: Int32 = -3
}

@available(macOS 26.0, iOS 26.0, *)
private actor Sessions {
    static let shared = Sessions()
    private var open: [String: TranslationSession] = [:]

    func translate(_ text: String, from: String, to: String) async -> (String?, Int32) {
        let (a, b) = (Locale.Language(identifier: from), Locale.Language(identifier: to))
        let key = from + to
        if open[key] == nil {
            guard await LanguageAvailability().status(from: a, to: b) == .installed else { return (nil, -2) }
            open[key] = TranslationSession(installedSource: a, target: b)
        }
        do { return (try await open[key]!.translate(text).targetText, 0) }
        catch { open[key] = nil; return (nil, -3) }
    }
}

/// Bytes written to `out`, or one of the CC_ codes in cc_native.h. Waits for the answer, so it is
/// for a thread that has nothing else to do.
@_cdecl("cc_apple_translate")
public func translate(_ from: UnsafePointer<CChar>, _ to: UnsafePointer<CChar>, _ text: UnsafePointer<CChar>,
                      _ out: UnsafeMutablePointer<CChar>, _ cap: Int32) -> Int32 {
    guard #available(macOS 26.0, iOS 26.0, *) else { return -1 }
    let (a, b, source) = (String(cString: from), String(cString: to), String(cString: text))
    let box = Box(), done = DispatchSemaphore(value: 0)
    Task.detached {
        (box.text, box.code) = await Sessions.shared.translate(source, from: a, to: b)
        done.signal()
    }
    if done.wait(timeout: .now() + 20) == .timedOut { return -3 }
    guard let result = box.text else { return box.code }
    let bytes = Array(result.utf8.prefix(Int(cap)))
    memcpy(out, bytes, bytes.count)
    return Int32(bytes.count)
}
