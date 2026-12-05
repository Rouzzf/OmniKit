import Foundation

public struct LANHTTPRequest: Sendable, Equatable {
    public let method: String
    public let path: String
    public let queryItems: [String: String]
    public let headers: [String: String]
    public let body: Data

    public init(
        method: String,
        path: String,
        queryItems: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method
        self.path = path
        self.queryItems = queryItems
        self.headers = headers
        self.body = body
    }
}

public struct LANUploadedFile: Sendable, Equatable {
    public let fileName: String
    public let data: Data

    public init(fileName: String, data: Data) {
        self.fileName = fileName
        self.data = data
    }
}

/// Pure HTTP & multipart/form-data parser + responsive mobile portal renderer for LAN QR file sharing.
public enum LANShareEngine {
    public static func parseHTTPRequest(_ raw: Data) -> LANHTTPRequest? {
        guard let headerEndRange = raw.range(of: Data("\r\n\r\n".utf8)) else {
            return nil
        }
        let headerData = raw[raw.startIndex..<headerEndRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let targetComps = URLComponents(string: rawTarget)
        let path = targetComps?.path ?? rawTarget
        var queryItems: [String: String] = [:]
        for item in targetComps?.queryItems ?? [] {
            queryItems[item.name] = item.value ?? ""
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
                let v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !k.isEmpty { headers[k] = v }
            }
        }

        let body = Data(raw[headerEndRange.upperBound...])
        return LANHTTPRequest(method: method, path: path, queryItems: queryItems, headers: headers, body: body)
    }

    public static func extractMultipartFiles(body: Data, contentType: String) -> [LANUploadedFile] {
        guard let boundaryRange = contentType.range(of: "boundary=", options: .caseInsensitive) else {
            return []
        }
        var boundary = String(contentType[boundaryRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if let semi = boundary.firstIndex(of: ";") {
            boundary = String(boundary[..<semi])
        }
        boundary = boundary.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        guard !boundary.isEmpty else { return [] }

        let delimiter = Data("--\(boundary)".utf8)
        let crlfcrlf = Data("\r\n\r\n".utf8)
        var results: [LANUploadedFile] = []

        var searchStart = body.startIndex
        while let partStart = body.range(of: delimiter, options: [], in: searchStart..<body.endIndex) {
            var afterDelim = partStart.upperBound
            if afterDelim + 2 <= body.endIndex,
               body[afterDelim] == 0x2D && body[afterDelim + 1] == 0x2D {
                break // "--" closing boundary
            }
            if afterDelim + 2 <= body.endIndex,
               body[afterDelim] == 0x0D && body[afterDelim + 1] == 0x0A {
                afterDelim += 2
            }

            guard let headerEnd = body.range(of: crlfcrlf, options: [], in: afterDelim..<body.endIndex) else {
                break
            }
            let partHeaderData = body[afterDelim..<headerEnd.lowerBound]
            let contentStart = headerEnd.upperBound

            guard let nextDelim = body.range(of: delimiter, options: [], in: contentStart..<body.endIndex) else {
                break
            }
            var contentEnd = nextDelim.lowerBound
            if contentEnd >= 2 && body[contentEnd - 2] == 0x0D && body[contentEnd - 1] == 0x0A {
                contentEnd -= 2
            }

            if let headerStr = String(data: partHeaderData, encoding: .utf8),
               let fileName = extractFilename(fromPartHeaders: headerStr),
               !fileName.isEmpty {
                let sanitized = sanitizeFileName(fileName)
                let fileData = Data(body[contentStart..<contentEnd])
                results.append(LANUploadedFile(fileName: sanitized, data: fileData))
            }

            searchStart = nextDelim.lowerBound
        }

        return results
    }

    public static func sanitizeFileName(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw.replacingOccurrences(of: "\\", with: "/")).lastPathComponent
        let cleaned = base.replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "upload_\(Int(Date().timeIntervalSince1970))" : cleaned
    }

    public static func mimeType(forFileName name: String) -> String {
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "txt", "md", "log": return "text/plain; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "zip": return "application/zip"
        case "mp4": return "video/mp4"
        default: return "application/octet-stream"
        }
    }

    public static func buildHTTPResponse(
        status: Int,
        statusText: String,
        contentType: String,
        extraHeaders: [(String, String)] = [],
        body: Data
    ) -> Data {
        var header = "HTTP/1.1 \(status) \(statusText)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n"
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"
        var out = Data(header.utf8)
        out.append(body)
        return out
    }

    public static func parseFormURLEncoded(_ body: Data) -> [String: String] {
        guard let str = String(data: body, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for pair in str.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let k = String(kv[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[0])
            let v = kv.count > 1
                ? (String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[1]))
                : ""
            result[k] = v
        }
        return result
    }

