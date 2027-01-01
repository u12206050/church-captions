import AVFoundation
import Observation

/// Listens. With the "audio" background mode, iOS lets this go on while another app is in front or
/// the screen is locked, for as long as the recording runs.
@MainActor @Observable
final class Microphone {
    private(set) var on = false
    private(set) var trouble = ""
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var watching: [NSObjectProtocol] = []

    /// False when the user has not allowed the microphone.
    func start(_ core: Core) async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        guard !on else { return true }
        on = true
        core.send("start")
        watch()
        open()
        return true
    }

    func stop(_ core: Core) {
        on = false
        core.send("stop")
        close()
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        trouble = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func close() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func open() {
        close()
        do {
            let session = AVAudioSession.sharedInstance()
            // "Measurement" leaves out the processing meant for phone calls, which takes a voice at
            // the far end of a hall for noise. Mixing lets other apps make sound without ending this.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .allowBluetoothHFP, .defaultToSpeaker])
            try session.setActive(true)
            let engine = AVAudioEngine()
            let from = engine.inputNode.outputFormat(forBus: 0)
            guard from.sampleRate > 0, let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: from, to: to) else { throw NSError(domain: "microphone", code: 1) }
            Self.listen(engine.inputNode, from, converter, to)
            engine.prepare()
            try engine.start()
            self.engine = engine
            trouble = ""
        } catch {
            trouble = Look.t("The microphone is not available. Trying again…", "Mikrofonen er ikke tilgjengelig. Prøver igjen…")
            Task { try? await Task.sleep(for: .seconds(1)); if on && engine == nil { open() } }
        }
    }

    /// Apart from the main thread, which the sound must never wait for.
    private nonisolated static func listen(_ input: AVAudioInputNode, _ from: AVAudioFormat, _ converter: AVAudioConverter, _ to: AVAudioFormat) {
        input.installTap(onBus: 0, bufferSize: 2048, format: from) { sound, _ in take(sound, converter, to) }
    }

    /// On the sound thread: 16 kHz, one channel, over to the core.
    private nonisolated static func take(_ sound: AVAudioPCMBuffer, _ converter: AVAudioConverter, _ to: AVAudioFormat) {
        let room = AVAudioFrameCount(Double(sound.frameLength) * to.sampleRate / sound.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : sound
        }
        if let samples = out.floatChannelData?[0], out.frameLength > 0 { cp_sound(samples, Int(out.frameLength)) }
    }

    /// A call takes the microphone away, and a headset coming or going changes it.
    private func watch() {
        let center = NotificationCenter.default
        watching.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated {
                guard let self, self.on else { return }
                if began { self.close(); self.trouble = Look.t("Another app is using the microphone. Listening goes on when it is free.", "En annen app bruker mikrofonen. Appen lytter videre når den er ledig.") } else { self.open() }
            }
        })
        watching.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.on, self.engine != nil { self.open() } }
        })
        watching.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.on { self.open() } }
        })
    }
}
