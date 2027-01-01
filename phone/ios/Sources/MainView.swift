import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The one screen: the words, the verses being read, and a bar of large buttons.
struct MainView: View {
    @Environment(Core.self) private var core
    @Environment(Look.self) private var look
    @Environment(Microphone.self) private var microphone
    @State private var menu = false
    @State private var naming: Screen.Para?
    @State private var name = ""
    @State private var refused = false
    @State private var lost = false

    var body: some View {
        let p = look.palette, s = core.screen
        GeometryReader { room in
            let beside = room.size.width >= 600 && room.size.width > room.size.height
            let card = look.verses == .panel ? s.card : nil
            VStack(spacing: 0) {
                let trouble = microphone.trouble.isEmpty ? s.trouble : microphone.trouble
                if !trouble.isEmpty {
                    Text(trouble).font(.system(size: 17)).padding(.horizontal, 16).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading).background(p.panel)
                }
                if beside {
                    HStack(spacing: 0) {
                        Words(name: rename)
                        if let card { p.line.frame(width: 1); Verses(card: card, closable: false).frame(width: room.size.width * 0.45) }
                    }
                } else {
                    Words(name: rename)
                    if let card {
                        p.line.frame(height: 1)
                        Verses(card: card, closable: true).frame(height: look.panelOpen ? room.size.height * 0.4 : nil)
                    }
                }
                Meter()
                bar
            }
        }
        .foregroundStyle(p.text).background(p.bg)
        .fullScreenCover(isPresented: $menu, onDismiss: { look.covered = false }) { MenuView() }
        .alert(look.t("Who is speaking?", "Hvem snakker?"), isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { who in
            TextField(look.t("Name", "Navn"), text: $name).textInputAutocapitalization(.words)
            Button(look.t("Everywhere", "Overalt")) { core.send("name \(who.who) " + name.trimmingCharacters(in: .whitespaces)) }
            Button(look.t("Only here", "Bare her")) { core.send("only \(who.i) " + name.trimmingCharacters(in: .whitespaces)) }
            Button(look.t("Cancel", "Avbryt"), role: .cancel) {}
        }
        .alert(look.t("The microphone is off", "Mikrofonen er av"), isPresented: $refused) {
            Button(look.t("Open settings", "Åpne innstillinger")) { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            Button(look.t("Not now", "Ikke nå"), role: .cancel) {}
        } message: { Text(look.t("Church Captions needs the microphone to write down what is said. Turn it on in Settings.", "Church Captions trenger mikrofonen for å skrive ned det som blir sagt. Slå den på i Innstillinger.")) }
        .alert(look.t("No such verse. Try “John 3:16”.", "Fant ikke verset. Prøv «Johannes 3,16»."), isPresented: $lost) { Button("OK") {} }
        .onChange(of: s.not_found) { _, _ in lost = true }
        .onChange(of: s.status) { _, now in if now == "broken" && microphone.on { microphone.stop(core) } }
    }

    private func rename(_ para: Screen.Para) { name = para.named ? para.name : ""; naming = para }

    private var bar: some View {
        let p = look.palette, s = core.screen.status
        let on = microphone.on, can = on || s == "ready" || s == "listening"
        return HStack(spacing: 6) {
            Button(on ? look.t("■  Stop", "■  Stopp") : can ? "●  Start" : s == "broken" ? look.t("Stopped", "Stoppet") : look.t("Getting ready…", "Gjør klar…")) {
                if on { microphone.stop(core) } else { Task { refused = await !microphone.start(core) } }
            }
            .buttonStyle(Big(fill: on ? p.stop : p.go, ink: p.onGo, bold: true)).disabled(!can).opacity(can ? 1 : 0.6)
            .accessibilityLabel(on ? look.t("Stop listening", "Slutt å lytte") : look.t("Start listening", "Begynn å lytte"))
            Button("A −") { look.smaller() }.accessibilityLabel(look.t("Smaller text", "Mindre tekst")).buttonStyle(Big(fill: p.bg, ink: p.text, line: p.line)).frame(width: 66)
            Button("A +") { look.bigger() }.accessibilityLabel(look.t("Larger text", "Større tekst")).buttonStyle(Big(fill: p.bg, ink: p.text, line: p.line)).frame(width: 66)
            Button(look.t("Menu", "Meny")) { look.covered = true; menu = true }.buttonStyle(Big(fill: p.bg, ink: p.text, line: p.line)).frame(width: 84)
        }
        .padding(8)
    }
}

/// Loudness.
private struct Meter: View {
    @Environment(Core.self) private var core
    @Environment(Look.self) private var look
    @Environment(Microphone.self) private var microphone
    var body: some View {
        look.palette.panel.frame(height: 4).overlay(alignment: .leading) {
            look.palette.accent.scaleEffect(x: microphone.on ? CGFloat(min(1, core.level * 1.6)) : 0, anchor: .leading)
        }
        .accessibilityHidden(true)
    }
}

/// What has been said.
private struct Words: View {
    let name: (Screen.Para) -> Void
    @Environment(Core.self) private var core
    @Environment(Look.self) private var look
    @State private var place = ScrollPosition(edge: .bottom)
    /// Whether to stay with the newest words. Scrolling up stops it, reaching the end resumes it.
    @State private var follow = true
    @State private var byHand = false

