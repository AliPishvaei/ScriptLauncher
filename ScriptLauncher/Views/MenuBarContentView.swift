import SwiftUI
import AppKit

struct MenuBarContentView: View {
    @EnvironmentObject private var store: ScriptStore
    @EnvironmentObject private var runner: ScriptRunner
    @EnvironmentObject private var hotkeys: HotkeyService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if store.scripts.isEmpty {
            Text("No scripts yet")
                .disabled(true)
        } else if store.folders.count <= 1 {
            // Flat list when there's only the default folder.
            scriptButtons(for: store.scripts)
        } else {
            ForEach(store.folders) { folder in
                let items = store.scripts(in: folder.id)
                if items.isEmpty {
                    Text(folder.name)
                        .disabled(true)
                } else {
                    Menu(folder.name) {
                        scriptButtons(for: items)
                    }
                }
            }
        }

        Divider()

        Button(hotkeys.isPaused ? "Resume Global Shortcuts" : "Pause Global Shortcuts") {
            hotkeys.isPaused.toggle()
        }

        Button("Manage Scripts…") {
            openWindow(id: "manage-scripts")
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("Quit Script Launcher") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    @ViewBuilder
    private func scriptButtons(for items: [Script]) -> some View {
        ForEach(items) { script in
            Button {
                launch(script)
            } label: {
                HStack {
                    Text(script.name)
                    if runner.running.contains(script.id) {
                        Text("…")
                    }
                    if let shortcut = script.shortcut {
                        Spacer(minLength: 12)
                        Text(shortcut.description)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(runner.running.contains(script.id))
        }
    }

    private func launch(_ script: Script) {
        if script.arguments.isEmpty {
            runner.run(script, store: store)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        if let values = ArgumentPrompt.run(for: script) {
            runner.run(script, store: store, argumentValues: values)
        }
    }
}

// MARK: - Argument prompt

/// Modal NSAlert that collects values for a script's named placeholder arguments.
enum ArgumentPrompt {
    /// Returns the entered values keyed by argument name, or `nil` if the user cancelled.
    static func run(for script: Script) -> [String: String]? {
        let alert = NSAlert()
        alert.messageText = "Run “\(script.name)”"
        alert.informativeText = "Provide values for this script's parameters."
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")

        let rowHeight: CGFloat = 48
        let width: CGFloat = 320
        let height = rowHeight * CGFloat(max(script.arguments.count, 1))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        var fields: [(String, NSTextField)] = []
        // Lay out top-down so the first argument is at the top of the alert.
        for (index, arg) in script.arguments.enumerated() {
            let yTop = height - CGFloat(index + 1) * rowHeight + 4
            let label = NSTextField(labelWithString: arg.prompt.isEmpty ? arg.name : arg.prompt)
            label.frame = NSRect(x: 0, y: yTop + 22, width: width, height: 16)
            label.font = NSFont.systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            container.addSubview(label)

            let field = NSTextField(frame: NSRect(x: 0, y: yTop, width: width, height: 22))
            field.stringValue = arg.defaultValue
            field.placeholderString = arg.name
            container.addSubview(field)
            fields.append((arg.name, field))
        }

        alert.accessoryView = container
        // Focus the first field.
        if let first = fields.first?.1 {
            DispatchQueue.main.async { alert.window.makeFirstResponder(first) }
        }

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }

        var out: [String: String] = [:]
        for (name, field) in fields {
            out[name] = field.stringValue
        }
        return out
    }
}
