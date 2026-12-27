import ApplicationServices

/// Looks at the text field the user is in, through Accessibility. Apps that don't support it return nil.
/// Nothing read here is kept; only the text of an edit is sent anywhere.
@MainActor
enum FocusedField {
    static var selectedText: String? {
        guard let field, let text = attribute(kAXSelectedTextAttribute, of: field) as? String, !text.isEmpty else { return nil }
        return text
    }

    static var characterBeforeCursor: Character? {
        guard let field, let value = attribute(kAXSelectedTextRangeAttribute, of: field),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var cursor = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &cursor), cursor.location > 0 else { return nil }
        var before = CFRange(location: cursor.location - 1, length: 1)
        guard let range = AXValueCreate(.cfRange, &before) else { return nil }
        var text: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            field, kAXStringForRangeParameterizedAttribute as CFString, range, &text) == .success else { return nil }
        return (text as? String)?.last
    }

    private static var field: AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        // An app that is busy must not hold up the paste.
        AXUIElementSetMessagingTimeout(system, 0.15)
        guard let value = attribute(kAXFocusedUIElementAttribute, of: system),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let field = value as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.15)
        return field
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}
