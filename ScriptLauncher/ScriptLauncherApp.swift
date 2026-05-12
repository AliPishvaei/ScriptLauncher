import SwiftUI

@main
struct ScriptLauncherApp: App {
    @StateObject private var store: ScriptStore
    @StateObject private var runner: ScriptRunner
    @StateObject private var hotkeys: HotkeyService

    init() {
        let store = ScriptStore()
        let runner = ScriptRunner()
        _store = StateObject(wrappedValue: store)
        _runner = StateObject(wrappedValue: runner)
        _hotkeys = StateObject(wrappedValue: HotkeyService(store: store, runner: runner))

        NotificationService.shared.requestAuthorizationIfNeeded()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView()
                .environmentObject(store)
                .environmentObject(runner)
                .environmentObject(hotkeys)
        } label: {
            Image(systemName: "terminal.fill")
        }
        .menuBarExtraStyle(.menu)

        Window("Manage Scripts", id: "manage-scripts") {
            ManageScriptsView()
                .environmentObject(store)
                .environmentObject(runner)
                .environmentObject(hotkeys)
                .frame(minWidth: 720, minHeight: 460)
        }
        .windowResizability(.contentMinSize)
    }
}
