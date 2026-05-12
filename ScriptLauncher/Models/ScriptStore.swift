import Foundation
import Combine
import SwiftUI

@MainActor
final class ScriptStore: ObservableObject {
    @Published private(set) var folders: [ScriptFolder] = []
    @Published private(set) var scripts: [Script] = []

    private let fileURL: URL
    private let queue = DispatchQueue(label: "ScriptStore.io")

    static let defaultFolderName = "Scripts"

    init() {
        let fm = FileManager.default
        let appSupport = (try? fm.url(for: .applicationSupportDirectory,
                                      in: .userDomainMask,
                                      appropriateFor: nil,
                                      create: true))
            ?? fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)

        let bundleId = Bundle.main.bundleIdentifier ?? "com.local.ScriptLauncher"
        let dir = appSupport.appendingPathComponent(bundleId, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("scripts.json")

        load()
        ensureDefaultFolder()
    }

    // MARK: - Queries

    func scripts(in folderID: UUID) -> [Script] {
        scripts.filter { $0.folderID == folderID }
    }

    func folder(for scriptID: UUID) -> ScriptFolder? {
        guard let s = scripts.first(where: { $0.id == scriptID }),
              let fid = s.folderID else { return nil }
        return folders.first(where: { $0.id == fid })
    }

    var defaultFolderID: UUID {
        if let id = folders.first?.id { return id }
        let f = ScriptFolder(name: Self.defaultFolderName)
        folders.append(f)
        persist()
        return f.id
    }

    // MARK: - Script mutations

    func add(name: String, command: String, folderID: UUID? = nil) -> Script {
        let target = folderID ?? defaultFolderID
        let s = Script(name: name, command: command, folderID: target)
        scripts.append(s)
        persist()
        return s
    }

    func update(_ script: Script) {
        guard let idx = scripts.firstIndex(where: { $0.id == script.id }) else { return }
        scripts[idx] = script
        persist()
    }

    func delete(_ script: Script) {
        scripts.removeAll { $0.id == script.id }
        persist()
    }

    func recordRun(_ run: LastRun, for scriptID: UUID) {
        guard let idx = scripts.firstIndex(where: { $0.id == scriptID }) else { return }
        scripts[idx].lastRun = run
        persist()
    }

    /// Move a script to the end of a target folder.
    func moveScript(_ scriptID: UUID, toFolder folderID: UUID) {
        guard let idx = scripts.firstIndex(where: { $0.id == scriptID }) else { return }
        var s = scripts.remove(at: idx)
        s.folderID = folderID
        scripts.append(s)
        persist()
    }

    /// Move a script so it is positioned immediately before `targetScriptID`.
    /// Cross-folder moves are supported; the script adopts the target's folder.
    func moveScript(_ scriptID: UUID, before targetScriptID: UUID) {
        guard scriptID != targetScriptID,
              let srcIdx = scripts.firstIndex(where: { $0.id == scriptID }),
              let target = scripts.first(where: { $0.id == targetScriptID }) else { return }
        var s = scripts.remove(at: srcIdx)
        s.folderID = target.folderID
        guard let dstIdx = scripts.firstIndex(where: { $0.id == targetScriptID }) else {
            scripts.append(s)
            persist()
            return
        }
        scripts.insert(s, at: dstIdx)
        persist()
    }

    // MARK: - Folder mutations

    @discardableResult
    func addFolder(name: String) -> ScriptFolder {
        let f = ScriptFolder(name: name)
        folders.append(f)
        persist()
        return f
    }

    func renameFolder(_ folderID: UUID, to newName: String) {
        guard let idx = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[idx].name = newName
        persist()
    }

    /// Delete a folder. Its scripts are moved into the first remaining folder
    /// (or a recreated default folder if it was the last one).
    func deleteFolder(_ folderID: UUID) {
        guard folders.contains(where: { $0.id == folderID }) else { return }
        folders.removeAll { $0.id == folderID }
        if folders.isEmpty {
            folders.append(ScriptFolder(name: Self.defaultFolderName))
        }
        let fallback = folders[0].id
        for i in scripts.indices where scripts[i].folderID == folderID {
            scripts[i].folderID = fallback
        }
        persist()
    }

    /// Move a folder so it is positioned immediately before `targetFolderID`.
    func moveFolder(_ folderID: UUID, before targetFolderID: UUID) {
        guard folderID != targetFolderID,
              let srcIdx = folders.firstIndex(where: { $0.id == folderID }) else { return }
        let f = folders.remove(at: srcIdx)
        if let dstIdx = folders.firstIndex(where: { $0.id == targetFolderID }) {
            folders.insert(f, at: dstIdx)
        } else {
            folders.append(f)
        }
        persist()
    }

    /// Move a folder to the end of the list.
    func moveFolderToEnd(_ folderID: UUID) {
        guard let srcIdx = folders.firstIndex(where: { $0.id == folderID }) else { return }
        let f = folders.remove(at: srcIdx)
        folders.append(f)
        persist()
    }

    // MARK: - Persistence

    private struct StoreData: Codable {
        var folders: [ScriptFolder]
        var scripts: [Script]
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            if let payload = try? decoder.decode(StoreData.self, from: data) {
                self.folders = payload.folders
                self.scripts = payload.scripts
            } else {
                // Legacy format: bare [Script] array.
                let legacy = try decoder.decode([Script].self, from: data)
                let defaultFolder = ScriptFolder(name: Self.defaultFolderName)
                self.folders = [defaultFolder]
                self.scripts = legacy.map {
                    var s = $0
                    s.folderID = defaultFolder.id
                    return s
                }
                persist()
            }
        } catch {
            NSLog("ScriptStore: failed to load scripts: \(error)")
        }
    }

    private func ensureDefaultFolder() {
        if folders.isEmpty {
            folders.append(ScriptFolder(name: Self.defaultFolderName))
        }
        let known = Set(folders.map(\.id))
        let fallback = folders[0].id
        var changed = false
        for i in scripts.indices {
            if scripts[i].folderID == nil || !known.contains(scripts[i].folderID!) {
                scripts[i].folderID = fallback
                changed = true
            }
        }
        if changed { persist() }
    }

    private func persist() {
        let snapshot = StoreData(folders: folders, scripts: scripts)
        let url = fileURL
        queue.async {
            do {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(snapshot)
                try data.write(to: url, options: .atomic)
            } catch {
                NSLog("ScriptStore: failed to persist scripts: \(error)")
            }
        }
    }
}
