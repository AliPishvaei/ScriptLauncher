import SwiftUI
import KeyboardShortcuts
import UniformTypeIdentifiers

// MARK: - Sidebar selection

enum SidebarItemID: Hashable {
    case folder(UUID)
    case script(UUID)
}

// MARK: - Drag payloads

struct ScriptDragPayload: Codable, Transferable {
    let scriptID: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .scriptLauncherScript)
    }
}

struct FolderDragPayload: Codable, Transferable {
    let folderID: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .scriptLauncherFolder)
    }
}

extension UTType {
    static let scriptLauncherScript = UTType(exportedAs: "com.local.ScriptLauncher.script")
    static let scriptLauncherFolder = UTType(exportedAs: "com.local.ScriptLauncher.folder")
}

// MARK: - View

struct ManageScriptsView: View {
    @EnvironmentObject private var store: ScriptStore
    @EnvironmentObject private var runner: ScriptRunner
    @EnvironmentObject private var hotkeys: HotkeyService
    @StateObject private var launchAtLogin = LaunchAtLoginService.shared

    @State private var selection: SidebarItemID?
    @State private var draftName: String = ""
    @State private var draftCommand: String = ""
    @State private var draftInterpreter: Interpreter = .bash
    @State private var draftArguments: [ScriptArgument] = []
    @State private var isDirty: Bool = false
    @State private var expandedFolders: Set<UUID> = []
    @State private var renamingFolderID: UUID?
    @State private var folderDraftName: String = ""

