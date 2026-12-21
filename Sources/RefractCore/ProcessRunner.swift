import Foundation

public struct ProcessOutput: Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
}

/// Thread-safe data accumulator for Pipe readability handlers under Swift 6 strict concurrency.
private final class LockedDataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var lineRemainder = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func appendAndExtractLines(_ chunk: Data) -> [String] {
        lock.lock()
        data.append(chunk)
        lineRemainder.append(chunk)
        var lines: [String] = []
        while let newlineIndex = lineRemainder.firstIndex(of: 0x0A) {
            let lineData = lineRemainder[..<newlineIndex]
            lineRemainder.removeSubrange(...newlineIndex)
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        lock.unlock()
        return lines
    }

    func flushRemainingLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !lineRemainder.isEmpty else { return nil }
        let line = String(data: lineRemainder, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        lineRemainder.removeAll()
        return line
    }

    func stringValue() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

private final class SendableProcessBox: @unchecked Sendable {
    let process: Process
    init(_ process: Process) { self.process = process }
}

public enum ProcessRunner {
    public static func runCapture(
        executable: URL,
        arguments: [String],
        onStdoutLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessOutput {
        try Task.checkCancellation()

        let process = Process()
        let processBox = SendableProcessBox(process)
        process.executableURL = executable
        process.arguments = arguments
        process.qualityOfService = .utility

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let stdoutBuffer = LockedDataBuffer()
        let stderrBuffer = LockedDataBuffer()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            if let onStdoutLine {
                for line in stdoutBuffer.appendAndExtractLines(chunk) {
                    onStdoutLine(line)
                }
            } else {
                stdoutBuffer.append(chunk)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            stderrBuffer.append(chunk)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                processBox.process.terminationHandler = { proc in
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil

                    let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    if !remainingOut.isEmpty {
                        if let onStdoutLine {
                            for line in stdoutBuffer.appendAndExtractLines(remainingOut) {
                                onStdoutLine(line)
                            }
                        } else {
                            stdoutBuffer.append(remainingOut)
                        }
                    }
                    if let onStdoutLine, let tail = stdoutBuffer.flushRemainingLine(), !tail.isEmpty {
                        onStdoutLine(tail)
                    }

                    let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    if !remainingErr.isEmpty {
                        stderrBuffer.append(remainingErr)
                    }

                    continuation.resume(returning: ProcessOutput(
                        exitCode: proc.terminationStatus,
                        stdout: stdoutBuffer.stringValue(),
                        stderr: stderrBuffer.stringValue()
                    ))
                }

                do {
                    try processBox.process.run()
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if processBox.process.isRunning {
                processBox.process.terminate()
            }
        }
    }
}
