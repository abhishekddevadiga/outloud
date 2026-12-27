import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum SpeechService: String, CaseIterable, Identifiable, Sendable {
    case groq, elevenLabs

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .groq: return "Groq Whisper (free, fast)"
        case .elevenLabs: return "ElevenLabs Scribe v2"
        }
    }

    var name: String { self == .groq ? Groq.service : ElevenLabs.service }
    var host: URL { self == .groq ? Groq.host : ElevenLabs.host }

    /// Best first. Groq counts free usage per model, so the second one still works when the first runs out.
    var modelIDs: [String] {
        self == .groq ? ["whisper-large-v3-turbo", "whisper-large-v3"] : ["scribe_v2"]
    }

    func request(clip: AudioClip, modelID: String, config: DictationConfig) -> URLRequest {
        self == .groq
            ? Groq.speechRequest(clip: clip, modelID: modelID, language: config.language, vocabulary: config.vocabulary, apiKey: config.speechKey)
            : ElevenLabs.request(clip: clip, modelID: modelID, language: config.language, apiKey: config.speechKey)
    }

    func parse(_ data: Data, status: Int) throws -> String {
        try self == .groq ? Groq.parseSpeech(data, status: status) : ElevenLabs.parse(data, status: status)
    }
}

/// A recording as an ordinary audio file.
public struct AudioClip: Sendable {
    public var data: Data
    var filename: String
    var contentType: String

    public static func m4a(_ data: Data) -> AudioClip {
        AudioClip(data: data, filename: "audio.m4a", contentType: "audio/mp4")
    }

    /// Wraps 16-bit mono samples in a WAV header.
    public static func wav(pcm: Data, sampleRate: Int) -> AudioClip {
        var wav = Data()
        func add(_ tag: String) { wav.append(Data(tag.utf8)) }
        func add(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        func add(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + pcm.count)); add("WAVE")
        add("fmt "); add(UInt32(16))
        add(UInt16(1)); add(UInt16(1)) // PCM, one channel
        add(UInt32(sampleRate)); add(UInt32(sampleRate * 2)) // samples and bytes per second
        add(UInt16(2)); add(UInt16(16)) // bytes per frame, bits per sample
        add("data"); add(UInt32(pcm.count))
        wav.append(pcm)
        return AudioClip(data: wav, filename: "audio.wav", contentType: "audio/wav")
    }
}

func newBoundary() -> String { "outloud-\(UUID().uuidString)" }

extension URLRequest {
    mutating func setMultipartBody(clip: AudioClip, boundary: String, fields: [(String, String)]) {
        var body = Data(capacity: clip.data.count + 1024)
        for (name, value) in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(clip.filename)\"\r\nContent-Type: \(clip.contentType)\r\n\r\n".utf8))
        body.append(clip.data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        httpBody = body
    }
}