    public static func renderMobilePortalHTML(
        sharedFiles: [(id: String, name: String, sizeLabel: String)],
        sharedText: String,
        allowUpload: Bool,
        pinQuery: String,
        flashMessage: String? = nil
    ) -> String {
        let pinSuffix = pinQuery.isEmpty ? "" : "?pin=\(pinQuery)"
        let filesHTML: String
        if sharedFiles.isEmpty {
            filesHTML = OmniL10n.loc("<p class=\"muted\">Mac 端暂未添加下载文件</p>")
        } else {
            filesHTML = sharedFiles.map { file in
                OmniL10n.locf("<a class=\"file-row\" href=\"/download/%@%@\"><span>%@</span><span class=\"pill\">%@ · 下载</span></a>", "\(file.id)", "\(pinSuffix)", "\(escapeHTML(file.name))", "\(escapeHTML(file.sizeLabel))")
            }.joined(separator: "\n")
        }

        let textSection: String
        if !sharedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            textSection = """
            <div class="card">
              <h2>Mac 共享文本</h2>
              <pre id="sharedText">\(escapeHTML(sharedText))</pre>
              <button onclick="navigator.clipboard?.writeText(document.getElementById('sharedText').innerText)">复制文本</button>
            </div>
            """
        } else {
            textSection = ""
        }

        let uploadSection: String
        if allowUpload {
            uploadSection = """
            <div class="card">
              <h2>发送文件到 Mac</h2>
              <form action="/upload\(pinSuffix)" method="post" enctype="multipart/form-data">
                <input type="file" name="files" multiple required />
                <button type="submit">上传到 Mac 下载目录</button>
              </form>
            </div>
            <div class="card">
              <h2>发送文字到 Mac 剪贴板</h2>
              <form action="/text\(pinSuffix)" method="post">
                <textarea name="text" rows="3" placeholder="输入链接、验证码或文本…"></textarea>
                <button type="submit">发送到 Mac 剪贴板</button>
              </form>
            </div>
            """
        } else {
            uploadSection = ""
        }

        let flashHTML = flashMessage.map { "<div class=\"flash\">\(escapeHTML($0))</div>" } ?? ""

        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>OmniKit 局域网快传</title>
          <style>
            body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #0f1115; color: #f1f5f9; margin: 0; padding: 16px; }
            .wrap { max-width: 540px; margin: 0 auto; }
            h1 { font-size: 20px; margin: 4px 0 14px; }
            h2 { font-size: 14px; color: #94a3b8; margin: 0 0 10px; }
            .card { background: #181b22; border: 1px solid #2a303c; border-radius: 14px; padding: 14px; margin-bottom: 14px; }
            .file-row { display: flex; justify-content: space-between; align-items: center; padding: 10px 12px; background: #222631; color: #fff; text-decoration: none; border-radius: 10px; margin-bottom: 8px; gap: 10px; }
            .pill { font-size: 12px; color: #38bdf8; white-space: nowrap; }
            .muted { color: #64748b; font-size: 13px; margin: 0; }
            .flash { background: #14532d; color: #bbf7d0; border-radius: 10px; padding: 10px 12px; margin-bottom: 12px; font-size: 13px; }
            pre { background: #111318; padding: 10px; border-radius: 8px; overflow-x: auto; font-size: 13px; white-space: pre-wrap; word-break: break-all; }
            input[type=file], textarea { width: 100%; box-sizing: border-box; margin-bottom: 10px; background: #111318; color: #fff; border: 1px solid #2e3440; border-radius: 8px; padding: 10px; font-size: 14px; }
            button { width: 100%; background: #2563eb; color: #fff; border: 0; border-radius: 10px; padding: 11px; font-size: 14px; font-weight: 600; cursor: pointer; }
          </style>
        </head>
        <body>
          <div class="wrap">
            <h1>OmniKit 局域网快传</h1>
            \(flashHTML)
            <div class="card">
              <h2>来自 Mac 的文件（\(sharedFiles.count)）</h2>
              \(filesHTML)
            </div>
            \(textSection)
            \(uploadSection)
          </div>
        </body>
        </html>
        """
    }

    public static func renderPINPromptHTML(invalidAttempt: Bool = false) -> String {
        let errorBanner = invalidAttempt ? OmniL10n.loc("<p style=\"color:#f87171;\">访问 PIN 不正确，请重试</p>") : ""
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>OmniKit 访问验证</title>
          <style>
            body { font-family: -apple-system, sans-serif; background: #0f1115; color: #f8fafc; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
            .box { background: #181b22; border: 1px solid #2a303c; border-radius: 16px; padding: 24px; width: 300px; text-align: center; }
            input { width: 100%; box-sizing: border-box; padding: 12px; border-radius: 10px; border: 1px solid #334155; background: #111318; color: #fff; font-size: 18px; text-align: center; letter-spacing: 6px; margin: 12px 0; }
            button { width: 100%; padding: 11px; border-radius: 10px; border: 0; background: #2563eb; color: #fff; font-size: 14px; font-weight: 600; }
          </style>
        </head>
        <body>
          <div class="box">
            <h3>输入 Mac 屏幕上的 4 位 PIN</h3>
            \(errorBanner)
            <form action="/auth" method="post">
              <input name="pin" type="tel" maxlength="8" placeholder="0000" required />
              <button type="submit">进入快传页面</button>
            </form>
          </div>
        </body>
        </html>
        """
    }

    private static func extractFilename(fromPartHeaders headerStr: String) -> String? {
        for line in headerStr.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-disposition:") {
                if let range = line.range(of: "filename=\"") {
                    let tail = line[range.upperBound...]
                    if let endQuote = tail.firstIndex(of: "\"") {
                        return String(tail[..<endQuote])
                    }
                }
            }
        }
        return nil
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