    private struct Extent: Equatable { let height: CGFloat; let atEnd: Bool }

    var body: some View {
        let p = look.palette, s = core.screen
        let all = look.layout == .latest ? s.latest : s.paragraphs
        GeometryReader { room in
            ScrollView {
                // Not a lazy stack: that one guesses the height of what is out of sight, and leaves a
                // gap at the end when the guess is wrong.
                VStack(alignment: .leading, spacing: look.words * (look.layout == .fullPage ? 0.3 : 0.7)) {
                    if all.isEmpty && !s.waiting {
                        Text(look.t("Press Start, and what is said appears here.\n\nIt goes on listening while you use another app, such as your Bible.", "Trykk Start, så kommer det som blir sagt her.\n\nAppen lytter videre mens du bruker en annen app, som Bibelen din."))
                            .font(.system(size: 22)).foregroundStyle(p.quiet)
                    }
                    if s.more && look.layout != .latest {
                        Button(look.t("↑  Show from the beginning", "↑  Vis fra begynnelsen")) { follow = false; core.send("all") }.font(.system(size: 18, weight: .bold)).foregroundStyle(p.accent).frame(minHeight: 48)
                    }
                    ForEach(all) { para($0) }
                    if s.waiting { Text(look.t("Waiting for \(look.theSpoken)…", "Venter på \(look.theSpoken)…")).font(.system(size: max(17, look.words * 0.65))).foregroundStyle(p.quiet) }
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: look.layout == .latest ? .bottomLeading : .topLeading)
            }
            // Kept clear of the clock.
            .padding(.top, 1)
            .scrollPosition($place)
            .onScrollPhaseChange { _, now in byHand = now == .interacting || now == .decelerating || now == .tracking }
            .onScrollGeometryChange(for: Extent.self) { g in
                Extent(height: g.contentSize.height, atEnd: g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 24)
            } action: { old, now in
                if byHand { follow = now.atEnd } else if follow && !now.atEnd { place.scrollTo(edge: .bottom) }
            }
            .onChange(of: room.size) { if follow { Task { place.scrollTo(edge: .bottom) } } }
            .overlay(alignment: .bottom) {
                if !follow {
                    Button(look.t("↓  Newest words", "↓  Nyeste ord")) { follow = true; core.send("recent"); place.scrollTo(edge: .bottom) }
                        .buttonStyle(Big(fill: p.accent, ink: p.bg, bold: true)).fixedSize().padding(.bottom, 10)
                }
            }
        }
        .onChange(of: look.size) { if follow { place.scrollTo(edge: .bottom) } }
        .onChange(of: look.layout) { follow = true; place.scrollTo(edge: .bottom) }
    }

