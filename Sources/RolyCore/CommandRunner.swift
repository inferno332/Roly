// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum CommandError: LocalizedError {
    case failed(command: String, code: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case let .failed(command, code, message):
            return String(localized: "\(command) failed (code \(code)). \(message)")
        }
    }
}

/// Runs a program with an argument array, never through a shell.
public enum CommandRunner {
    /// Apps opened from Finder do not inherit the shell PATH.
    static let path = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    public static func run(
        _ executable: URL, _ arguments: [String], environment extra: [String: String] = [:],
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = path
        process.environment = environment.merging(extra) { $1 }
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        // waitUntilExit() can miss the exit on a background thread and wait forever.
        let (exits, exit) = AsyncStream.makeStream(of: Void.self)
        process.terminationHandler = { _ in exit.finish() }

        try Task.checkCancellation()
        try process.run()
        return try await withTaskCancellationHandler {
            // Drain both pipes at once so a full buffer cannot block the child.
            async let output = readAll(out, of: process, onLine: onLine)
            async let errors = readAll(err, of: process)
            let (data, errorData) = await (output, errors)
            // Finishes at once when the program has already ended. Runs to the
            // end even after a cancel, because the exit code is read below.
            await Task { for await _ in exits {} }.value
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else {
                let text = String(decoding: errorData, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw CommandError.failed(
                    command: executable.lastPathComponent, code: process.terminationStatus,
                    message: String(text.suffix(400)))
            }
            return data
        } onCancel: {
            process.terminate()
        }
    }

    /// Reads the pipe to the end. With `onLine`, each line is passed on as soon as it arrives.
    /// A helper that the program leaves running keeps the pipe open, so silence after the program has ended is the end too.
    private static func readAll(_ pipe: Pipe, of process: Process, onLine: (@Sendable (String) -> Void)? = nil) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let file = pipe.fileHandleForReading.fileDescriptor
                var data = Data(), lineStart = 0, chunk = [UInt8](repeating: 0, count: 64 << 10)
                while true {
                    // Asked before the wait, so nothing the program wrote last is missed.
                    let hasEnded = !process.isRunning
                    var state = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
                    let ready = poll(&state, 1, 1_000)
                    if ready == 0 {
                        if hasEnded { break }
                        continue
                    }
                    let count = ready < 0 ? -1 : read(file, &chunk, chunk.count)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { break }
                    data.append(chunk, count: count)
                    guard let onLine else { continue }
                    while let end = data[lineStart...].firstIndex(of: UInt8(ascii: "\n")) {
                        onLine(String(decoding: data[lineStart..<end], as: UTF8.self))
                        lineStart = end + 1
                    }
                }
                // The file closes with the pipe.
                withExtendedLifetime(pipe) { continuation.resume(returning: data) }
            }
        }
    }
}
