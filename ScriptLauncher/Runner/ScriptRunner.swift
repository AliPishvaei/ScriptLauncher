import Foundation
import Combine

@MainActor
final class ScriptRunner: ObservableObject {
    /// Script IDs that are currently executing.
    @Published private(set) var running: Set<UUID> = []

    /// Run a script in the background. Captures stdout / stderr and updates the store.
    /// - Parameters:
    ///   - script: The script to execute.
    ///   - store: The store to record the run into.
    ///   - argumentValues: Values to substitute into the script's `{{name}}` placeholders.
    func run(_ script: Script,
             store: ScriptStore,
             argumentValues: [String: String] = [:]) {
        guard !running.contains(script.id) else { return }
        running.insert(script.id)

        let started = Date()
        let id = script.id
        let name = script.name
        let resolvedCommand = script.resolvedCommand(with: argumentValues)
        let interpreter = script.interpreter

        Task.detached(priority: .userInitiated) {
            let result = Self.execute(command: resolvedCommand, interpreter: interpreter)
            let finished = Date()
            let run = LastRun(
                startedAt: started,
                finishedAt: finished,
                exitCode: result.exitCode,
                stdout: result.stdout,
                stderr: result.stderr
            )

            await MainActor.run {
                store.recordRun(run, for: id)
                self.running.remove(id)
            }

            if run.succeeded {
                NotificationService.shared.notifySuccess(name: name)
            } else {
                NotificationService.shared.notifyFailure(name: name,
                                                         exitCode: run.exitCode,
                                                         stderr: run.stderr)
            }
        }
    }

    // MARK: - Process

    private struct ExecResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func execute(command: String, interpreter: Interpreter) -> ExecResult {
        guard let invocation = interpreter.resolve(command: command) else {
            return ExecResult(exitCode: -1,
                              stdout: "",
                              stderr: "Custom interpreter has no executable path configured.")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: invocation.executable)
        process.arguments = invocation.arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ExecResult(exitCode: -1,
                              stdout: "",
                              stderr: "Failed to launch \(invocation.executable): \(error.localizedDescription)")
        }

        // Drain stdout and stderr concurrently on background queues to avoid
        // deadlocking when one pipe's buffer fills up while we're blocked on the other.
        let readQueue = DispatchQueue(label: "ScriptRunner.read", attributes: .concurrent)
        let group = DispatchGroup()

        var outData = Data()
        var errData = Data()

        group.enter()
        readQueue.async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        readQueue.async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        process.waitUntilExit()
        group.wait()

        return ExecResult(
            exitCode: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
