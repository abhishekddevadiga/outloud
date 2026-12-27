import AVFoundation
import OutloudCore

/// Shrinks a recording to roughly an eighth before upload. Far from the server, upload time
/// is a large part of the wait; encoding takes only milliseconds.
enum AudioEncoder {
    static func clip(pcm: Data, sampleRate: Int) -> AudioClip {
        if let data = try? m4a(pcm: pcm, sampleRate: sampleRate) { return .m4a(data) }
        return .wav(pcm: pcm, sampleRate: sampleRate)
    }

    private struct EncodingFailed: Error {}

    private static func m4a(pcm: Data, sampleRate: Int) throws -> Data {
        let frames = pcm.count / 2
        guard frames > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.int16ChannelData?[0]
        else { throw EncodingFailed() }
        buffer.frameLength = AVAudioFrameCount(frames)
        _ = pcm.withUnsafeBytes { memcpy(samples, $0.baseAddress!, frames * 2) }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try autoreleasepool { try write(buffer, to: url) }
        let data = try Data(contentsOf: url)
        // The index ("moov") is written last, when the file closes. Without it the file is unreadable.
        guard data.range(of: Data("moov".utf8)) != nil else { throw EncodingFailed() }
        return data
    }

    /// The file is finished when `file` goes out of scope here.
    private static func write(_ buffer: AVAudioPCMBuffer, to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: buffer.format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        try file.write(from: buffer)
    }
}
