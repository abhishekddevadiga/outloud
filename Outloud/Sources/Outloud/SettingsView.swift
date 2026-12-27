import OutloudCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @State private var groqKey = ""
    @State private var elevenLabsKey = ""
    @State private var geminiKey = ""
    @State private var saveError: String?
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    private static let languages = [
        "en", "hi", "ar", "bn", "zh", "nl", "fr", "de", "gu", "id", "it", "ja", "kn", "ko", "ml", "mr",
        "pl", "pt", "pa", "ru", "es", "ta", "te", "tr", "uk", "ur", "vi",
    ]

    private var hasUnsavedKeys: Bool {
        groqKey != settings.groqKey || elevenLabsKey != settings.elevenLabsKey || geminiKey != settings.geminiKey
    }

    var body: some View {
        Form {
            Section {
                SecureField("Groq", text: $groqKey, prompt: Text("Free. Does both steps"))
                SecureField("ElevenLabs", text: $elevenLabsKey, prompt: Text("Only for Scribe v2"))
                SecureField("Gemini", text: $geminiKey, prompt: Text("Only for Gemini cleanup"))
                HStack {
                    if let saveError {
                        Text(saveError).foregroundStyle(.red)
                    } else {
                        Text(hasUnsavedKeys ? "Not saved yet" : "Stored in your Mac's Keychain").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Save Keys", action: save).keyboardShortcut(.defaultAction).disabled(!hasUnsavedKeys)
                }
                .font(.callout)
            } header: {
                Text("API keys")
            } footer: {
                HStack(spacing: 16) {
                    Link("Get a Groq key", destination: URL(string: "https://console.groq.com/keys")!)
                    Link("Get an ElevenLabs key", destination: URL(string: "https://elevenlabs.io/app/settings/api-keys")!)
                    Link("Get a Gemini key", destination: URL(string: "https://aistudio.google.com/apikey")!)
                }
                .font(.callout)
            }

            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                LabeledContent("Dictate", value: "Hold fn")
                LabeledContent("Hands-free", value: "Double-tap fn, then tap fn to finish")
                LabeledContent("Change selected text", value: "Hold fn + Shift")
                LabeledContent("Cancel", value: "Esc")
            }

            Section("Live words") {
                Toggle("Show my words in the notch as I speak", isOn: $settings.liveWords)
                Text("A quick preview made on this Mac. Outloud pastes the more accurate version when you stop. If no words appear, open System Settings, allow Outloud under Privacy & Security → Speech Recognition, and turn on Dictation under Keyboard.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Speech to text") {
                Picker("Service", selection: $settings.speech) {
                    ForEach(SpeechService.allCases) { Text($0.label).tag($0) }
                }
                if settings.speechKey.isEmpty { missingKey }
                Picker("Language", selection: $settings.language) {
                    Text("Detect automatically").tag("")
                    ForEach(Self.languages, id: \.self) { code in
                        Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
                    }
                }
                TextField("Names and special words", text: $settings.vocabulary, prompt: Text("Outloud, Priya, Kubernetes"))
                Text("Choosing your language is faster and more accurate. Special words work with Groq only.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Cleanup") {
                Toggle("Clean up my speech", isOn: $settings.cleanupEnabled)
                Picker("Model", selection: $settings.model) {
                    ForEach(CleanupModel.allCases) { Text($0.label).tag($0) }
                }
                if settings.cleanupEnabled, settings.cleanupKey.isEmpty { missingKey }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Instructions")
                        Spacer()
                        Button("Restore Default") { settings.instructions = defaultCleanupInstructions }
                            .disabled(settings.instructions == defaultCleanupInstructions)
                    }
                    TextEditor(text: $settings.instructions)
                        .font(.system(size: 12))
                        .frame(minHeight: 190)
                        .accessibilityLabel("Cleanup instructions")
                    Text("Changes apply to your next dictation.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 680)
        .onAppear {
            groqKey = settings.groqKey
            elevenLabsKey = settings.elevenLabsKey
            geminiKey = settings.geminiKey
        }
    }

    private var missingKey: some View {
        Text("This needs its API key above.").font(.callout).foregroundStyle(.orange)
    }

    private func setOpensAtLogin(_ on: Bool) {
        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        opensAtLogin = SMAppService.mainApp.status == .enabled // shows what macOS really did
    }

    private func save() {
        do {
            try settings.saveKeys(groq: groqKey, elevenLabs: elevenLabsKey, gemini: geminiKey)
            groqKey = settings.groqKey
            elevenLabsKey = settings.elevenLabsKey
            geminiKey = settings.geminiKey
            saveError = nil
        } catch {
            saveError = "Couldn't save to the Keychain: \(error.localizedDescription)"
        }
    }
}
