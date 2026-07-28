import Foundation

/// Errors that can surface while running an external command line tool.
enum ProcessError: LocalizedError {
    case executableMissing(String)
    case launchFailed(String, String)
    case nonZeroExit(tool: String, status: Int32, stderr: String)

    var errorDescription: String? {
        switch self {
        case .executableMissing(let path):
            return "Programm nicht gefunden: \(path)"
        case .launchFailed(let path, let reason):
            return "Konnte \(path) nicht starten: \(reason)"
        case .nonZeroExit(let tool, let status, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = detail.isEmpty ? "" : "\n\(String(detail.suffix(600)))"
            return "\(tool) endete mit Code \(status).\(tail)"
        }
    }
}

/// Thread safe accumulator for the output of a child process.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var pending = ""
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)? = nil) {
        self.onLine = onLine
    }

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
        guard let onLine else { return }
        guard let text = String(data: chunk, encoding: .utf8) else { return }
        lock.lock()
        pending += text
        var lines: [String] = []
        while let idx = pending.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
            let line = String(pending[pending.startIndex..<idx])
            pending = String(pending[pending.index(after: idx)...])
            if !line.isEmpty { lines.append(line) }
        }
        lock.unlock()
        for line in lines { onLine(line) }
    }

    var string: String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

enum ProcessRunner {
    struct Output {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    /// Runs `executable` with `arguments` and waits for it asynchronously.
    /// `onProgressLine` receives every line the tool prints on stderr, which is
    /// where yt-dlp reports its progress.
    static func run(
        executable: String,
        arguments: [String],
        workingDirectory: URL? = nil,
        extraEnvironment: [String: String] = [:],
        onProgressLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> Output {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessError.executableMissing(executable)
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let workingDirectory {
                    process.currentDirectoryURL = workingDirectory
                }

                var environment = ProcessInfo.processInfo.environment
                // GUI apps inherit a bare PATH, so make sure the usual places
                // where yt-dlp / ffmpeg live are reachable for sub processes.
                let searchPath = [
                    environment["PATH"],
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "/usr/bin",
                    "/bin",
                    NSHomeDirectory() + "/.local/bin"
                ].compactMap { $0 }.joined(separator: ":")
                environment["PATH"] = searchPath
                for (key, value) in extraEnvironment { environment[key] = value }
                process.environment = environment

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let outBuffer = OutputBuffer()
                let errBuffer = OutputBuffer(onLine: onProgressLine)

                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    while true {
                        let chunk = stdoutPipe.fileHandleForReading.availableData
                        if chunk.isEmpty { break }
                        outBuffer.append(chunk)
                    }
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    while true {
                        let chunk = stderrPipe.fileHandleForReading.availableData
                        if chunk.isEmpty { break }
                        errBuffer.append(chunk)
                    }
                    group.leave()
                }

                do {
                    try process.run()
                } catch {
                    // Release the reader threads that are waiting on the pipes.
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    continuation.resume(
                        throwing: ProcessError.launchFailed(executable, error.localizedDescription)
                    )
                    return
                }

                process.waitUntilExit()
                group.wait()

                continuation.resume(
                    returning: Output(
                        status: process.terminationStatus,
                        stdout: outBuffer.string,
                        stderr: errBuffer.string
                    )
                )
            }
        }
    }
}
