import Foundation
import KeyboardShortcuts

// MARK: - Interpreter

enum InterpreterKind: String, Codable, CaseIterable, Hashable {
    case bash
    case zsh
    case sh
    case python3
    case node
    case custom

    var displayName: String {
        switch self {
        case .bash:    return "bash"
        case .zsh:     return "zsh"
        case .sh:      return "sh"
        case .python3: return "python3"
        case .node:    return "node"
        case .custom:  return "Custom…"
        }
    }
}

/// Describes how to invoke a script's command body.
///
/// For shell interpreters the command body is passed via `-lc` / `-c`.
/// For language interpreters (python3, node) it is passed via `-c` / `-e`.
/// For `.custom`, the user supplies the executable path and any arguments;
/// the command body is appended as the final argument.
struct Interpreter: Codable, Equatable, Hashable {
    var kind: InterpreterKind
    /// Absolute path used when `kind == .custom`.
    var customPath: String
    /// Argument list used when `kind == .custom`. The command body is appended after these.
    var customArgs: [String]

    init(kind: InterpreterKind = .bash,
         customPath: String = "",
         customArgs: [String] = []) {
        self.kind = kind
        self.customPath = customPath
        self.customArgs = customArgs
    }

    static let bash = Interpreter(kind: .bash)

    /// Resolves the executable + argv for a given command body.
    func resolve(command: String) -> (executable: String, arguments: [String])? {
        switch kind {
        case .bash:    return ("/bin/bash", ["-lc", command])
        case .zsh:     return ("/bin/zsh",  ["-lc", command])
        case .sh:      return ("/bin/sh",   ["-c",  command])
        case .python3: return ("/usr/bin/env", ["python3", "-c", command])
        case .node:    return ("/usr/bin/env", ["node", "-e", command])
        case .custom:
            let path = customPath.trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty else { return nil }
            return (path, customArgs + [command])
        }
    }
}

// MARK: - Arguments

/// A named placeholder that the user is prompted for before the script runs.
/// Occurrences of `{{name}}` in the command body are replaced with the entered value.
struct ScriptArgument: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var prompt: String
    var defaultValue: String

    init(id: UUID = UUID(),
         name: String = "",
         prompt: String = "",
         defaultValue: String = "") {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.defaultValue = defaultValue
    }
}

// MARK: - Script

struct Script: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var command: String
    var interpreter: Interpreter
    var arguments: [ScriptArgument]
    var createdAt: Date
    var lastRun: LastRun?
    var shortcut: KeyboardShortcuts.Shortcut?
    var folderID: UUID?

    init(id: UUID = UUID(),
         name: String,
         command: String,
         interpreter: Interpreter = .bash,
         arguments: [ScriptArgument] = [],
         createdAt: Date = Date(),
         lastRun: LastRun? = nil,
         shortcut: KeyboardShortcuts.Shortcut? = nil,
         folderID: UUID? = nil) {
        self.id = id
        self.name = name
        self.command = command
        self.interpreter = interpreter
        self.arguments = arguments
        self.createdAt = createdAt
        self.lastRun = lastRun
        self.shortcut = shortcut
        self.folderID = folderID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, command, interpreter, arguments, createdAt, lastRun, shortcut, folderID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.command = try c.decode(String.self, forKey: .command)
        self.interpreter = try c.decodeIfPresent(Interpreter.self, forKey: .interpreter) ?? .bash
        self.arguments = try c.decodeIfPresent([ScriptArgument].self, forKey: .arguments) ?? []
        self.createdAt = try c.decode(Date.self, forKey: .createdAt)
        self.lastRun = try c.decodeIfPresent(LastRun.self, forKey: .lastRun)
        self.shortcut = try c.decodeIfPresent(KeyboardShortcuts.Shortcut.self, forKey: .shortcut)
        self.folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
    }

    /// Returns `command` with each `{{name}}` placeholder replaced by `values[name]`.
    /// Missing values fall back to the argument's defaultValue, then to an empty string.
    func resolvedCommand(with values: [String: String]) -> String {
        var out = command
        for arg in arguments {
            let token = "{{\(arg.name)}}"
            let value = values[arg.name] ?? arg.defaultValue
            out = out.replacingOccurrences(of: token, with: value)
        }
        return out
    }
}

struct ScriptFolder: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

struct LastRun: Codable, Equatable, Hashable {
    var startedAt: Date
    var finishedAt: Date
    var exitCode: Int32
    var stdout: String
    var stderr: String

    var duration: TimeInterval {
        finishedAt.timeIntervalSince(startedAt)
    }

    var succeeded: Bool { exitCode == 0 }
}
