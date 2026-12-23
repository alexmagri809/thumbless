import Foundation
import WhisperKit

/// On-device Whisper. Free, offline, no usage limit.
actor LocalWhisper {
    private var kit: WhisperKit?
    private var loadedName: String?
    private var loading: (name: String, task: Task<Void, Error>)?

    var isReady: Bool { kit != nil }

    /// WhisperKit's own pick is "base" on every iPhone, which is weak on accents, slang and product names.
    /// The large model needs an A15 or newer and 6 GB of memory.
    static let accurate: String = {
        if phoneGeneration >= 14, ProcessInfo.processInfo.physicalMemory > 5_000_000_000 {
            return "openai_whisper-large-v3-v20240930_626MB"
        }
        return phoneGeneration >= 13 ? "openai_whisper-small.en" : "openai_whisper-base.en"
    }()

    /// Small and quick, for the words shown while you talk. The main model then corrects them.
    static let preview = phoneGeneration < 13 ? "openai_whisper-tiny.en" : "openai_whisper-base.en"

    /// 18 for "iPhone18,2". Zero on the simulator's Mac hardware.
    private static var phoneGeneration: Int {
        let name = WhisperKit.deviceName()
        return name.hasPrefix("iPhone") ? Int(name.dropFirst(6).prefix { $0.isNumber }) ?? 0 : 0
    }

    static var isDownloaded: Bool { cachedFolder(accurate) != nil }

    /// Downloads (once) and loads the model. `progress` reports download progress, then 1 while loading.
    func prepare(_ name: String, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        while let current = loading {   // never load twice at once
            if current.name == name { return try await current.task.value }
            _ = try? await current.task.value
        }
        if kit != nil, loadedName == name { return }
        let task = Task { try await self.load(name, progress: progress) }
        loading = (name, task)
        defer { loading = nil }
        try await task.value
    }

    private func load(_ name: String, progress: (@Sendable (Double) -> Void)?) async throws {
        kit = nil
        let folder = try await modelFolder(name, progress: progress)
        progress?(1)
        let config = WhisperKitConfig(model: name)
        config.modelFolder = folder.path
        // GPU is off-limits in the background, so keep everything on CPU and the Neural Engine.
        config.computeOptions = ModelComputeOptions(melCompute: .cpuOnly,
                                                    audioEncoderCompute: .cpuAndNeuralEngine,
                                                    textDecoderCompute: .cpuAndNeuralEngine,
                                                    prefillCompute: .cpuOnly)
        config.verbose = false
        config.prewarm = true
        config.load = true
        config.download = false
        kit = try await WhisperKit(config)
        loadedName = name
    }

    func transcribe(_ audio: [Float], prompt: String) async throws -> String {
        guard let kit else { throw ThumblessError("The voice model isn't loaded yet") }
        var options = DecodingOptions()
        options.language = "en"
        options.temperature = 0
        options.usePrefillPrompt = true
        options.skipSpecialTokens = true
        options.withoutTimestamps = true
        options.chunkingStrategy = .vad
        if !prompt.isEmpty, let tokenizer = kit.tokenizer {
            // WhisperKit allows 224 tokens for the prompt and the text together. 90 leaves room for the
            // fastest talkers, since LiveTranscript never sends much more than 18 seconds at once.
            options.promptTokens = tokenizer.encode(text: " " + prompt)
                .filter { $0 < tokenizer.specialTokens.specialTokenBegin }.suffix(90)
            options.firstTokenLogProbThreshold = nil   // with a prompt, WhisperKit tests the wrong token
        }
        var text = try await kit.transcribe(audioArray: audio, decodeOptions: options).map(\.text).joined(separator: " ")
        // WhisperKit can stop inside the prompt and return nothing (argmax-oss-swift issue 372), which would lose
        // everything said, so ask once more without it.
        if options.promptTokens != nil, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            options.promptTokens = nil
            text = try await kit.transcribe(audioArray: audio, decodeOptions: options).map(\.text).joined(separator: " ")
        }
        return text
    }

    /// Cached so a loaded model works offline. Stored relative to the app home, which moves on updates.
    private static func cachedFolder(_ name: String) -> URL? {
        guard let rel = UserDefaults.standard.string(forKey: "modelFolder." + name) else { return nil }
        let path = NSHomeDirectory() + rel
        return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    private func modelFolder(_ name: String, progress: (@Sendable (Double) -> Void)?) async throws -> URL {
        if let cached = Self.cachedFolder(name) { return cached }
        let url = try await WhisperKit.download(variant: name, progressCallback: { p in
            progress?(min(p.fractionCompleted, 0.99))
        })
        let home = NSHomeDirectory()
        if url.path.hasPrefix(home) {
            UserDefaults.standard.set(String(url.path.dropFirst(home.count)), forKey: "modelFolder." + name)
        }
        return url
    }
}
