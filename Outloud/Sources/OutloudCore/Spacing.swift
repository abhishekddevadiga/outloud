import Foundation

public enum Spacing {
    /// The space needed so a dictation doesn't run into the text before it ("Done.Next").
    public static func separator(after previous: Character?, before text: String) -> String {
        guard let previous, let first = text.first else { return "" }
        let endsWord = isSpacedLetter(previous) || ".,!?;:)]}…%”’।॥؟۔،".contains(previous)
        let startsWord = isSpacedLetter(first) || "([{“‘\"'$".contains(first)
        return endsWord && startsWord ? " " : ""
    }

    /// Letters and digits of scripts that put spaces between words, so not Chinese, Japanese or Thai.
    private static func isSpacedLetter(_ character: Character) -> Bool {
        guard character.isLetter || character.isNumber, let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0x20000...0x2FFFF: return false
        default: return true
        }
    }

    /// Gives edited text the same leading and trailing white space as the original.
    static func match(_ edited: String, to original: String) -> String {
        let leading = original.prefix { $0.isWhitespace }
        guard leading.count < original.count else { return edited }
        let trailing = original.reversed().prefix { $0.isWhitespace }.reversed()
        return String(leading) + edited.trimmingCharacters(in: .whitespacesAndNewlines) + String(trailing)
    }
}
