import Foundation
import OutloudCore

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var cleanupEnabled: Bool { didSet { defaults.set(cleanupEnabled, forKey: "cleanupEnabled") } }
    @Published var speech: SpeechService { didSet { defaults.set(speech.rawValue, forKey: "speech") } }
    @Published var model: CleanupModel { didSet { defaults.set(model.rawValue, forKey: "model") } }
    @Published var language: String { didSet { defaults.set(language, forKey: "language") } }
    @Published var vocabulary: String { didSet { defaults.set(vocabulary, forKey: "vocabulary") } }
    @Published var instructions: String {
        didSet {
            // Only store a customised version.
            defaults.set(instructions == defaultCleanupInstructions ? nil : instructions, forKey: "instructions")
        }
    }

    // Held in memory so a dictation never waits for the Keychain.
    @Published private(set) var groqKey: String
    @Published private(set) var elevenLabsKey: String
    @Published private(set) var geminiKey: String

    init() {
        cleanupEnabled = defaults.object(forKey: "cleanupEnabled") as? Bool ?? true
        language = defaults.string(forKey: "language") ?? ""
        vocabulary = defaults.string(forKey: "vocabulary") ?? ""
        instructions = defaults.string(forKey: "instructions") ?? defaultCleanupInstructions
        let groqKey = Keychain.read(.groq), elevenLabsKey = Keychain.read(.elevenLabs)
        self.groqKey = groqKey
        self.elevenLabsKey = elevenLabsKey
        geminiKey = Keychain.read(.gemini)
        // Until the user picks one, use whichever service has a key.
        speech = defaults.string(forKey: "speech").flatMap(SpeechService.init)
            ?? (groqKey.isEmpty && !elevenLabsKey.isEmpty ? .elevenLabs : .groq)
        model = defaults.string(forKey: "model").flatMap(CleanupModel.init) ?? (groqKey.isEmpty ? .flashLite35 : .groqOSS)
    }

    func saveKeys(groq: String, elevenLabs: String, gemini: String) throws {
        let groq = groq.trimmingCharacters(in: .whitespacesAndNewlines)
        let elevenLabs = elevenLabs.trimmingCharacters(in: .whitespacesAndNewlines)
        let gemini = gemini.trimmingCharacters(in: .whitespacesAndNewlines)
        if groq != groqKey {
            try Keychain.save(groq, as: .groq)
            let isFirstGroqKey = groqKey.isEmpty
            groqKey = groq
            // Adding the key means wanting its speed, and that needs both steps on Groq.
            if isFirstGroqKey {
                speech = .groq
                model = .groqOSS
            }
        }
        if elevenLabs != elevenLabsKey {
            try Keychain.save(elevenLabs, as: .elevenLabs)
            elevenLabsKey = elevenLabs
        }
        if gemini != geminiKey {
            try Keychain.save(gemini, as: .gemini)
            geminiKey = gemini
        }
    }

    var speechKey: String { speech == .groq ? groqKey : elevenLabsKey }
    var cleanupKey: String { model.usesGroqKey ? groqKey : geminiKey }

    var dictationConfig: DictationConfig {
        let blank = instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return DictationConfig(
            speech: speech, speechKey: speechKey, language: language, vocabulary: vocabulary, cleanupEnabled: cleanupEnabled,
            model: model, cleanupKey: cleanupKey,
            instructions: blank ? defaultCleanupInstructions : instructions)
    }
}
