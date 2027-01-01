import SwiftUI
import UniformTypeIdentifiers

/// Everything that is not needed at every moment: how the text looks, finding a verse, saving.
struct MenuView: View {
    @Environment(Core.self) private var core
    @Environment(Look.self) private var look
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var find = ""
    @State private var clearing = false
    @State private var picking = false
    @State private var sharing = false
    @State private var note = ""
    /// A language that needs its file first.
    @State private var wanted = ""
    @Environment(Models.self) private var models

    var body: some View {
        @Bindable var look = look
        let p = look.palette, s = core.screen
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(look.t("Menu", "Meny")).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(look.t("Done", "Ferdig")) { dismiss() }.buttonStyle(Big(fill: p.accent, ink: p.bg, bold: true)).frame(width: 100)
                }

                heading(look.t("Find a verse", "Finn et vers"))
                HStack {
                    TextField("", text: $find, prompt: Text(look.t("John 3:16", "Johannes 3,16")).foregroundStyle(p.quiet)).font(.system(size: 20)).padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.line, lineWidth: 1.5))
                        .autocorrectionDisabled().textInputAutocapitalization(.words).submitLabel(.search).onSubmit(search).accessibilityLabel(look.t("Verse", "Vers"))
                    Button(look.t("Find", "Finn"), action: search).buttonStyle(plain).frame(width: 90)
                }
                if !s.earlier.isEmpty {
                    heading(look.t("Earlier verses", "Tidligere vers"))
                    ForEach(s.earlier, id: \.i) { e in
                        Button(e.label) { core.send("show \(e.i)"); showPanel(); dismiss() }.font(.system(size: 20, weight: .bold)).foregroundStyle(p.accent).frame(minHeight: 44)
                    }
                }

                heading(look.t("Languages", "Språk"))
                Languages(name: look.t("Language spoken", "Språket som snakkes"), chosen: look.spoken) { l in
                    if models.ready.contains(l) { look.spoken = l } else { wanted = l }
                }.disabled(models.busy)
                if !models.note.isEmpty { Text(models.note) }
                Languages(name: look.t("Language shown", "Språket som vises"), chosen: look.shown) { look.shown = $0 }

                heading(look.t("Words on the screen", "Ordene på skjermen"))
                HStack(spacing: 6) {
                    choice(look.t("Latest", "Siste"), look.layout == .latest) { look.layout = .latest }
                    choice(look.t("Paragraphs", "Avsnitt"), look.layout == .paragraphs) { look.layout = .paragraphs }
                    choice(look.t("Full page", "Hel side"), look.layout == .fullPage) { look.layout = .fullPage }
                }
                if look.layout == .latest {
                    Stepper(look.t("Sentences", "Setninger") + ": \(look.sentences)", value: $look.sentences, in: 1...8).frame(minHeight: 52)
                }
                Text(look.t("Calmer text: words come a little later, and then stay put", "Roligere tekst: ordene kommer litt senere, og står så i ro")).padding(.top, 8)
                HStack(spacing: 6) {
                    ForEach(Look.holds, id: \.self) { n in
                        choice(n == 0 ? look.t("Off", "Av") : "\(n) s", look.hold == n) { look.hold = n }
                            .accessibilityLabel(n == 0 ? look.t("Calmer text is off", "Roligere tekst er av") : n == 1 ? look.t("Wait 1 second", "Vent 1 sekund") : look.t("Wait \(n) seconds", "Vent \(n) sekunder"))
                    }
                }
                Toggle(look.t("Bold text", "Fet skrift"), isOn: $look.bold).frame(minHeight: 52)
                Toggle(look.t("Show who is speaking", "Vis hvem som snakker"), isOn: $look.speakers).frame(minHeight: 52)
                Toggle(look.t("When someone interprets, show only \(look.theSpoken)", "Når noen tolker, vis bare \(look.theSpoken)"), isOn: $look.englishOnly).frame(minHeight: 52)
                Toggle(look.t("Keep the screen on while listening", "Hold skjermen på mens appen lytter"), isOn: $look.keepOn).frame(minHeight: 52)

                heading(look.t("Colours", "Farger"))
                ForEach([0, 2], id: \.self) { row in
                    HStack(spacing: 6) { ForEach(row..<row + 2, id: \.self) { i in choice(look.names[i], look.colours == i) { look.colours = i } } }
                }

                heading(look.t("Bible verses", "Bibelvers"))
                HStack(spacing: 6) {
                    choice(height == .compact ? look.t("Beside", "Ved siden") : look.t("Below", "Under"), look.verses == .panel) { showPanel() }
                    choice(look.t("In the text", "I teksten"), look.verses == .inText) { look.verses = .inText }
                    choice(look.t("Off", "Av"), look.verses == .off) { look.verses = .off }
                }
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: 3), spacing: 6) {
                    ForEach(Array(zip(s.translations, s.titles)), id: \.0) { t, title in
                        choice(title, s.translation == t) { if look.shown == "no" { look.bibel = t } else { look.translation = t } }
                    }
                }
                Button(look.t("Add a Bible from a file…", "Legg til en bibel fra en fil…")) { picking = true }.font(.system(size: 18, weight: .bold)).foregroundStyle(p.accent).frame(minHeight: 48)

                heading(look.t("This service", "Dette møtet"))
                Button(look.t("Share or save the text…", "Del eller lagre teksten…")) { core.send("export"); sharing = true }.buttonStyle(plain).disabled(s.paragraphs.isEmpty).opacity(s.paragraphs.isEmpty ? 0.5 : 1)
                Button(look.t("Clear everything…", "Slett alt…")) { clearing = true }.buttonStyle(plain)
            }
            .font(.system(size: 19)).padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .padding(.top, 1) // kept clear of the clock
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(p.text).tint(p.accent).background(p.bg).preferredColorScheme(look.scheme)
        .onChange(of: look.sentences) { _, n in core.send("sentences \(n)") }
        .onChange(of: look.hold) { _, n in core.send("wait \(n)") }
        .onChange(of: look.englishOnly) { _, on in core.send("english \(on ? 1 : 0)") }
        .onChange(of: look.translation) { _, t in core.send("translation " + t) }
        .onChange(of: look.bibel) { _, t in core.send("translation " + t) }
        // The core has written the transcript out: hand it over.
        .onChange(of: s.exported) { if sharing { sharing = false; share() } }
        .alert(look.t("Clear all the text? It is gone unless you saved it.", "Slette all tekst? Den er borte hvis du ikke har lagret den."), isPresented: $clearing) {
            Button(look.t("Clear", "Slett"), role: .destructive) { core.send("clear"); dismiss() }
            Button(look.t("Keep", "Behold"), role: .cancel) {}
        }
        .alert(look.t("\(Look.languages[wanted] == "Norsk" ? "Norwegian" : "English") speech needs one more file: \(String(models.megabytes(wanted)))\u{a0}MB, best over Wi-Fi.", "\(wanted == "no" ? "Norsk" : "Engelsk") tale trenger én fil til: \(String(models.megabytes(wanted)))\u{a0}MB, helst over Wi-Fi."), isPresented: Binding { !wanted.isEmpty } set: { if !$0 { wanted = "" } }, presenting: wanted) { l in
            Button(look.t("Download", "Last ned")) { Task { await models.fetch(l); if models.ready.contains(l) { look.spoken = l } } }
            Button(look.t("Not now", "Ikke nå"), role: .cancel) {}
        }
        .alert(note, isPresented: Binding { !note.isEmpty } set: { if !$0 { note = "" } }) { Button("OK") {} }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText]) { result in
            do { try add(result.get()) } catch { note = look.t("That did not work: ", "Det gikk ikke: ") + error.localizedDescription }
        }
    }

    private var plain: Big { Big(fill: look.palette.bg, ink: look.palette.text, line: look.palette.line) }
    private func choice(_ name: String, _ chosen: Bool, _ press: @escaping () -> Void) -> some View {
        Button(name, action: press).buttonStyle(chosen ? Big(fill: look.palette.accent, ink: look.palette.bg, bold: true) : plain).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private func heading(_ s: String) -> some View {
        Text(s).font(.system(size: 18, weight: .bold)).foregroundStyle(look.palette.quiet).padding(.top, 16).accessibilityAddTraits(.isHeader)
    }

    private func showPanel() { look.verses = .panel; look.panelOpen = true }

    private func search() {
        let what = find.trimmingCharacters(in: .whitespaces)
        if what.isEmpty { return }
        showPanel()
        core.send("find " + what)
        dismiss()
    }

    private func share() {
        let day = Date.now.formatted(.iso8601.year().month().day())
        let file = FileManager.default.temporaryDirectory.appending(path: "Church \(day).txt")
        do {
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.copyItem(at: Core.transcript, to: file)
        } catch { note = look.t("The text could not be saved: ", "Teksten kunne ikke lagres: ") + error.localizedDescription; return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene, var top = scene.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(sheet, animated: true)
    }

    /// The core knows a translation by its file name: NKJV.txt.
    private func add(_ from: URL) throws {
        let name = from.deletingPathExtension().lastPathComponent.uppercased()
        let norwegian = ["BIBEL2011", "NB88", "BGO", "BIBEL1978", "BIBEL1985"]
        guard norwegian.contains(name) || ["NKJV", "NIV", "ESV", "NLT", "NASB", "CSB", "AMP"].contains(name) else {
            note = look.t("Name the file after its translation, such as NKJV.txt. It can be NKJV, NIV, ESV, NLT, NASB, CSB or AMP, or BIBEL2011, NB88, BGO, BIBEL1978 or BIBEL1985 in Norwegian.", "Gi filen navn etter oversettelsen, som BIBEL2011.txt. Den kan være BIBEL2011, NB88, BGO, BIBEL1978 eller BIBEL1985, eller NKJV, NIV, ESV, NLT, NASB, CSB eller AMP på engelsk.")
            return
        }
        let allowed = from.startAccessingSecurityScopedResource()
        defer { if allowed { from.stopAccessingSecurityScopedResource() } }
        try Data(contentsOf: from).write(to: Core.files.appending(path: "bibles/\(name).txt"), options: .atomic)
        core.send("reload")
        if norwegian.contains(name) { look.bibel = name } else { look.translation = name }
        core.send("translation " + name)
    }
}