    @ViewBuilder private func para(_ x: Screen.Para) -> some View {
        let p = look.palette
        VStack(alignment: .leading, spacing: 4) {
            if look.speakers && core.screen.naming && x.head {
                Button { name(x) } label: { Text(x.named ? x.name : x.name + look.t(" – add name", " – legg til navn")).font(.system(size: max(17, look.words * 0.65), weight: .bold)).frame(minHeight: 44) }
                    .foregroundStyle(p.accent).accessibilityHint(x.named ? look.t("Changes the name", "Endrer navnet") : look.t("Adds a name", "Legger til et navn"))
            }
            Text(x.text).font(.system(size: look.words, weight: look.bold ? .bold : .regular)).lineSpacing(look.words * (look.layout == .fullPage ? 0.05 : 0.15))
                .fixedSize(horizontal: false, vertical: true)
            if look.verses == .inText {
                ForEach(core.screen.passages.filter { $0.at == x.i }, id: \.label) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(c.label)  (\(core.screen.title))").font(.system(size: look.verse, weight: .bold)).foregroundStyle(p.accent)
                        Lines(lines: c.lines)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(p.panel, in: .rect(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.accent, lineWidth: 1.5)).padding(.top, 4)
                }
            }
        }
    }
}

/// Verses: those that have been read stand on a colour, and the one being read now is bold.
private struct Lines: View {
    let lines: [Screen.Line]
    @Environment(Look.self) private var look
    var body: some View {
        let p = look.palette
        ForEach(lines, id: \.n) { l in
            let read = l.read && lines.count > 1
            Text("\(l.n)  \(l.text)").font(.system(size: look.verse, weight: l.now || look.bold ? .bold : .regular))
                .foregroundStyle(read ? p.onMark : l.inside ? p.text : p.quiet).lineSpacing(look.verse * 0.12)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8).padding(.vertical, read ? 7 : 3).frame(maxWidth: .infinity, alignment: .leading)
                .background(read ? p.mark : .clear, in: .rect(cornerRadius: 10))
                .accessibilityLabel((l.now ? look.t("Being read, verse ", "Leses nå, vers ") : "") + "\(l.n) \(l.text)").id(l.n)
        }
    }
}

/// The passage being read, with the verses around it.
private struct Verses: View {
    let card: Screen.Passage
    let closable: Bool
    @Environment(Core.self) private var core
    @Environment(Look.self) private var look

    /// Book, chapter and verse being read; the page turns when it changes, and is otherwise left
    /// where the user put it.
    private var now: String? { card.lines.first(where: \.now)?.n }
    private var place: String { (card.label.split(whereSeparator: { ":,".contains($0) }).first.map(String.init) ?? "") + (now ?? "") }

    var body: some View {
        let p = look.palette, open = look.panelOpen || !closable
        VStack(spacing: 0) {
            HStack {
                Text("\(card.label)  (\(core.screen.title))").font(.system(size: 21, weight: .bold)).foregroundStyle(p.accent).accessibilityAddTraits(.isHeader)
                Spacer()
                if closable {
                    Button(open ? look.t("Hide", "Skjul") : look.t("Show", "Vis")) { look.panelOpen.toggle() }.font(.system(size: 18, weight: .bold)).foregroundStyle(p.accent)
                        .frame(minWidth: 60, minHeight: 48).accessibilityLabel(open ? look.t("Hide the verses", "Skjul versene") : look.t("Show the verses", "Vis versene"))
                }
            }
            .padding(.leading, 6).frame(minHeight: 48)
            if open {
                ScrollViewReader { page in
                    ScrollView { VStack(alignment: .leading, spacing: 4) { Lines(lines: card.lines) } }
                        .onChange(of: place, initial: true) { if let now { Task { page.scrollTo(now, anchor: UnitPoint(x: 0, y: 0.25)) } } }
                }
                HStack(spacing: 6) {
                    Button(look.t("‹  Before", "‹  Forrige")) { core.send("step back") }.buttonStyle(Big(fill: p.bg, ink: p.text, line: p.line))
                    if core.screen.picked { Button(look.t("Follow", "Følg")) { core.send("latest") }.buttonStyle(Big(fill: p.accent, ink: p.bg, bold: true)).accessibilityLabel(look.t("Follow the reading again", "Følg lesingen igjen")) }
                    Button(look.t("After  ›", "Neste  ›")) { core.send("step next") }.buttonStyle(Big(fill: p.bg, ink: p.text, line: p.line))
                }
                .padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 12).background(p.panel)
    }
}