    var body: some View {
        NavigationSplitView {
            sidebar
                .frame(minWidth: 240)
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 6) {
                    Text("Pause Shortcuts")
                        .font(.callout)
                    Toggle("", isOn: $hotkeys.isPaused)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .help("Temporarily disable all script global hotkeys. Menu-bar clicks still run scripts.")
            }
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 6) {
                    Text("Launch at Login")
                        .font(.callout)
                    Toggle("", isOn: $launchAtLogin.isEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .help("Start Script Launcher automatically when you log in.")
            }
        }
        .onAppear {
            expandedFolders = Set(store.folders.map(\.id))
            syncDraftFromSelection()
            launchAtLogin.refresh()
        }
        .onChange(of: selection) { _ in syncDraftFromSelection() }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.folders) { folder in
                    folderSection(folder)
                }
                Color.clear
                    .frame(height: 24)
                    .listRowBackground(Color.clear)
                    .dropDestination(for: FolderDragPayload.self) { items, _ in
                        guard let item = items.first else { return false }
                        store.moveFolderToEnd(item.folderID)
                        return true
                    }
                    .dropDestination(for: ScriptDragPayload.self) { items, _ in
                        guard let item = items.first,
                              let lastFolder = store.folders.last else { return false }
                        store.moveScript(item.scriptID, toFolder: lastFolder.id)
                        return true
                    }
            }

            Divider()

            HStack(spacing: 6) {
                Button {
                    addNewScript()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 22, height: 18)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Add a new script in the selected folder")

                Button {
                    deleteSelection()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 22, height: 18)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selection == nil)
                .help("Delete the selected item")

                Button {
                    addNewFolder()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 22, height: 18)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Add a new folder")

                Spacer()
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func folderSection(_ folder: ScriptFolder) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { expandedFolders.contains(folder.id) },
                set: { isOn in
                    if isOn { expandedFolders.insert(folder.id) }
                    else { expandedFolders.remove(folder.id) }
                }
            )
        ) {
            ForEach(store.scripts(in: folder.id)) { script in
                scriptRow(script)
                    .tag(SidebarItemID.script(script.id))
            }
        } label: {
            folderLabel(folder)
                .tag(SidebarItemID.folder(folder.id))
        }
        .draggable(FolderDragPayload(folderID: folder.id))
        .dropDestination(for: ScriptDragPayload.self) { items, _ in
            guard let item = items.first else { return false }
            store.moveScript(item.scriptID, toFolder: folder.id)
            return true
        }
        .dropDestination(for: FolderDragPayload.self) { items, _ in
            guard let item = items.first else { return false }
            store.moveFolder(item.folderID, before: folder.id)
            return true
        }
    }

    @ViewBuilder
    private func folderLabel(_ folder: ScriptFolder) -> some View {
        HStack {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
            if renamingFolderID == folder.id {
                TextField("Folder name", text: $folderDraftName, onCommit: {
                    commitFolderRename(folder)
                })
                .textFieldStyle(.roundedBorder)
            } else {
                Text(folder.name)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        folderDraftName = folder.name
                        renamingFolderID = folder.id
                    }
            }
            Spacer()
            Text("\(store.scripts(in: folder.id).count)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("Rename") {
                folderDraftName = folder.name
                renamingFolderID = folder.id
            }
            Button("New Script in \(folder.name)") {
                let s = store.add(name: "New Script", command: "echo Hello", folderID: folder.id)
                expandedFolders.insert(folder.id)
                selection = .script(s.id)
            }
            Divider()
            Button("Delete Folder", role: .destructive) {
                store.deleteFolder(folder.id)
                if case .folder(let id) = selection, id == folder.id { selection = nil }
            }
        }
    }

    @ViewBuilder
    private func scriptRow(_ script: Script) -> some View {
        HStack {
            Text(script.name.isEmpty ? "Untitled" : script.name)
                .lineLimit(1)
            Spacer()
            if runner.running.contains(script.id) {
                ProgressView().controlSize(.small)
            } else if let last = script.lastRun {
                Image(systemName: last.succeeded
                      ? "checkmark.circle.fill"
                      : "exclamationmark.triangle.fill")
                    .foregroundStyle(last.succeeded ? .green : .orange)
            }
        }
        .draggable(ScriptDragPayload(scriptID: script.id))
        .dropDestination(for: ScriptDragPayload.self) { items, _ in
            guard let item = items.first else { return false }
            store.moveScript(item.scriptID, before: script.id)
            return true
        }
        .contextMenu {
            Menu("Move to Folder") {
                ForEach(store.folders) { folder in
                    Button(folder.name) {
                        store.moveScript(script.id, toFolder: folder.id)
                    }
                    .disabled(script.folderID == folder.id)
                }
            }
            Divider()
            Button("Delete", role: .destructive) {
                store.delete(script)
                if case .script(let id) = selection, id == script.id { selection = nil }
            }
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .script(let id):
            if let script = store.scripts.first(where: { $0.id == id }) {
                editor(for: script)
            } else {
                emptyDetail
            }
        case .folder(let id):
            if let folder = store.folders.first(where: { $0.id == id }) {
                folderDetail(folder)
            } else {
                emptyDetail
            }
        case .none:
            emptyDetail
        }
    }

    private var emptyDetail: some View {
        VStack(spacing: 12) {
            Image(systemName: "terminal")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("Select a script, or click + to add one.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func folderDetail(_ folder: ScriptFolder) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Folder").frame(width: 80, alignment: .leading)
                TextField("Folder name", text: Binding(
                    get: { folder.name },
                    set: { store.renameFolder(folder.id, to: $0) }
                ))
                .textFieldStyle(.roundedBorder)
            }
            Text("\(store.scripts(in: folder.id).count) script(s)")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func editor(for script: Script) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Name").frame(width: 80, alignment: .leading)
                    TextField("Display name", text: $draftName)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: draftName) { _ in isDirty = true }
                }

                interpreterSection

                VStack(alignment: .leading, spacing: 4) {
                    Text("Command")
                    TextEditor(text: $draftCommand)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 140)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.3))
                        )
                        .onChange(of: draftCommand) { _ in isDirty = true }
                    Text(commandHelpText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                argumentsSection

                shortcutRow(for: script)

                HStack(spacing: 8) {
                    Button("Save") {
                        var copy = script
                        copy.name = draftName
                        copy.command = draftCommand
                        copy.interpreter = draftInterpreter
                        copy.arguments = draftArguments
                        store.update(copy)
                        isDirty = false
                    }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!isDirty || draftName.trimmingCharacters(in: .whitespaces).isEmpty)

                    Button("Revert") {
                        syncDraftFromSelection()
                    }
                    .disabled(!isDirty)

                    Spacer()

                    Button {
                        var copy = script
                        if isDirty {
                            copy.name = draftName
                            copy.command = draftCommand
                            copy.interpreter = draftInterpreter
                            copy.arguments = draftArguments
                            store.update(copy)
                            isDirty = false
                        }
                        if copy.arguments.isEmpty {
                            runner.run(copy, store: store)
                        } else if let values = ArgumentPrompt.run(for: copy) {
                            runner.run(copy, store: store, argumentValues: values)
                        }
                    } label: {
                        Label("Run now", systemImage: "play.fill")
                    }
                    .disabled(runner.running.contains(script.id) ||
                              draftCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Divider().padding(.vertical, 4)

                lastRunPanel(for: script)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Interpreter section

    private var interpreterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Interpreter").frame(width: 80, alignment: .leading)
                Picker("", selection: Binding(
                    get: { draftInterpreter.kind },
                    set: { newKind in
                        draftInterpreter.kind = newKind
                        isDirty = true
                    }
                )) {
                    ForEach(InterpreterKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 200)
                Spacer()
            }

            if draftInterpreter.kind == .custom {
                HStack {
                    Text("Path").frame(width: 80, alignment: .leading)
                    TextField("/usr/local/bin/ruby", text: Binding(
                        get: { draftInterpreter.customPath },
                        set: { draftInterpreter.customPath = $0; isDirty = true }
                    ))
                    .textFieldStyle(.roundedBorder)
                }
                HStack(alignment: .top) {
                    Text("Args").frame(width: 80, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("-e", text: Binding(
                            get: { draftInterpreter.customArgs.joined(separator: " ") },
                            set: { newValue in
                                draftInterpreter.customArgs = newValue
                                    .split(separator: " ", omittingEmptySubsequences: true)
                                    .map(String.init)
                                isDirty = true
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        Text("Space-separated. The command body is appended as the final argument.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var commandHelpText: String {
        switch draftInterpreter.kind {
        case .bash:    return "Runs as `/bin/bash -lc \"<command>\"`. Multi-line and pipelines OK."
        case .zsh:     return "Runs as `/bin/zsh -lc \"<command>\"`."
        case .sh:      return "Runs as `/bin/sh -c \"<command>\"`."
        case .python3: return "Runs as `python3 -c \"<command>\"`."
        case .node:    return "Runs as `node -e \"<command>\"`."
        case .custom:  return "Runs as `<path> <args…> <command>`."
        }
    }

    // MARK: - Arguments section

    private var argumentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Arguments").font(.headline)
                Spacer()
                Button {
                    draftArguments.append(ScriptArgument(name: "value"))
                    isDirty = true
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .controlSize(.small)
            }

            if draftArguments.isEmpty {
                Text("No arguments. Add one to be prompted before running. Reference it in the command as `{{name}}`.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach($draftArguments) { $arg in
                    HStack(spacing: 6) {
                        TextField("name", text: $arg.name)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                            .onChange(of: arg.name) { _ in isDirty = true }
                        TextField("Prompt label", text: $arg.prompt)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: arg.prompt) { _ in isDirty = true }
                        TextField("Default", text: $arg.defaultValue)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                            .onChange(of: arg.defaultValue) { _ in isDirty = true }
                        Button {
                            draftArguments.removeAll { $0.id == arg.id }
                            isDirty = true
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: - Shortcut row

    @ViewBuilder
    private func shortcutRow(for script: Script) -> some View {
        let conflict = HotkeyService.detectConflict(
            for: script.shortcut,
            excluding: script.id,
            in: store.scripts
        )

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text("Shortcut").frame(width: 80, alignment: .leading)
                KeyboardShortcuts.Recorder(
                    "",
                    name: HotkeyService.shortcutName(for: script.id),
                    onChange: { newShortcut in
                        var copy = script
                        copy.shortcut = newShortcut
                        store.update(copy)
                    }
                )
                Spacer()
            }

            HStack(spacing: 6) {
                Spacer().frame(width: 80)
                if let conflict {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(conflict.message)
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("Triggers this script from any app, even when Script Launcher isn't focused.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func lastRunPanel(for script: Script) -> some View {
        if let run = script.lastRun {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text("Last run").font(.headline)
                    Text(run.startedAt.formatted(date: .abbreviated, time: .standard))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.2fs", run.duration))
                        .foregroundStyle(.secondary)
                    Text("exit \(run.exitCode)")
                        .foregroundStyle(run.succeeded ? .green : .red)
                }

                outputBox(title: "stdout", text: run.stdout)
                outputBox(title: "stderr", text: run.stderr)
            }
        } else {
            Text("Has not been run yet.")
                .foregroundStyle(.secondary)
        }
    }

    private func outputBox(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(text.isEmpty ? "(empty)" : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
            .frame(maxHeight: 110)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(4)
        }
    }

    // MARK: - Helpers

    private func addNewScript() {
        let folderID: UUID = {
            switch selection {
            case .folder(let id): return id
            case .script(let id):
                return store.scripts.first(where: { $0.id == id })?.folderID
                    ?? store.defaultFolderID
            case .none:
                return store.defaultFolderID
            }
        }()
        let s = store.add(name: "New Script",
                          command: "echo Hello from Script Launcher",
                          folderID: folderID)
        expandedFolders.insert(folderID)
        selection = .script(s.id)
    }

    private func addNewFolder() {
        let f = store.addFolder(name: "New Folder")
        expandedFolders.insert(f.id)
        selection = .folder(f.id)
        folderDraftName = f.name
        renamingFolderID = f.id
    }

    private func deleteSelection() {
        switch selection {
        case .script(let id):
            if let s = store.scripts.first(where: { $0.id == id }) {
                store.delete(s)
                selection = nil
            }
        case .folder(let id):
            store.deleteFolder(id)
            selection = nil
        case .none:
            break
        }
    }

    private func commitFolderRename(_ folder: ScriptFolder) {
        let trimmed = folderDraftName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            store.renameFolder(folder.id, to: trimmed)
        }
        renamingFolderID = nil
    }

    private func syncDraftFromSelection() {
        if case .script(let id) = selection,
           let s = store.scripts.first(where: { $0.id == id }) {
            draftName = s.name
            draftCommand = s.command
            draftInterpreter = s.interpreter
            draftArguments = s.arguments
            isDirty = false
        } else {
            draftName = ""
            draftCommand = ""
            draftInterpreter = .bash
            draftArguments = []
            isDirty = false
        }
    }
}
