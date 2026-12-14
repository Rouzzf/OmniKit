import Foundation

public enum ArchiveFormat: String, Sendable, Equatable {
    case zip
    case tar

    public static func detectFormat(for url: URL) -> ArchiveFormat? {
        let lower = url.lastPathComponent.lowercased()
        if lower.hasSuffix(".tar.gz")
            || lower.hasSuffix(".tgz")
            || lower.hasSuffix(".tar.bz2")
            || lower.hasSuffix(".tbz2")
            || lower.hasSuffix(".tar.xz")
            || lower.hasSuffix(".txz")
            || lower.hasSuffix(".tar") {
            return .tar
        }
        let ext = url.pathExtension.lowercased()
        if ["zip", "omnikitext", "jar", "ipa", "apk", "whl"].contains(ext) {
            return .zip
        }
        return nil
    }
}

public struct ArchiveEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let path: String
    public let sizeBytes: UInt64
    public let isDirectory: Bool
    public let isSymbolicLink: Bool
    public let modifiedText: String

    public var fileName: String {
        (path as NSString).lastPathComponent
    }

    public init(
        id: String,
        path: String,
        sizeBytes: UInt64,
        isDirectory: Bool,
        isSymbolicLink: Bool = false,
        modifiedText: String
    ) {
        self.id = id
        self.path = path
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.modifiedText = modifiedText
    }
}

public enum ArchivePeekError: LocalizedError, Equatable {
    case unsupportedFormat(String)
    case unsafeEntryPath(String)
    case entryTooLarge(UInt64)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let name):
            return OmniL10n.locf("不支持的压缩包格式：%@", name)
        case .unsafeEntryPath(let path):
            return OmniL10n.locf("检测到不安全的归档路径：%@", path)
        case .entryTooLarge(let bytes):
            return OmniL10n.locf("条目体积超出安全预览上限 (%@ MB)", "\(bytes / 1_048_576)")
        case .commandFailed(let msg):
            return msg
        }
    }
}

