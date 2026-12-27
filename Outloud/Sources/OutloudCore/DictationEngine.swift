import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct DictationConfig: Sendable {
    public var speech: SpeechService
    public var speechKey: String
    /// ISO 639-1 code, or empty to detect it.
    public var language: String
    /// Names and terms to spell right, separated by commas or line breaks.
    public var vocabulary: String
    public var cleanupEnabled: Bool
    public var model: CleanupModel
    public var cleanupKey: String
    public var instructions: String
    public var style = WritingStyle.standard
    public var shortcuts: [VoiceShortcut] = []

    public init(speech: SpeechService, speechKey: String, language: String, vocabulary: String, cleanupEnabled: Bool,
                model: CleanupModel, cleanupKey: String, instructions: String) {
        self.speech = speech
        self.speechKey = speechKey
        self.language = language
        self.vocabulary = vocabulary
        self.cleanupEnabled = cleanupEnabled
        self.model = model
        self.cleanupKey = cleanupKey
        self.instructions = instructions
    }
}

public struct DictationResult: Sendable, Equatable {
    public var raw: String
    /// nil when cleanup was off, skipped or failed; the raw text is pasted then.
    public var cleaned: String?
    /// Why there is no cleaned version, if cleanup was wanted.
    public var cleanupProblem: String?
    public var speechSeconds: Double?
    public var cleanupSeconds: Double?
}

/// Audio in, text out.
public final class DictationEngine: Sendable {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        // Ephemeral: no transcripts or audio end up in an on-disk URL cache.
        session = URLSession(configuration: configuration)
    }

    /// Opens the TLS connections while the user is still talking, so the real requests
    /// don't pay for the handshakes. Sends no key and no user data.
    public func prewarm(_ config: DictationConfig) {
        var hosts: Set = [config.speech.host]
        if config.cleanupEnabled, !config.cleanupKey.isEmpty { hosts.insert(config.model.host) }
        for host in hosts {
            var request = URLRequest(url: host)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 10
            session.dataTask(with: request).resume()
        }
    }

    /// Throws only if transcription fails. A failed cleanup falls back to the raw text.
    public func process(clip: AudioClip, config: DictationConfig) async throws -> DictationResult {
        let start = Date()
        let raw = try await transcribe(clip, config: config)
        var result = DictationResult(raw: raw)
        let transcribed = Date()
        result.speechSeconds = transcribed.timeIntervalSince(start)

        if let text = VoiceShortcut.text(for: result.raw, in: config.shortcuts) {
            result.cleaned = text
            return result
        }
        guard !result.raw.isEmpty, config.cleanupEnabled else { return result }
        guard !config.cleanupKey.isEmpty else {
            result.cleanupProblem = "No \(config.model.name) API key"
            return result
        }
        do {
            result.cleaned = try await clean(result.raw, config: config)
        } catch {
            result.cleanupProblem = error.localizedDescription
        }
        result.cleanupSeconds = Date().timeIntervalSince(transcribed)
        return result
    }

    /// Changes `selection` the way the recording asks. `raw` in the result is the spoken command.
    public func edit(_ selection: String, clip: AudioClip, config: DictationConfig) async throws -> DictationResult {
        let start = Date()
        var result = DictationResult(raw: try await transcribe(clip, config: config))
        let transcribed = Date()
        result.speechSeconds = transcribed.timeIntervalSince(start)
        guard !result.raw.isEmpty else { return result }
        let answer = try await ask(Prompt.edit(command: result.raw, text: selection), instructions: editInstructions, config: config)
        result.cleaned = Spacing.match(try Prompt.unwrap(answer, tag: "text"), to: selection)
        result.cleanupSeconds = Date().timeIntervalSince(transcribed)
        return result
    }

    private func transcribe(_ clip: AudioClip, config: DictationConfig) async throws -> String {
        try await firstAvailable(config.speech.modelIDs) { modelID in
            let request = config.speech.request(clip: clip, modelID: modelID, config: config)
            let (data, status) = try await send(request, service: config.speech.name, session: self.session)
            return try config.speech.parse(data, status: status)
        }
    }

    private func ask(_ prompt: String, instructions: String, config: DictationConfig) async throws -> String {
        try await firstAvailable(config.model.modelIDs) { modelID in
            let request = try config.model.request(
                prompt: prompt, modelID: modelID, instructions: instructions, apiKey: config.cleanupKey)
            let (data, status) = try await send(request, service: config.model.name, session: self.session)
            return try config.model.parse(data, status: status)
        }
    }

    /// Moves on to the next model only if this one is over its limit or down.
    private func firstAvailable(_ modelIDs: [String], attempt: (String) async throws -> String) async throws -> String {
        for modelID in modelIDs.dropLast() {
            do {
                return try await attempt(modelID)
            } catch ServiceError.http(_, let status, _) where status == 429 || status >= 500 {
                continue
            }
        }
        return try await attempt(modelIDs[modelIDs.count - 1])
    }

    private func clean(_ raw: String, config: DictationConfig) async throws -> String {
        let answer = try await ask(Prompt.cleanup(raw, style: config.style), instructions: config.instructions, config: config)
        let cleaned = try Prompt.unwrap(answer, tag: "transcript")
        // Cleanup never makes text much longer. If it did, the model answered the dictation
        // instead of cleaning it. Custom instructions may legitimately expand, so leave those be.
        if config.instructions == defaultCleanupInstructions, cleaned.count > raw.count * 3 / 2 + 40 {
            throw ServiceError.badResponse(service: config.model.name, message: "rewrote the text instead of cleaning it")
        }
        return cleaned
    }
}
