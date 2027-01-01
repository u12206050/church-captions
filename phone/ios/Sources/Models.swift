import CryptoKit
import Foundation
import Observation

/// The speech files, fetched once, and those for a language only when it is spoken. An interrupted download carries on where it stopped.
@MainActor @Observable
final class Models {
    private struct Item { let name, path, sha256: String; let size: Int64; var language = "" }
    private nonisolated static let items = [
        Item(name: "silero-vad-v6.2-F32.gguf", path: "handy-computer/silero-vad-v6.2-gguf/resolve/a9b2d61c20ae4ddf3644edb34969e8185a485448/",
             sha256: "0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6", size: 1_241_056),
        Item(name: "Nemotron-3-Diarization-Q8_0.gguf", path: "handy-computer/Nemotron-3-Diarization-gguf/resolve/dfb4385f5adcd8a108821404b787dbf3835b4590/",
             sha256: "8bb6dbb3de10c94f2b413e83e0219f6a7c4a86e3a9be3074e2b46e17b9770028", size: 108_664_384),
        Item(name: "cohere-transcribe-2.0-nano-Q8_0.gguf", path: "handy-computer/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/",
             sha256: "2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89", size: 527_797_280, language: "en"),
        Item(name: "pianissimo-no-Q4_K_M.gguf", path: "KlangAI/pianissimo-no-gguf/resolve/5ed9d63ae367a4e9d8e0136452d63882c1bbecf8/",
             sha256: "108cfbfc3f4b5b716f965f0e396e0ab9e9d9bc93b23f5c1f2a4f4cf90c933fb4", size: 489_124_576, language: "no"),
    ]
    nonisolated static let folder = Core.files.appending(path: "models")

    /// The languages that can be listened to.
    private(set) var ready = Models.here()
    private(set) var busy = false
    private(set) var note = ""
    private(set) var stopped = false
    private var total: Int64 = 0

    private static func has(_ i: Item) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: i.name).path) }
    private static func needed(_ language: String) -> [Item] { items.filter { $0.language.isEmpty || $0.language == language } }
    /// What is still to be fetched to listen to a language.
    func megabytes(_ language: String) -> Int64 { busy ? total : Self.needed(language).filter { !Self.has($0) }.map(\.size).reduce(0, +) / 1_000_000 }

    /// Files get their final name only after they have been checked.
    private static func here() -> Set<String> { Set(["en", "no"].filter { needed($0).allSatisfy(has) }) }

    init() { try? Self.prepare() }

    /// The folder for the files, left out of the device's backup: they can be fetched again.
    private static func prepare() throws {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    func fetch(_ language: String) async {
        guard !busy else { return }
        total = megabytes(language)
        busy = true
        stopped = false
        note = Look.t("Starting…", "Starter…")
        defer { busy = false }
        do {
            let folder = Self.folder
            try Self.prepare()
            let items = Self.needed(language).filter { !Self.has($0) }
            var missing = items.map(\.size).reduce(50 << 20, +) - (try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? .max / 2)
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]) where file.pathExtension == "part" { missing -= Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
            if missing > 0 { throw Failed(errorDescription: Look.t("This device is too full. Free up \(missing / 1_000_000 + 1) MB first.", "Enheten er for full. Frigjør \(missing / 1_000_000 + 1) MB først.")) }
            var before: Int64 = 0
            for item in items {
                let earlier = before
                try await Self.get(item) { done in
                    let all = earlier + done
                    Task { @MainActor in self.note = done >= item.size ? Look.t("Checking…", "Kontrollerer…") : Look.t("\(all / 1_000_000) of \(self.total) MB. Please keep this open.", "\(all / 1_000_000) av \(self.total) MB. La appen være åpen.") }
                }
                before += item.size
            }
            note = ""
            ready = Self.here()
        } catch { stopped = true; note = Look.t("The download stopped. What has arrived is kept.", "Nedlastingen stoppet. Det som har kommet er tatt vare på.") + "\n\n\(error.localizedDescription)" }
    }

    private struct Failed: LocalizedError { let errorDescription: String? }

    private nonisolated static func get(_ item: Item, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let file = folder.appending(path: item.name), part = folder.appending(path: item.name + ".part")
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) { return }
        if !fm.fileExists(atPath: part.path) { fm.createFile(atPath: part.path, contents: nil) }
        let out = try FileHandle(forWritingTo: part)
        defer { try? out.close() }
        var have = Int64(try out.seekToEnd())
        if have < item.size {
            var ask = URLRequest(url: URL(string: "https://huggingface.co/" + item.path + item.name)!)
            ask.timeoutInterval = 30
            if have > 0 { ask.setValue("bytes=\(have)-", forHTTPHeaderField: "Range") }
            let pieces = Pieces()
            let session = URLSession(configuration: .ephemeral, delegate: pieces, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            for try await piece in pieces.stream(session.dataTask(with: ask)) {
                switch piece {
                case .code(let code):
                    guard code == 200 || code == 206 else { throw Failed(errorDescription: Look.t("The download site answered with error \(code).", "Nedlastingssiden svarte med feil \(code).")) }
                    if code == 200 { try out.truncate(atOffset: 0); have = 0 }
                case .data(let data):
                    try out.write(contentsOf: data)
                    have += Int64(data.count)
                    progress(have)
                }
            }
        }
        var hash = SHA256()
        let check = try FileHandle(forReadingFrom: part)
        while let data = try check.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == item.sha256 else {
            try? fm.removeItem(at: part)
            throw Failed(errorDescription: Look.t("A file arrived damaged. Please try again.", "En fil ble skadet på veien. Prøv igjen."))
        }
        try fm.moveItem(at: part, to: file)
    }

    /// Data as it arrives, in the pieces the network gives.
    private final class Pieces: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        enum Piece { case code(Int), data(Data) }
        private var to: AsyncThrowingStream<Piece, Error>.Continuation?
        func stream(_ task: URLSessionDataTask) -> AsyncThrowingStream<Piece, Error> {
            AsyncThrowingStream { c in to = c; c.onTermination = { _ in task.cancel() }; task.resume() }
        }
        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse) async -> URLSession.ResponseDisposition {
            to?.yield(.code((r as? HTTPURLResponse)?.statusCode ?? 0)); return .allow
        }
        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { to?.yield(.data(data)) }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { to?.finish(throwing: error) }
    }
}