/// Safe non-extracting inspector & single-entry extractor for `.zip`, `.omnikitext`, `.tar`, and `.tar.gz`/`.tgz`.
public enum ArchivePeekEngine {
    public static func isSafeEntryPath(_ rawPath: String) -> Bool {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("~"),
              !trimmed.hasPrefix("-"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0") else {
            return false
        }
        if trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return false
        }
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty })
    }

    /// Parses `zipinfo -l -T` (or `unzip -Z -T`) lines.
    public static func parseZipInfoOutput(_ output: String, deduplicate: Bool = true) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var seen: Set<String> = []
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmedLine = rawLine.trimmingCharacters(in: .newlines)
            let stripped = trimmedLine.trimmingCharacters(in: .whitespaces)
            guard !stripped.isEmpty,
                  !stripped.hasPrefix("Archive:"),
                  !stripped.hasPrefix("Zip file size:"),
                  stripped.range(of: #"^\d+\s+files?,\s+.*\buncompressed\b.*\bcompressed"#, options: .regularExpression) == nil else { continue }
            let cols = stripped.split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace).map(String.init)
            // zipinfo -l -T columns: perms, version, fs, uncompSize, kind, compSize, method, YYYYMMDD.HHMMSS, name...
            guard cols.count >= 9,
                  let firstPerm = cols[0].first,
                  (firstPerm == "-" || firstPerm == "d" || firstPerm == "l" || firstPerm == "?"),
                  let sizeBytes = UInt64(cols[3]) else { continue }
            let perms = cols[0]
            let timestamp = cols[7]
            let rawPath = cols[8]
            guard !rawPath.isEmpty else { continue }
            if deduplicate {
                guard seen.insert(rawPath).inserted else { continue }
            }
            let isDir = perms.hasPrefix("d") || rawPath.hasSuffix("/")
            let isSymlink = perms.hasPrefix("l")
            entries.append(ArchiveEntry(
                id: "\(rawPath)#\(entries.count)",
                path: rawPath,
                sizeBytes: sizeBytes,
                isDirectory: isDir,
                isSymbolicLink: isSymlink,
                modifiedText: timestamp
            ))
        }
        return entries
    }

    /// Parses `tar -tvf` lines.
    public static func parseTarVerboseOutput(_ output: String, deduplicate: Bool = true) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var seen: Set<String> = []
        for rawLine in output.components(separatedBy: .newlines) {
            let stripped = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !stripped.isEmpty else { continue }
            // Example: -rw-r--r--  0 user   staff    1234 Dec 13 18:00 path/to/file
            let cols = rawLine.trimmingCharacters(in: .newlines)
                .split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
                .map(String.init)
            guard cols.count >= 9, let sizeBytes = UInt64(cols[4]) else { continue }
            let perms = cols[0]
            let dateStr = "\(cols[5]) \(cols[6]) \(cols[7])"
            var rawPath = cols[8]
            let isSymlink = perms.hasPrefix("l")
            let isHardLink = perms.hasPrefix("h")
            if isSymlink, let linkSplit = rawPath.range(of: " -> ") {
                rawPath = String(rawPath[..<linkSplit.lowerBound])
            } else if isHardLink, let hardSplit = rawPath.range(of: " link to ") {
                rawPath = String(rawPath[..<hardSplit.lowerBound])
            }
            if rawPath.hasPrefix("./") && rawPath.count > 2 {
                rawPath = String(rawPath.dropFirst(2))
            }
            guard !rawPath.isEmpty, rawPath != ".", rawPath != "./" else { continue }
            if deduplicate {
                guard seen.insert(rawPath).inserted else { continue }
            }
            let isDir = perms.hasPrefix("d") || rawPath.hasSuffix("/")
            entries.append(ArchiveEntry(
                id: "\(rawPath)#\(entries.count)",
                path: rawPath,
                sizeBytes: sizeBytes,
                isDirectory: isDir,
                isSymbolicLink: isSymlink || isHardLink,
                modifiedText: dateStr
            ))
        }
        return entries
    }

    public static func listEntries(archiveURL: URL) -> Result<[ArchiveEntry], Error> {
        listEntriesInternal(archiveURL: archiveURL, deduplicate: true, sortEntries: true)
    }

    /// Strict non-deduplicated archive listing used for security validation prior to extraction.
    public static func listEntriesStrict(archiveURL: URL) -> Result<[ArchiveEntry], Error> {
        listEntriesInternal(archiveURL: archiveURL, deduplicate: false, sortEntries: false)
    }

    private static func listEntriesInternal(
        archiveURL: URL,
        deduplicate: Bool,
        sortEntries: Bool
    ) -> Result<[ArchiveEntry], Error> {
        guard let format = ArchiveFormat.detectFormat(for: archiveURL) else {
            return .failure(ArchivePeekError.unsupportedFormat(archiveURL.lastPathComponent))
        }
        let res: (exitCode: Int32, stdoutData: Data, stderr: String, truncated: Bool)
        switch format {
        case .zip:
            let safeArchivePath = infoZipArchiveArgument(for: archiveURL)
            res = runCommand(executable: "/usr/bin/zipinfo", arguments: ["-l", "-T", safeArchivePath], maxOutputBytes: 16 * 1024 * 1024)
        case .tar:
            res = runCommand(executable: "/usr/bin/tar", arguments: ["-tvf", archiveURL.path], maxOutputBytes: 16 * 1024 * 1024)
        }
        if res.truncated {
            return .failure(ArchivePeekError.commandFailed(OmniL10n.loc("归档文件条目过多，已超出安全预览上限")))
        }
        let stdout = String(data: res.stdoutData, encoding: .utf8) ?? String(decoding: res.stdoutData, as: UTF8.self)
        if format == .tar && res.exitCode != 0 {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(ArchivePeekError.commandFailed(msg.isEmpty ? OmniL10n.loc("无法读取压缩包内容") : msg))
        }
        // zipinfo returns exit code 1 when archive is empty; exit >= 2 indicates error/corruption
        if format == .zip && (res.exitCode >= 2 || (res.exitCode != 0 && stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(ArchivePeekError.commandFailed(msg.isEmpty ? OmniL10n.loc("无法读取压缩包内容") : msg))
        }
        let entries = (format == .zip)
            ? parseZipInfoOutput(stdout, deduplicate: deduplicate)
            : parseTarVerboseOutput(stdout, deduplicate: deduplicate)
        if !sortEntries {
            return .success(entries)
        }
        return .success(entries.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory && !$1.isDirectory }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        })
    }

    public static func readEntryData(
        archiveURL: URL,
        entryPath: String,
        maxBytes: Int = 2 * 1024 * 1024
    ) -> Result<Data, Error> {
        guard let format = ArchiveFormat.detectFormat(for: archiveURL) else {
            return .failure(ArchivePeekError.unsupportedFormat(archiveURL.lastPathComponent))
        }
        guard isSafeEntryPath(entryPath) else {
            return .failure(ArchivePeekError.unsafeEntryPath(entryPath))
        }

        let res: (exitCode: Int32, stdoutData: Data, stderr: String, truncated: Bool)
        switch format {
        case .zip:
            // Escape glob characters for Info-ZIP archive path & member pattern literal matching
            let safeArchivePath = infoZipArchiveArgument(for: archiveURL)
            let escapedMember = escapeZipPattern(entryPath)
            res = runCommand(executable: "/usr/bin/unzip", arguments: ["-P", "", "-p", safeArchivePath, escapedMember], maxOutputBytes: maxBytes + 1)
        case .tar:
            let escapedMember = escapeTarMemberGlob(entryPath)
            res = runCommand(executable: "/usr/bin/tar", arguments: ["-xOf", archiveURL.path, "--", escapedMember], maxOutputBytes: maxBytes + 1)
        }
        if res.truncated || res.stdoutData.count > maxBytes {
            return .failure(ArchivePeekError.entryTooLarge(UInt64(max(res.stdoutData.count, maxBytes))))
        }
        if res.exitCode != 0 {
            let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(ArchivePeekError.commandFailed(err.isEmpty ? OmniL10n.loc("读取压缩包条目失败") : err))
        }
        return .success(res.stdoutData)
    }

    public static func extractSingleEntry(
        archiveURL: URL,
        entryPath: String,
        to destinationURL: URL
    ) -> Result<URL, Error> {
        let maxExtractBytes = 256 * 1024 * 1024
        switch readEntryData(archiveURL: archiveURL, entryPath: entryPath, maxBytes: maxExtractBytes) {
        case .failure(let error):
            return .failure(error)
        case .success(let data):
            do {
                try data.write(to: destinationURL, options: .atomic)
                return .success(destinationURL)
            } catch {
                return .failure(error)
            }
        }
    }

    private static func infoZipArchiveArgument(for url: URL) -> String {
        let dir = url.deletingLastPathComponent().path
        let escapedFile = escapeInfoZipGlob(url.lastPathComponent)
        return (dir as NSString).appendingPathComponent(escapedFile)
    }

    private static func escapeInfoZipGlob(_ fileName: String) -> String {
        var out = ""
        for ch in fileName {
            switch ch {
            case "[": out.append("[[]")
            case "*": out.append("[*]")
            case "?": out.append("[?]")
            default: out.append(ch)
            }
        }
        return out
    }

    private static func escapeZipPattern(_ path: String) -> String {
        var out = ""
        for ch in path {
            if ch == "[" || ch == "]" || ch == "*" || ch == "?" {
                out.append("\\")
            }
            out.append(ch)
        }
        return out
    }

    private static func escapeTarMemberGlob(_ path: String) -> String {
        var out = ""
        for ch in path {
            if ch == "\\" || ch == "[" || ch == "]" || ch == "*" || ch == "?" {
                out.append("\\")
            }
            out.append(ch)
        }
        return out
    }

    private static func runCommand(
        executable: String,
        arguments: [String],
        maxOutputBytes: Int,
        timeoutSeconds: TimeInterval = 15
    ) -> (exitCode: Int32, stdoutData: Data, stderr: String, truncated: Bool) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["LC_CTYPE"] = "UTF-8"
        env["LC_TIME"] = "C"
        env["LANG"] = "en_US.UTF-8"
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        guard (try? proc.run()) != nil else {
            return (-1, Data(), OmniL10n.loc("进程启动失败"), false)
        }

        let lock = NSLock()
        var finished = false
        var timedOut = false
        let timeoutWork = DispatchWorkItem {
            lock.lock()
            let alreadyFinished = finished
            if !alreadyFinished { timedOut = true }
            lock.unlock()
            if !alreadyFinished && proc.isRunning {
                proc.terminate()
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutWork)

        var stderrData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        var stdoutData = Data()
        var wasTruncated = false
        let handle = stdoutPipe.fileHandleForReading
        while stdoutData.count < maxOutputBytes {
            let chunk = handle.readData(ofLength: min(65_536, maxOutputBytes - stdoutData.count))
            if chunk.isEmpty { break }
            stdoutData.append(chunk)
        }
        if stdoutData.count >= maxOutputBytes {
            wasTruncated = true
            try? handle.close()
            if proc.isRunning {
                proc.terminate()
            }
        }
        group.wait()
        proc.waitUntilExit()
        lock.lock()
        finished = true
        let didTimeout = timedOut
        lock.unlock()
        timeoutWork.cancel()

        if didTimeout {
            return (-1, Data(), OmniL10n.loc("读取压缩包超时"), false)
        }
        return (proc.terminationStatus, stdoutData, String(data: stderrData, encoding: .utf8) ?? "", wasTruncated)
    }
}
