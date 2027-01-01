import Foundation
import Observation

/// What the shared core (phone.blood) says to show.
struct Screen: Decodable {
    struct Line: Decodable, Hashable { let n, text: String; let inside, read, now: Bool }
    struct Passage: Decodable, Hashable { let label: String; let at: Int; let lines: [Line] }
    struct Para: Decodable, Hashable, Identifiable { let i, who: Int; let name: String; let named, head: Bool; let text: String; var id: Int { i } }
    struct Earlier: Decodable, Hashable { let i: Int; let label: String }

    var status = "loading"
    var trouble = ""
    var waiting = false
    var naming = false
    var paragraphs: [Para] = []
    var more = false
    var latest: [Para] = []
    var card: Passage?
    var picked = false
    var passages: [Passage] = []
    var earlier: [Earlier] = []
    var translation = "KJV"
    var translations: [String] = []
    var titles: [String] = []
    /// The translation as it is called.
    var title: String { translations.firstIndex(of: translation).map { titles[$0] } ?? translation }
    var exported = 0
    var not_found = 0

    enum CodingKeys: CodingKey { case status, trouble, waiting, naming, paragraphs, more, latest, card, picked, passages, earlier, translation, translations, titles, exported, not_found }
    init() {}
    /// The core sends everything, or only a status and a reason when it has failed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(String.self, forKey: .status)
        trouble = try c.decode(String.self, forKey: .trouble)
        guard c.contains(.paragraphs) else { return }
        waiting = try c.decode(Bool.self, forKey: .waiting)
        naming = try c.decode(Bool.self, forKey: .naming)
        paragraphs = try c.decode([Para].self, forKey: .paragraphs)
        more = try c.decode(Bool.self, forKey: .more)
        latest = try c.decode([Para].self, forKey: .latest)
        card = try c.decodeIfPresent(Passage.self, forKey: .card)
        picked = try c.decode(Bool.self, forKey: .picked)
        passages = try c.decode([Passage].self, forKey: .passages)
        earlier = try c.decode([Earlier].self, forKey: .earlier)
        translation = try c.decode(String.self, forKey: .translation)
        translations = try c.decode([String].self, forKey: .translations)
        titles = try c.decode([String].self, forKey: .titles)
        exported = try c.decode(Int.self, forKey: .exported)
        not_found = try c.decode(Int.self, forKey: .not_found)
    }
}

/// The way to the core: text commands in, the state to show out.
@MainActor @Observable
final class Core {
    private(set) var screen = Screen()
    private(set) var level: Float = 0
    private(set) var started = false
    @ObservationIgnored private var seen: UInt64 = 0
    @ObservationIgnored private var timer: Timer?

    nonisolated static let files = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    nonisolated static let transcript = files.appending(path: "transcript.txt")

    func start(spoken: String, shown: String) {
        guard !started else { return }
        started = true
        cp_languages(spoken, shown)
        Translator.shared.connect()
        try? FileManager.default.createDirectory(at: Self.files.appending(path: "bibles"), withIntermediateDirectories: true)
        // iOS stops graphics work in the background, so the models run on the processor throughout.
        cp_start(Bundle.main.privateFrameworksPath ?? "", Models.folder.path(percentEncoded: false),
                 Bundle.main.bundleURL.appending(path: "bibles").path(percentEncoded: false),
                 Self.files.path(percentEncoded: false).trimmingSuffix("/"), 1)
        timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    func send(_ command: String) { if started { cp_send(command) } }

    private var visible = true
    func shown(_ yes: Bool) {
        visible = yes
        send(yes ? "quiet 0" : "quiet 1")
    }

    private func look() {
        guard visible else { return }
        let now = cp_level()
        if now != level { level = now }
        guard let raw = cp_state(&seen) else { return }
        defer { cp_free(raw) }
        do { screen = try JSONDecoder().decode(Screen.self, from: Data(bytes: raw, count: strlen(raw))) }
        catch { print("state:", error) }
    }
}

extension String {
    func trimmingSuffix(_ s: String) -> String { hasSuffix(s) ? String(dropLast(s.count)) : self }
}
