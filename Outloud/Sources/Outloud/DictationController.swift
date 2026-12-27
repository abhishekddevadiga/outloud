import AppKit
import OSLog
import OutloudCore

/// Key down → record → transcribe → clean → paste.
@MainActor
final class DictationController {
    private let settings: AppSettings
    private let history: HistoryStore
    private let permissions: Permissions
    private let indicator: Indicator
    private let recorder = Recorder()
    private let engine = DictationEngine()
    private let paster = Paster()
    private let captions = LiveCaptions()
    private let log = Logger(subsystem: "com.outloud.app", category: "dictation")

    /// Asks the app to open a window, because dictation can't work until the user does something there.
    var onNeedsSetup: (() -> Void)?
    var onNeedsKey: (() -> Void)?

    private(set) var isRecording = false { didSet { onRecordingChange?(isRecording) } }
    var onRecordingChange: ((Bool) -> Void)?

    /// Audio whose transcription failed, kept in memory so the user needn't say it again.
    private(set) var failedAudio: Data?

    /// The newest job. Each job waits for the one before it, so text always lands in spoken order.
    private var lastJob: Task<Void, Never>?
    private var pendingJobs = 0
    private var toldAboutCaptions = false
    private var handsFreeLimit: Task<Void, Never>?

    init(settings: AppSettings, history: HistoryStore, permissions: Permissions, indicator: Indicator) {
        self.settings = settings
        self.history = history
        self.permissions = permissions
        self.indicator = indicator
        recorder.onLevel = { indicator.motion.level = $0 }
        recorder.onAudio = { [feed = captions.feed] in feed.append($0) }
        captions.onText = { indicator.caption = $0 }
        captions.onProblem = { [weak self] problem in
            // Once is enough: dictation itself works without live words.
            guard let self, !self.toldAboutCaptions else { return }
            self.toldAboutCaptions = true
            indicator.notice = problem
        }
    }

    func prepareMicrophone() {
        guard permissions.microphone else { return }
        recorder.prepare()
        if settings.liveWords { captions.prepare(language: settings.language) }
    }

    func handle(_ action: HoldToTalk.Action) {
        switch action {
        case .start: start()
        case .handsFree: goHandsFree()
        case .edit: if isRecording { indicator.mode = .edit }
        case .stop(let edit): stop(edit: edit)
        case .cancel: cancel()
        }
    }

    private func start() {
        guard permissions.microphone else { onNeedsSetup?(); return }
        guard !settings.speechKey.isEmpty else { onNeedsKey?(); return }
        isRecording = true
        recorder.start { [weak self] message in
            guard let self, self.isRecording else { return }
            self.isRecording = false
            self.captions.stop()
            self.indicator.show(.message(message))
        }
        indicator.show(.listening) // after the microphone, so drawing can't cost the first word
        engine.prewarm(settings.dictationConfig(for: nil))
        if settings.liveWords { captions.start(language: settings.language, vocabulary: settings.vocabulary) }
    }

    private func goHandsFree() {
        guard isRecording else { return }
        indicator.mode = .handsFree
        handsFreeLimit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(HoldToTalk.handsFreeLimit * 1_000_000_000))
            if !Task.isCancelled { self?.stop(edit: false) }
        }
    }

    private func cancel() {
        handsFreeLimit?.cancel()
        guard isRecording else { return }
        isRecording = false
        captions.stop()
        recorder.cancel()
        indicator.show(pendingJobs > 0 ? .working : .hidden)
    }

    private func stop(edit: Bool) {
        handsFreeLimit?.cancel()
        guard isRecording else { return }
        isRecording = false
        captions.stop()
        indicator.show(.working)
        enqueue(edit: edit) { [recorder] in await recorder.stop() }
    }

    func retryFailed() {
        guard let audio = failedAudio else { return }
        failedAudio = nil
        indicator.show(.working)
        enqueue(edit: false) { audio }
    }

    private func enqueue(edit: Bool, _ audio: @escaping () async -> Data) {
        let previous = lastJob
        let config = settings.dictationConfig(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        pendingJobs += 1
        lastJob = Task {
            let problem = edit
                ? await runEdit(audio, config: config, after: previous)
                : await run(audio, config: config, after: previous)
            pendingJobs -= 1
            // A newer recording owns the indicator while it runs.
            guard !isRecording else { return }
            if let problem {
                indicator.show(.message(problem))
            } else if pendingJobs == 0 {
                indicator.show(.done)
            }
        }
    }

    /// Returns a message for the user if something went wrong.
    private func run(_ audio: () async -> Data, config: DictationConfig, after previous: Task<Void, Never>?) async -> String? {
        let pcm = await audio()
        let released = ContinuousClock.now
        // Whisper makes up words for silence, so don't send any.
        guard Self.isAudible(pcm) else {
            await previous?.value
            return "Didn't hear anything"
        }
        let result: DictationResult
        do {
            result = try await engine.process(clip: await Self.encode(pcm), config: config)
        } catch {
            await previous?.value
            failedAudio = pcm
            return "\(error.localizedDescription). Use Retry in the Outloud menu."
        }
        await previous?.value
        guard !result.raw.isEmpty else { return "Didn't catch any words" }

        // Saved before pasting, so the text is safe even if the paste goes nowhere.
        let entry = HistoryEntry(result: result, app: NSWorkspace.shared.frontmostApplication?.localizedName)
        history.add(entry)
        paster.paste(Spacing.separator(after: FocusedField.characterBeforeCursor, before: entry.pasted) + entry.pasted)
        log.info("Pasted after \(String(describing: ContinuousClock.now - released), privacy: .public)")
        return result.cleanupProblem.map { "Pasted without cleanup. \($0)" }
    }

    /// Rewrites the selected text the way the user says. If anything fails, the text stays as it was.
    private func runEdit(_ audio: () async -> Data, config: DictationConfig, after previous: Task<Void, Never>?) async -> String? {
        let pcm = await audio()
        await previous?.value
        guard Self.isAudible(pcm) else { return "Didn't hear anything" }
        guard !config.cleanupKey.isEmpty else { return "Editing needs the cleanup model's API key" }
        let app = NSWorkspace.shared.frontmostApplication
        guard let selection = await paster.selectedText() else { return "Select some text first" }
        do {
            let result = try await engine.edit(selection, clip: await Self.encode(pcm), config: config)
            guard let edited = result.cleaned else { return "Didn't catch any words" }
            history.add(HistoryEntry(result: result, app: app?.localizedName))
            // The selection is only there to replace in the app it was made in.
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier else {
                return "You switched apps. The new text is in History."
            }
            paster.paste(edited)
            return nil
        } catch {
            return "Text not changed. \(error.localizedDescription)"
        }
    }

    private static func encode(_ pcm: Data) async -> AudioClip {
        await Task.detached(priority: .userInitiated) {
            AudioEncoder.clip(pcm: pcm, sampleRate: Recorder.sampleRate)
        }.value
    }

    /// True if anything in the 16-bit samples is louder than about -50 dB.
    private static func isAudible(_ pcm: Data) -> Bool {
        pcm.withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).contains { $0 > 100 || $0 < -100 }
        }
    }
}
