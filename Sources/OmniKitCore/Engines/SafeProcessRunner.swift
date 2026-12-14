import Darwin
import Foundation

public struct SafeProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data
    public let timedOut: Bool
    public let truncated: Bool

    public var stdoutString: String {
        String(data: stdout, encoding: .utf8) ?? String(decoding: stdout, as: UTF8.self)
    }

    public var stderrString: String {
        String(data: stderr, encoding: .utf8) ?? String(decoding: stderr, as: UTF8.self)
    }
}

/// Shared subprocess runner enforcing null stdin, lock-guarded concurrent pipe draining,
/// bounded output memory, and SIGTERM -> SIGKILL timeout escalation.
public enum SafeProcessRunner {
    public static func run(
        executable: String,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30.0,
        maxOutputBytes: Int = 8 * 1024 * 1024
    ) -> SafeProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if let currentDirectoryURL {
            proc.currentDirectoryURL = currentDirectoryURL
        }
        if let environment {
            proc.environment = environment
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let doneSem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in
            doneSem.signal()
        }

        do {
            try proc.run()
        } catch {
            return SafeProcessResult(
                exitCode: -1,
                stdout: Data(),
                stderr: Data(error.localizedDescription.utf8),
                timedOut: false,
                truncated: false
            )
        }

        let lock = NSLock()
        var outData = Data()
        var errData = Data()
        var truncated = false
        let cap = max(1024, maxOutputBytes)

        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = outPipe.fileHandleForReading
            var local = Data()
            var localTruncated = false
            do {
                while local.count < cap {
                    let toRead = min(65_536, cap - local.count)
                    guard let chunk = try handle.read(upToCount: toRead), !chunk.isEmpty else {
                        break
                    }
                    local.append(chunk)
                }
                if local.count >= cap {
                    // Probe 1 extra byte so exact-cap EOF is never flagged as truncation.
                    if let extra = try handle.read(upToCount: 1), !extra.isEmpty {
                        localTruncated = true
                    }
                }
            } catch {
                // Pipe closed or read error after termination
            }
            if localTruncated {
                lock.lock()
                let isAlive = proc.isRunning
                lock.unlock()
                if isAlive { proc.terminate() }
            }
            try? handle.close()
            lock.lock()
            outData = local
            if localTruncated { truncated = true }
            lock.unlock()
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = errPipe.fileHandleForReading
            var local = Data()
            do {
                while local.count < cap {
                    let toRead = min(65_536, cap - local.count)
                    guard let chunk = try handle.read(upToCount: toRead), !chunk.isEmpty else {
                        break
                    }
                    local.append(chunk)
                }
            } catch {
                // Pipe closed or read error after termination
            }
            try? handle.close()
            lock.lock()
            errData = local
            lock.unlock()
            readGroup.leave()
        }

        let safeTimeout = max(0.2, timeoutSeconds)
        if doneSem.wait(timeout: .now() + safeTimeout) == .timedOut {
            lock.lock()
            if proc.isRunning { proc.terminate() }
            lock.unlock()
            if doneSem.wait(timeout: .now() + 0.5) == .timedOut {
                kill(proc.processIdentifier, SIGKILL)
            }
            _ = readGroup.wait(timeout: .now() + 0.5)
            lock.lock()
            let capturedOut = outData
            let capturedErr = errData
            let wasTruncated = truncated
            lock.unlock()
            return SafeProcessResult(
                exitCode: -1,
                stdout: capturedOut,
                stderr: capturedErr,
                timedOut: true,
                truncated: wasTruncated
            )
        }

        _ = readGroup.wait(timeout: .now() + 1.0)

        lock.lock()
        let capturedOut = outData
        let capturedErr = errData
        let wasTruncated = truncated
        lock.unlock()

        return SafeProcessResult(
            exitCode: proc.terminationStatus,
            stdout: capturedOut,
            stderr: capturedErr,
            timedOut: false,
            truncated: wasTruncated
        )
    }
}
