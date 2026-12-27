import Foundation

/// How cleaned-up text should read, depending on the app it goes to.
public enum WritingStyle: String, CaseIterable, Identifiable, Sendable {
    case standard, casual, polished, exact

    public var id: Self { self }

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .casual: return "Casual"
        case .polished: return "Polished"
        case .exact: return "Exact wording"
        }
    }

    /// Goes with the transcript. The user's own cleanup instructions stay word for word what they wrote.
    var request: String? {
        switch self {
        case .standard:
            return nil
        case .casual:
            return "It is for a casual chat message: keep it relaxed and in the speaker's own words, with light punctuation and no full stop at the very end."
        case .polished:
            return "It is for a professional email or document: use complete, well-punctuated sentences and paragraphs. Keep the meaning, and don't add greetings, sign-offs or facts."
        case .exact:
            return "Keep the speaker's exact wording, including technical terms, file names and commands. Only remove filler sounds and false starts, and fix punctuation."
        }
    }

    /// Starting points by bundle identifier. Every other app gets the standard style.
    public static let defaults: [String: WritingStyle] = [
        "net.whatsapp.WhatsApp": .casual,
        "com.apple.MobileSMS": .casual,
        "com.tinyspeck.slackmacgap": .casual,
        "ru.keepcoder.Telegram": .casual,
        "com.hnc.Discord": .casual,
        "com.apple.mail": .polished,
        "com.microsoft.Outlook": .polished,
        "com.apple.dt.Xcode": .exact,
        "com.microsoft.VSCode": .exact,
        "com.todesktop.230313mzl4w4u92": .exact, // Cursor
        "com.apple.Terminal": .exact,
        "com.googlecode.iterm2": .exact,
    ]
}

/// Say the phrase on its own and the text is typed instead.
public struct VoiceShortcut: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var phrase: String
    public var text: String

    public init(phrase: String, text: String) {
        self.phrase = phrase
        self.text = text
    }

    static func text(for spoken: String, in shortcuts: [VoiceShortcut]) -> String? {
        let spoken = words(spoken)
        guard !spoken.isEmpty else { return nil }
        return shortcuts.first { words($0.phrase) == spoken && !$0.text.isEmpty }?.text
    }

    /// The recogniser decides on capitals and punctuation, so they can't count.
    private static func words(_ text: String) -> [Substring] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }
    }
}
