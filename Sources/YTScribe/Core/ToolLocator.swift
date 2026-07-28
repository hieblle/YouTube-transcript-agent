import Foundation

/// Finds command line tools (yt-dlp, ffmpeg) no matter how the app was started.
enum ToolLocator {
    private static let commonDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
        "/opt/local/bin",
        NSHomeDirectory() + "/.local/bin",
        NSHomeDirectory() + "/bin"
    ]

    /// Returns the first usable executable path for `name`, or nil.
    /// `preferred` (from the settings) always wins when it is valid.
    static func locate(_ name: String, preferred: String? = nil) -> String? {
        if let preferred, !preferred.trimmingCharacters(in: .whitespaces).isEmpty {
            let path = (preferred as NSString).expandingTildeInPath
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }

        for directory in commonDirectories {
            let path = directory + "/" + name
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }

        return locateViaLoginShell(name)
    }

    /// Last resort: ask the user's login shell, which knows about pyenv,
    /// asdf, mise and other version managers.
    private static func locateViaLoginShell(_ name: String) -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        guard FileManager.default.isExecutableFile(atPath: shell) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-lc", "command -v \(name)"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let path = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return path
    }
}
