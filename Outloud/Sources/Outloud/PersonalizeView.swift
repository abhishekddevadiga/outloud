import AppKit
import OutloudCore
import SwiftUI

/// A writing style for each app, and phrases that type longer texts.
struct PersonalizeView: View {
    @ObservedObject var settings: AppSettings

    private struct AppRow: Identifiable {
        let id: String
        let name: String
        let icon: NSImage
    }

    /// Apps that have a style and are on this Mac.
    private var apps: [AppRow] {
        Set(WritingStyle.defaults.keys).union(settings.appStyles.keys).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return AppRow(id: id, name: url.deletingPathExtension().lastPathComponent, icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let apps = apps
        Form {
            Section("Style for each app") {
                ForEach(apps) { app in
                    HStack {
                        Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                        Picker(app.name, selection: style(of: app.id)) {
                            ForEach(WritingStyle.allCases) { Text($0.label).tag($0) }
                        }
                        if WritingStyle.defaults[app.id] == nil {
                            removeButton("Remove \(app.name)") { settings.appStyles[app.id] = nil }
                        }
                    }
                }
                Menu("Add an Open App") {
                    ForEach(openApps(except: apps), id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "App") {
                            if let id = app.bundleIdentifier { settings.appStyles[id] = WritingStyle.polished.rawValue }
                        }
                    }
                }
                .fixedSize()
                note(settings.cleanupEnabled
                    ? "Every other app gets the Standard style. Websites count as your browser."
                    : "Styles need “Clean up my speech”, which is off.")
            }

            Section("Voice shortcuts") {
                ForEach(settings.shortcuts) { shortcut in
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Phrase", text: field(\.phrase, of: shortcut), prompt: Text("my address"))
                            .frame(width: 150)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Text", text: field(\.text, of: shortcut), prompt: Text("Text to type"), axis: .vertical)
                            .lineLimit(1...4)
                        removeButton("Remove shortcut") { settings.shortcuts.removeAll { $0.id == shortcut.id } }
                    }
                    .labelsHidden()
                }
                Button("Add Shortcut") { settings.shortcuts.append(VoiceShortcut(phrase: "", text: "")) }
                note("Say only the phrase, and Outloud types the text exactly as written here. It isn't encrypted, so don't use it for passwords.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 600)
    }

    private func openApps(except listed: [AppRow]) -> [NSRunningApplication] {
        let listed = Set(listed.map(\.id) + [Bundle.main.bundleIdentifier ?? ""])
        return NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && app.bundleIdentifier.map { !listed.contains($0) } ?? false
        }
    }

    private func style(of app: String) -> Binding<WritingStyle> {
        Binding(get: { settings.style(for: app) }, set: { settings.appStyles[app] = $0.rawValue })
    }

    /// Looks the shortcut up each time, because it may have been removed while its field was being edited.
    private func field(_ path: WritableKeyPath<VoiceShortcut, String>, of shortcut: VoiceShortcut) -> Binding<String> {
        Binding(
            get: { settings.shortcuts.first { $0.id == shortcut.id }?[keyPath: path] ?? "" },
            set: { text in
                guard let index = settings.shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
                settings.shortcuts[index][keyPath: path] = text
            })
    }

    private func removeButton(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }
}
