import AVFoundation
import OutloudCore
import Speech

/// Shows words while they're being spoken, using the recogniser built into macOS, on this Mac only.
/// It's a quick preview: what gets pasted comes from the more accurate speech service.
@MainActor
final class LiveCaptions {
    var onText: ((String) -> Void)?
    var onProblem: ((String) -> Void)?
    /// Takes the recorder's audio.
    let feed = AudioFeed()

    private var recognizer: SFSpeechRecognizer?
    private var recognizerLanguage: String?
    private var words: [String] = []
    private var task: SFSpeechRecognitionTask?
    private var transcript = LiveTranscript()
    private var began = Date()
    /// Tells results of the current task from late ones.
    private var run = 0

    /// Asks for permission if that hasn't happened yet, and gets the recogniser ready.
    func prepare(language: String) {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined: Self.requestAccess()
        case .authorized: pickRecognizer(language)
        default: break
        }
    }

    func start(language: String, vocabulary: String) {
        stop()
        prepare(language: language)
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        guard recognizer != nil else {
            onProblem?("Live words aren't available in this language")
            return
        }
        words = vocabulary.split { $0.isNewline || $0 == "," }.map { $0.trimmingCharacters(in: .whitespaces) }
        transcript = LiveTranscript()
        listen()
    }

    func stop() {
        run += 1
        feed.send(to: nil)
        task?.cancel()
        task = nil
    }

    private func listen() {
        run += 1
        let run = run
        began = Date()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.contextualStrings = words
        feed.send(to: request)
        task = recognizer?.recognitionTask(with: request, resultHandler: Self.handler { [weak self] result in
            guard let self, self.run == run else { return }
            self.handle(result)
        })
    }

    private func handle(_ result: Result) {
        if let text = result.text {
            transcript.update(text, endsUtterance: result.endsUtterance)
            onText?(transcript.recent)
        }
        guard result.isOver else { return }
        // It gives up after a long silence or a long talk. Carry on, unless it can't even start.
        let ranBriefly = Date().timeIntervalSince(began) < 1
        stop()
        if result.dictationIsOff {
            onProblem?("For live words, turn on Dictation in Keyboard settings")
        } else if !ranBriefly {
            transcript.finishPart()
            listen()
        }
    }

    /// The recogniser for the user's own variety of the language (Indian English, …) if it works offline.
    private func pickRecognizer(_ language: String) {
        guard recognizerLanguage != language else { return }
        recognizerLanguage = language
        let current = Locale.current
        let code = language.isEmpty ? current.language.languageCode?.identifier ?? "en" : language
        let locales = [current] + Locale.preferredLanguages.map { Locale(identifier: $0) } + [Locale(identifier: "\(code)-US")]
            + SFSpeechRecognizer.supportedLocales().sorted { $0.identifier < $1.identifier }
        recognizer = locales.lazy
            .filter { $0.language.languageCode?.identifier == code }
            .compactMap { SFSpeechRecognizer(locale: $0) }
            .first { $0.supportsOnDeviceRecognition }
    }

    // The recogniser calls back on threads of its own, so these two stay off the main actor.

    private nonisolated static func requestAccess() {
        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    private struct Result: Sendable {
        var text: String?
        var endsUtterance = false
        var isOver = false
        var dictationIsOff = false
    }

    private nonisolated static func handler(
        _ deliver: @escaping @MainActor @Sendable (Result) -> Void
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { recognized, error in
            var result = Result()
            if let recognized {
                result.text = recognized.bestTranscription.formattedString
                result.endsUtterance = recognized.speechRecognitionMetadata != nil
                result.isOver = recognized.isFinal
            }
            if let error = error as NSError? {
                result.isOver = true
                result.dictationIsOff = error.domain == "kLSRErrorDomain" && error.code == 201
            }
            let final = result
            DispatchQueue.main.async { MainActor.assumeIsolated { deliver(final) } }
        }
    }
}

/// Passes audio to the recogniser on its own queue, as a copy, so it can never hold up the recording.
final class AudioFeed: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Outloud live captions", qos: .userInitiated)
    private let format = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: Double(Recorder.sampleRate), channels: 1, interleaved: true)!
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func send(to request: SFSpeechAudioBufferRecognitionRequest?) {
        queue.async {
            self.request?.endAudio()
            self.request = request
        }
    }

    func append(_ pcm: Data) {
        queue.async {
            let frames = pcm.count / 2
            guard let request = self.request, frames > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: self.format, frameCapacity: AVAudioFrameCount(frames)),
                  let samples = buffer.int16ChannelData?[0] else { return }
            buffer.frameLength = AVAudioFrameCount(frames)
            _ = pcm.withUnsafeBytes { memcpy(samples, $0.baseAddress!, frames * 2) }
            request.append(buffer)
        }
    }
}
