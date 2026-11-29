import AppKit
import Foundation

@MainActor final class LocalRuntime {
    private var ownedProcess: Process?
    private var starting = false
    var ownsServer: Bool { ownedProcess?.isRunning == true }

    func ensureRunning(client: OllamaClient) async throws {
        if (try? await client.models()) != nil { return }
        guard !starting else { return }
        starting = true
        defer { starting = false }
        if ownedProcess?.isRunning != true {
            let candidates = [
                Bundle.main.resourceURL?.appendingPathComponent("Ollama/ollama"),
                URL(fileURLWithPath: "/Applications/Ollama.app/Contents/Resources/ollama"),
                URL(fileURLWithPath: "/opt/homebrew/bin/ollama"),
                URL(fileURLWithPath: "/usr/local/bin/ollama")
            ].compactMap { $0 }
            guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
                throw LocalWisprError.message("The local engine is missing. Reinstall the complete Local Wispr app.")
            }
            let process = Process()
            process.executableURL = executable
            process.arguments = ["serve"]
            var environment = ProcessInfo.processInfo.environment
            environment["OLLAMA_HOST"] = "127.0.0.1:\(client.baseURL.port ?? 11434)"
            environment["OLLAMA_NO_CLOUD"] = "1"
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            ownedProcess = process
        }
        for _ in 0..<40 {
            try Task.checkCancellation()
            if (try? await client.models()) != nil { return }
            if ownedProcess?.isRunning == false { break }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw LocalWisprError.message("The local engine could not start. Quit and reopen Local Wispr, or open your installed Ollama app.")
    }

    func stop() {
        if ownedProcess?.isRunning == true { ownedProcess?.terminate() }
        ownedProcess = nil
    }
}
