import SwiftUI
import Translation

/// Apple's translation, which works on this device. The core asks for one sentence at a time, on a
/// thread of its own, and waits for the answer.
@MainActor
final class Translator {
    static let shared = Translator()

    private final class Question {
        let from, to, text: String
        let answer: @Sendable (String?, Int32) -> Void
        init(from: String, to: String, text: String, answer: @escaping @Sendable (String?, Int32) -> Void) { (self.from, self.to, self.text, self.answer) = (from, to, text, answer) }
    }
    private var waiting: Question?
    private var arrived: CheckedContinuation<Void, Never>?
    /// Why nothing can be translated: -1 when this device cannot, -2 while its languages are not here.
    private var trouble: Int32 = 0

    private init() {}

    /// Hands the core its way to ask. Called once, before the core starts.
    func connect() {
        cp_translate_with { from, to, text, out, cap in
            guard let from, let to, let text, let out else { return -3 }
            let ask = (String(cString: from), String(cString: to), String(cString: text))
            let box = Box(), done = DispatchSemaphore(value: 0)
            Task { @MainActor in
                Translator.shared.ask(Question(from: ask.0, to: ask.1, text: ask.2) { text, code in box.text = text; box.code = code; done.signal() })
            }
            // As long as it takes: the menu may be open, or another app in front.
            done.wait()
            guard let text = box.text else { return box.code }
            let bytes = Array(text.utf8.prefix(Int(cap)))
            memcpy(out, bytes, bytes.count)
            return Int32(bytes.count)
        }
    }

    private final class Box: @unchecked Sendable { var text: String?; var code: Int32 = -3 }

    private func ask(_ q: Question) {
        if trouble != 0 { q.answer(nil, trouble); return }
        waiting?.answer(nil, -3)
        waiting = q
        arrived?.resume()
        arrived = nil
    }

    /// Another language was chosen: what was asked before is no longer needed.
    func reset() {
        trouble = 0
        waiting?.answer(nil, -3)
        waiting = nil
    }

    /// Answers questions with a session from SwiftUI, until it ends that session. `ready` is called
    /// when languages that were missing have arrived.
    func serve(_ session: TranslationSession, _ from: String, _ to: String, ready: () -> Void) async {
        func status() async -> LanguageAvailability.Status {
            await LanguageAvailability().status(from: Locale.Language(identifier: from), to: Locale.Language(identifier: to))
        }
        let first = await status()
        if Task.isCancelled { return }
        trouble = 0
        if first == .unsupported { give(up: -1); return }
        if first != .installed {
            // Until the languages are here, the words are shown as they were said.
            give(up: -2)
            // iOS asks the user. Refused, they can still be fetched in the Settings.
            try? await session.prepareTranslation()
            while await status() != .installed {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
            }
            trouble = 0
            ready()
        }
        while !Task.isCancelled {
            guard let q = waiting else {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { c in if Task.isCancelled || waiting != nil { c.resume() } else { arrived = c } }
                } onCancel: { Task { @MainActor in self.arrived?.resume(); self.arrived = nil } }
                continue
            }
            guard q.from == from, q.to == to else { waiting = nil; q.answer(nil, -3); continue }
            do {
                let text = try await session.translate(q.text).targetText
                if Task.isCancelled { return }
                // Languages may have been changed meanwhile, and another question may be waiting.
                if waiting !== q { continue }
                waiting = nil
                q.answer(text, 0)
            } catch {
                if Task.isCancelled { return }
                if waiting !== q { continue }
                // Put away, it may not be allowed to work. The sentence is kept until it is back.
                if UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .seconds(2)); continue }
                waiting = nil
                q.answer(nil, -3)
            }
        }
    }

    private func give(up code: Int32) {
        trouble = code
        waiting?.answer(nil, code)
        waiting = nil
    }
}

extension View {
    /// Keeps a translator at work while the language shown is not the one spoken.
    func translating(_ look: Look, _ core: Core) -> some View { modifier(Translating(look: look, core: core)) }
}

private struct Translating: ViewModifier {
    let look: Look
    let core: Core
    @State private var wanted: TranslationSession.Configuration?
    @State private var last = TranslationSession.Configuration()

    private struct Pair: Equatable { let from, to: String }
    /// Nothing under the menu: iOS asks on this screen whether to fetch the languages.
    private var pair: Pair? { look.spoken == look.shown || look.covered ? nil : Pair(from: look.spoken == "no" ? "nb" : "en", to: look.shown == "no" ? "nb" : "en") }

    func body(content: Content) -> some View {
        content
            .onChange(of: pair, initial: true) { _, pair in
                guard let pair else { wanted = nil; return }
                last.source = Locale.Language(identifier: pair.from)
                last.target = Locale.Language(identifier: pair.to)
                // iOS starts nothing for languages it has had before, unless told that this is new.
                last.invalidate()
                wanted = last
            }
            .translationTask(wanted) { session in
                guard let pair else { return }
                await Translator.shared.serve(session, pair.from, pair.to) { core.send("shown " + look.shown) }
            }
    }
}
