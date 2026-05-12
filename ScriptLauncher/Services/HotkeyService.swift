import Foundation
import Combine
import AppKit
import KeyboardShortcuts

/// Registers a global keyboard shortcut per script and triggers the script
/// when the user presses it from any active app.
@MainActor
final class HotkeyService: ObservableObject {
    private let store: ScriptStore
    private let runner: ScriptRunner
    private var cancellables = Set<AnyCancellable>()
    /// Script IDs we've already attached an `onKeyDown` handler for.
    private var handlerInstalled = Set<UUID>()

    private static let pausedDefaultsKey = "HotkeyService.shortcutsPaused"

    /// When true, all per-script global hotkeys are disabled. Menu-bar clicks
    /// still run scripts. Persisted across launches via UserDefaults.
    @Published var isPaused: Bool {
        didSet {
            guard oldValue != isPaused else { return }
            UserDefaults.standard.set(isPaused, forKey: Self.pausedDefaultsKey)
            applyPauseState()
        }
    }

    init(store: ScriptStore, runner: ScriptRunner) {
        self.store = store
        self.runner = runner
        self.isPaused = UserDefaults.standard.bool(forKey: Self.pausedDefaultsKey)

        // Reconcile immediately with current state, then on every change.
        reconcile(scripts: store.scripts)
        store.$scripts
            .receive(on: RunLoop.main)
            .sink { [weak self] scripts in
                self?.reconcile(scripts: scripts)
            }
            .store(in: &cancellables)
    }

    /// Stable, per-script shortcut name used by the KeyboardShortcuts package.
    static func shortcutName(for id: UUID) -> KeyboardShortcuts.Name {
        KeyboardShortcuts.Name("script.\(id.uuidString)")
    }

    // MARK: - Reconciliation

    private func reconcile(scripts: [Script]) {
        let currentIDs = Set(scripts.map(\.id))

        // Clear shortcuts for scripts that no longer exist.
        for staleID in handlerInstalled.subtracting(currentIDs) {
            KeyboardShortcuts.setShortcut(nil, for: Self.shortcutName(for: staleID))
            handlerInstalled.remove(staleID)
        }

        for script in scripts {
            let name = Self.shortcutName(for: script.id)

            // Push the user's stored shortcut into the package's runtime state.
            // Avoid redundant writes (which would re-trigger UserDefaults churn).
            if KeyboardShortcuts.getShortcut(for: name) != script.shortcut {
                KeyboardShortcuts.setShortcut(script.shortcut, for: name)
            }

            // Install the handler exactly once per script id. The handler always
            // looks the script up by id at fire-time so edits are picked up.
            if !handlerInstalled.contains(script.id) {
                let id = script.id
                KeyboardShortcuts.onKeyDown(for: name) { [weak self] in
                    guard let self else { return }
                    guard let current = self.store.scripts.first(where: { $0.id == id }) else { return }
                    self.runner.run(current, store: self.store)
                }
                handlerInstalled.insert(id)
            }
        }

        // Re-apply pause state so newly added shortcuts are disabled when paused.
        applyPauseState()
    }

    private func applyPauseState() {
        let names = handlerInstalled.map { Self.shortcutName(for: $0) }
        guard !names.isEmpty else { return }
        if isPaused {
            KeyboardShortcuts.disable(names)
        } else {
            KeyboardShortcuts.enable(names)
        }
    }
}

// MARK: - Conflict detection

struct ShortcutConflict: Equatable {
    enum Kind: Equatable {
        case duplicateScript(name: String)
        case systemShortcut(description: String)
    }
    let kind: Kind

    var message: String {
        switch kind {
        case .duplicateScript(let name):
            return "Already used by \"\(name)\"."
        case .systemShortcut(let description):
            return "Conflicts with macOS system shortcut: \(description)."
        }
    }
}

extension HotkeyService {
    /// Detect a conflict for `shortcut`, ignoring the script with `excluding` id.
    /// Returns `nil` if no conflict is detected.
    static func detectConflict(for shortcut: KeyboardShortcuts.Shortcut?,
                               excluding scriptID: UUID,
                               in scripts: [Script]) -> ShortcutConflict? {
        guard let shortcut else { return nil }

        if let other = scripts.first(where: { $0.id != scriptID && $0.shortcut == shortcut }) {
            let label = other.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled" : other.name
            return ShortcutConflict(kind: .duplicateScript(name: label))
        }

        if let description = systemShortcutDescription(for: shortcut) {
            return ShortcutConflict(kind: .systemShortcut(description: description))
        }

        return nil
    }

    /// Best-effort list of well-known macOS system shortcuts. Not exhaustive —
    /// macOS does not expose a public API to enumerate registered hotkeys, so
    /// we hard-code the most commonly-conflicting ones.
    private static func systemShortcutDescription(for s: KeyboardShortcuts.Shortcut) -> String? {
        guard let key = s.key else { return nil }
        let mods = s.modifiers

        let cmd: NSEvent.ModifierFlags = [.command]
        let cmdShift: NSEvent.ModifierFlags = [.command, .shift]
        let cmdOpt: NSEvent.ModifierFlags = [.command, .option]
        let cmdCtrl: NSEvent.ModifierFlags = [.command, .control]

        switch (key, mods) {
        case (.space, cmd):       return "Spotlight (⌘Space)"
        case (.space, cmdOpt):    return "Finder Search (⌥⌘Space)"
        case (.tab, cmd):         return "App Switcher (⌘Tab)"
        case (.q, cmd):           return "Quit (⌘Q)"
        case (.q, cmdShift):      return "Log Out (⇧⌘Q)"
        case (.w, cmd):           return "Close Window (⌘W)"
        case (.h, cmd):           return "Hide App (⌘H)"
        case (.m, cmd):           return "Minimize (⌘M)"
        case (.three, cmdShift):  return "Screenshot — Full (⇧⌘3)"
        case (.four, cmdShift):   return "Screenshot — Selection (⇧⌘4)"
        case (.five, cmdShift):   return "Screenshot Tools (⇧⌘5)"
        case (.d, cmdCtrl):       return "Show Desktop"
        case (.f, cmdCtrl):       return "Toggle Full Screen (⌃⌘F)"
        default:                  return nil
        }
    }
}
