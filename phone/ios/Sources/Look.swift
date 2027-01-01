import Observation
import SwiftUI

/// What the user chose, and the colours and sizes that follow from it.
@MainActor @Observable
final class Look {
    enum Layout: Int { case latest, paragraphs, fullPage }
    enum Verses: Int { case panel, inText, off }

    var layout: Layout { didSet { keep("layout", layout.rawValue) } }
    var colours: Int { didSet { keep("colours", colours) } }
    var verses: Verses { didSet { keep("verses", verses.rawValue) } }
    var size: Int { didSet { keep("size", size) } }
    var sentences: Int { didSet { keep("sentences", sentences) } }
    /// Seconds that words wait before they are shown, so that they need not change afterwards.
    var hold: Int { didSet { keep("hold", hold) } }
    static let holds = [0, 1, 2, 4, 6]
    var bold: Bool { didSet { keep("bold", bold) } }
    var speakers: Bool { didSet { keep("speakers", speakers) } }
    var englishOnly: Bool { didSet { keep("englishOnly", englishOnly) } }
    var keepOn: Bool { didSet { keep("keepOn", keepOn) } }
    var panelOpen: Bool { didSet { keep("panelOpen", panelOpen) } }
    /// The Bible on show, for each language.
    var translation: String { didSet { keep("translation", translation) } }
    var bibel: String { didSet { keep("bibel", bibel) } }
    /// The language spoken and the one shown: "en" or "no".
    var spoken: String { didSet { keep("spoken", spoken) } }
    var shown: String { didSet { keep("shown", shown) } }

    /// The menu lies over the main screen. Not kept.
    var covered = false

    static let languages = ["en": "English", "no": "Norsk"]
    /// A text of the app, in the language shown.
    func t(_ english: String, _ norwegian: String) -> String { shown == "no" ? norwegian : english }
    /// The same, apart from any view.
    nonisolated static func t(_ english: String, _ norwegian: String) -> String { UserDefaults.standard.string(forKey: "shown") == "no" ? norwegian : english }
    /// "the English": what is left when an interpreter's other language is left out.
    var theSpoken: String { spoken == "no" ? t("the Norwegian", "det norske") : t("the English", "det engelske") }

    init() {
        let d = UserDefaults.standard
        let first = Locale.preferredLanguages.first ?? "en"
        let own = ["nb", "nn", "no"].contains(String(first.prefix(2))) ? "no" : "en"
        d.register(defaults: ["layout": 1, "colours": 0, "verses": 0, "size": 3, "sentences": 3, "bold": false, "speakers": true, "englishOnly": false, "keepOn": true, "panelOpen": true, "translation": "KJV", "bibel": "NB1930", "spoken": own, "shown": own])
        layout = Layout(rawValue: d.integer(forKey: "layout")) ?? .paragraphs
        colours = min(max(d.integer(forKey: "colours"), 0), Self.palettes.count - 1)
        verses = Verses(rawValue: d.integer(forKey: "verses")) ?? .panel
        size = min(max(d.integer(forKey: "size"), 0), Self.sizes.count - 1)
        sentences = d.integer(forKey: "sentences")
        hold = d.integer(forKey: "hold")
        bold = d.bool(forKey: "bold")
        speakers = d.bool(forKey: "speakers")
        englishOnly = d.bool(forKey: "englishOnly")
        keepOn = d.bool(forKey: "keepOn")
        panelOpen = d.bool(forKey: "panelOpen")
        translation = d.string(forKey: "translation") ?? "KJV"
        bibel = d.string(forKey: "bibel") ?? "NB1930"
        spoken = d.string(forKey: "spoken") ?? "en"
        shown = d.string(forKey: "shown") ?? "en"
    }

    private func keep(_ key: String, _ value: Any) { UserDefaults.standard.set(value, forKey: key) }

    private static let sizes: [CGFloat] = [14, 17, 20, 24, 28, 33, 39, 46, 54, 64, 76, 90]
    func bigger() { size = min(size + 1, Self.sizes.count - 1) }
    func smaller() { size = max(size - 1, 0) }
    var words: CGFloat { Self.sizes[size] * (layout == .latest ? 1.35 : layout == .fullPage ? 0.78 : 1) }
    /// Verses keep a little smaller than the words, so more of the passage fits.
    var verse: CGFloat { max(16, min(Self.sizes[size] * 0.85, 54)) }

    struct Palette { let bg, panel, text, quiet, accent, line, go, stop, onGo, mark, onMark: Color }
    var names: [String] { [t("Dark", "Mørk"), t("Light", "Lys"), t("White on black", "Hvitt på svart"), t("Yellow on black", "Gult på svart")] }
    private static let palettes: [Palette] = [
        make(0x14161A, 0x20242B, 0xF4F3EE, 0xB9BEC8, 0x8CCBFF, 0x3D444F, 0x1E7A46, 0xB3362B, 0xFFFFFF, 0x1F4A6E, 0xFFFFFF),
        make(0xFCFBF7, 0xF0EEE6, 0x14161A, 0x474C55, 0x0B4F94, 0xBDB9AC, 0x176B3A, 0xA32A20, 0xFFFFFF, 0xFFE08A, 0x14161A),
        make(0x000000, 0x000000, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0x000000, 0xFFFFFF, 0x000000),
        make(0x000000, 0x000000, 0xFFEB3B, 0xFFEB3B, 0xFFEB3B, 0xFFEB3B, 0xFFEB3B, 0xFFEB3B, 0x000000, 0xFFEB3B, 0x000000),
    ]
    private static func make(_ c: UInt32...) -> Palette {
        let k = c.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
        return Palette(bg: k[0], panel: k[1], text: k[2], quiet: k[3], accent: k[4], line: k[5], go: k[6], stop: k[7], onGo: k[8], mark: k[9], onMark: k[10])
    }
    var palette: Palette { Self.palettes[colours] }
    var scheme: ColorScheme { colours == 1 ? .light : .dark }
}

/// A large button in the chosen colours.
struct Big: ButtonStyle {
    var fill: Color
    var ink: Color
    var line: Color = .clear
    var bold = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 18, weight: bold ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(ink).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(line, lineWidth: 1.5))
            .contentShape(.rect).opacity(c.isPressed ? 0.6 : 1)
    }
}
