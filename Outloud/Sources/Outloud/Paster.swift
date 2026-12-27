import AppKit
import Carbon.HIToolbox

/// Puts text at the cursor of whatever app is in front: clipboard, ⌘V, then the old clipboard back.
/// It's the one method that works in every app and is instant for any length.
@MainActor
final class Paster {
    /// Slow apps read the clipboard well after ⌘V arrives; restoring too soon pastes the old contents.
    private static let restoreDelay: UInt64 = 700_000_000

    private var savedItems: [NSPasteboardItem]?
    private var restoreTask: Task<Void, Never>?

    func paste(_ text: String) {
        let pasteboard = NSPasteboard.general
        // If the last paste hasn't been undone yet, the clipboard holds our text, not the user's.
        let restorePending = restoreTask != nil
        restoreTask?.cancel()
        if !restorePending { savedItems = Self.copyItems(of: pasteboard) }

        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record this (nspasteboard.org convention).
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let ourChange = pasteboard.changeCount

        Self.pressCommand("v", usualKey: kVK_ANSI_V)

        restoreTask = Task {
            try? await Task.sleep(nanoseconds: Self.restoreDelay)
            guard !Task.isCancelled else { return }
            // If something was copied meanwhile, that wins.
            if pasteboard.changeCount == ourChange, let savedItems {
                pasteboard.clearContents()
                pasteboard.writeObjects(savedItems)
            }
            savedItems = nil
            restoreTask = nil
        }
    }

    /// The text selected in the front app. Falls back to ⌘C for apps that don't tell Accessibility.
    func selectedText() async -> String? {
        if let text = FocusedField.selectedText { return text }
        await restoreTask?.value // the clipboard must hold the user's own content before it's saved
        let pasteboard = NSPasteboard.general
        let saved = Self.copyItems(of: pasteboard)
        let before = pasteboard.changeCount
        Self.pressCommand("c", usualKey: kVK_ANSI_C)
        for _ in 0..<20 where pasteboard.changeCount == before {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        guard pasteboard.changeCount != before else { return nil }
        // With nothing selected, VS Code and its relatives copy the whole line, and say so in their own data.
        let marker = Data("\"isFromEmptySelection\":true".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        let copiedWholeLine = pasteboard.data(forType: NSPasteboard.PasteboardType("org.chromium.web-custom-data"))?
            .range(of: marker) != nil
        let text = copiedWholeLine ? nil : pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.writeObjects(saved)
        return text?.isEmpty == false ? text : nil
    }

    /// Items can't be put back once the clipboard changes owner, so copy their contents.
    private static func copyItems(of pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressCommand(_ letter: String, usualKey: Int) {
        let source = CGEventSource(stateID: .privateState)
        let key = keyCode(for: letter, usualKey: CGKeyCode(usualKey))
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: HotkeyMonitor.syntheticEventTag)
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Letters sit on different keys in layouts such as Dvorak.
    private static func keyCode(for letter: String, usualKey: CGKeyCode) -> CGKeyCode {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return usualKey }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let commandDown = UInt32(cmdKey >> 8) // some layouts switch to QWERTY while ⌘ is held
        return layout.withUnsafeBytes { bytes in
            guard let pointer = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return usualKey }
            func types(_ key: CGKeyCode) -> String {
                var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(pointer, key, UInt16(kUCKeyActionDown), commandDown, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
                return String(utf16CodeUnits: chars, count: length)
            }
            if types(usualKey) == letter { return usualKey }
            return (0..<128).first { types($0) == letter } ?? usualKey
        }
    }
}
