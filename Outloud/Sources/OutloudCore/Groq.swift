import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Groq serves both steps with one free key: Whisper for speech, GPT-OSS for cleanup.
public enum Groq {
    static let service = "Groq"
    static let host = URL(string: "https://api.groq.com")!

    // MARK: Speech

    static func speechRequest(clip: AudioClip, modelID: String, language: String, vocabulary: String,
                              apiKey: String, boundary: String = newBoundary()) -> URLRequest {
        var request = request(path: "audio/transcriptions", apiKey: apiKey)
        request.timeoutInterval = 60
        var fields = [
            ("model", modelID),
            ("response_format", "verbose_json"), // includes the per-segment confidence used below
            ("temperature", "0"),
        ]
        // Naming the language skips detection, which Groq says helps both speed and accuracy.
        if !language.isEmpty { fields.append(("language", language)) }
        // Whisper copies spellings it sees in the prompt. It reads only about 224 tokens of it.
        let words = vocabulary.split(whereSeparator: { $0.isNewline || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !words.isEmpty { fields.append(("prompt", "Glossary: " + String(words.joined(separator: ", ").prefix(700)) + ".")) }
        request.setMultipartBody(clip: clip, boundary: boundary, fields: fields)
        return request
    }

    static func parseSpeech(_ data: Data, status: Int) throws -> String {
        try check(data, status: status)
        struct Segment: Decodable { let text: String; let no_speech_prob: Double?; let avg_logprob: Double? }
        struct Response: Decodable { let text: String; let segments: [Segment]? }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ServiceError.badResponse(service: service, message: "unexpected response")
        }
        // Whisper invents text for silence. This is its own rule for spotting that…
        let isSilence = { (s: Segment) in (s.no_speech_prob ?? 0) > 0.6 && (s.avg_logprob ?? 0) < -1 }
        var text = response.text
        if let segments = response.segments, segments.contains(where: isSilence) {
            text = segments.filter { !isSilence($0) }.map(\.text).joined()
        }
        // …but its favourite inventions slip through, so ask for less doubt when that's all it heard.
        let bare = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if inventedPhrases.contains(bare), let segments = response.segments, !segments.isEmpty,
           segments.allSatisfy({ ($0.no_speech_prob ?? 0) > 0.1 }) {
            return ""
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let inventedPhrases: Set = [
        "thank you", "thank you very much", "thank you so much", "thank you for watching", "thanks for watching",
        "please subscribe", "like and subscribe", "you", "subtitles by the amara.org community",
    ]

    // MARK: Cleanup

    static func cleanupRequest(text: String, instructions: String, model: String, apiKey: String) throws -> URLRequest {
        struct Message: Encodable { let role, content: String }
        struct Body: Encodable { let model: String; let messages: [Message]; let reasoning_effort: String }
        var request = request(path: "chat/completions", apiKey: apiKey)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(
            model: model,
            messages: [Message(role: "system", content: instructions), Message(role: "user", content: text)],
            // The least thinking each model allows.
            reasoning_effort: model.hasPrefix("qwen/") ? "none" : "low"))
        return request
    }

    static func parseCleanup(_ data: Data, status: Int) throws -> String {
        try check(data, status: status)
        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
                let finish_reason: String?
            }
            let choices: [Choice]
        }
        guard let choice = (try? JSONDecoder().decode(Response.self, from: data))?.choices.first else {
            throw ServiceError.badResponse(service: service, message: "unexpected response")
        }
        guard choice.finish_reason == "stop" else {
            throw ServiceError.badResponse(service: service, message: "stopped early (\(choice.finish_reason ?? "unknown"))")
        }
        let text = (choice.message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ServiceError.badResponse(service: service, message: "empty answer") }
        return text
    }

    // MARK: Shared

    private static func request(path: String, apiKey: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(host.absoluteString)/openai/v1/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func check(_ data: Data, status: Int) throws {
        guard !(200..<300).contains(status) else { return }
        if status == 401 { throw ServiceError.badKey(service: service) }
        let error = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any]
        throw ServiceError.http(service: service, status: status, message: error?["message"] as? String ?? "")
    }
}
