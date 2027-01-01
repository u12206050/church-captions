import SwiftUI

@main
struct ChurchCaptionsApp: App {
    @State private var core = Core()
    @State private var models = Models()
    @State private var look = Look()
    @State private var microphone = Microphone()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group { if ready { MainView() } else { Welcome() } }.translating(look, core)
                .environment(core).environment(models).environment(look).environment(microphone)
                .preferredColorScheme(look.scheme)
                .task(id: ready) { if ready { begin() } }
                .onChange(of: look.spoken) { _, l in Translator.shared.reset(); core.send("spoken " + l) }
                .onChange(of: look.shown) { _, l in Translator.shared.reset(); core.send("shown " + l) }
                #if targetEnvironment(simulator)
                // For testing: a sound file in place of the microphone.
                .onChange(of: core.screen.status) { was, now in
                    if was == "loading", now == "ready", let file = ProcessInfo.processInfo.environment["CC_PLAY"] { core.send("play " + file) }
                }
                #endif
        }
        // Nobody reads along while another app is in front: listening goes on, without redrawing
        // every word.
        .onChange(of: phase) { _, now in core.shown(now != .background) }
        .onChange(of: microphone.on && look.keepOn, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
    }

    private var ready: Bool { models.ready.contains(look.spoken) }

    private func begin() {
        core.start(spoken: look.spoken, shown: look.shown)
        core.send("translation " + look.translation)
        core.send("translation " + look.bibel)
        core.send("sentences \(look.sentences)")
        core.send("english \(look.englishOnly ? 1 : 0)")
        core.send("wait \(look.hold)")
    }
}

/// The first time: fetching the speech files.
struct Welcome: View {
    @Environment(Models.self) private var models
    @Environment(Look.self) private var look

    var body: some View {
        @Bindable var look = look
        let p = look.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Church Captions").font(.system(size: 32, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(look.t("Writes down what is said, and shows the Bible verses being read.", "Skriver ned det som blir sagt, og viser bibelversene som blir lest."))
                // Both can be changed later, under Menu.
                Languages(name: look.t("Language spoken", "Språket som snakkes"), chosen: look.spoken) { look.spoken = $0 }.disabled(models.busy)
                Languages(name: look.t("Language shown", "Språket som vises"), chosen: look.shown) { look.shown = $0 }
                Text(look.t("It needs its speech files once: \(String(models.megabytes(look.spoken)))\u{a0}MB, best over Wi-Fi. After that it works without the internet, and nothing it hears leaves this device.", "Den trenger talefilene sine én gang: \(String(models.megabytes(look.spoken)))\u{a0}MB, helst over Wi-Fi. Etter det virker den uten internett, og ingenting den hører forlater denne enheten."))
                Button(models.stopped ? look.t("Try again", "Prøv igjen") : look.t("Download", "Last ned")) { Task { await models.fetch(look.spoken) } }
                    .buttonStyle(Big(fill: p.go, ink: p.onGo, bold: true)).disabled(models.busy).opacity(models.busy ? 0.5 : 1)
                Text(models.note)
            }
            .font(.system(size: 20)).padding(24).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        .foregroundStyle(p.text).background(p.bg)
        .onChange(of: models.busy) { _, busy in UIApplication.shared.isIdleTimerDisabled = busy }
    }
}

/// Two large buttons to choose a language with.
struct Languages: View {
    let name: String
    let chosen: String
    let choose: (String) -> Void
    @Environment(Look.self) private var look
    var body: some View {
        let p = look.palette
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 18)).foregroundStyle(p.quiet)
            HStack(spacing: 6) {
                ForEach(["en", "no"], id: \.self) { l in
                    Button(Look.languages[l]!) { choose(l) }
                        .buttonStyle(chosen == l ? Big(fill: p.accent, ink: p.bg, bold: true) : Big(fill: p.bg, ink: p.text, line: p.line))
                        .accessibilityLabel("\(name): \(Look.languages[l]!)").accessibilityAddTraits(chosen == l ? .isSelected : [])
                }
            }
        }
    }
}
