import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct DevToolsView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    @State private var selectedTool: DevToolKind = .json

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(DevToolKind.allCases) { tool in
                    let selected = selectedTool == tool
                    Button {
                        selectedTool = tool
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: tool.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? Color.accentColor : .secondary)
                                .frame(width: 18)
                            Text(tool.title)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.15) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(12)
            .frame(width: 188)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTool {
                    case .json: JSONToolPane()
                    case .encoder: EncoderToolPane()
                    case .jwt: JWTToolPane()
                    case .timestamp: TimestampToolPane()
                    case .generator: GeneratorToolPane()
                    case .hash: HashToolPane()
                    case .regex: RegexToolPane()
                    case .diff: DiffToolPane()
                    case .cron: CronToolPane()
                    }
                }
                .padding(16)
            }
        }
    }
}

// MARK: - 1. JSON
struct JSONToolPane: View {
    @State private var input: String
    @State private var output = ""
    @State private var errorMsg: String?
    @State private var isValidJSON = false
    @State private var indent = 2
    @State private var sortedKeys = true
    @State private var jsonMode = 0 // 0: 格式化 / 校验, 1: 生成模型代码
    @State private var modelTarget: JSONModelTarget = .swiftCodable
    @State private var rootModelName = "RootModel"

    init(initialInput: String? = nil) {
        let raw = initialInput ?? ""
        _input = State(initialValue: raw)
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            do {
                _output = State(initialValue: try DevToolsEngine.formatJSON(raw, indentSpaces: 2, sortedKeys: true))
                _errorMsg = State(initialValue: nil)
                _isValidJSON = State(initialValue: true)
            } catch {
                _output = State(initialValue: "")
                _errorMsg = State(initialValue: error.localizedDescription)
                _isValidJSON = State(initialValue: false)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniSegmentedControl(
                    options: [(0, OmniL10n.loc("格式化")), (1, OmniL10n.loc("生成模型"))],
                    selection: $jsonMode
                )
                .onChange(of: jsonMode) { _, _ in runPrimaryAction() }

                if jsonMode == 0 {
                    OmniSegmentedControl(
                        options: [(2, OmniL10n.loc("2 空格")), (4, OmniL10n.loc("4 空格"))],
                        selection: $indent
                    )
                    .onChange(of: indent) { _, _ in runFormat() }

                    OmniPillToggle(title: OmniL10n.loc("排序 Key"), isOn: $sortedKeys, systemImage: "arrow.up.arrow.down")
                        .onChange(of: sortedKeys) { _, _ in runFormat() }

                    OmniActionButton(title: OmniL10n.loc("格式化"), systemImage: "wand.and.stars", role: .primary) { runFormat() }
                    OmniActionButton(title: OmniL10n.loc("压缩"), role: .secondary) { runMinify() }
                    OmniActionButton(title: OmniL10n.loc("转义"), role: .secondary) {
                        output = DevToolsEngine.jsonEscape(input)
                        errorMsg = nil
                        isValidJSON = false
                    }
                    OmniActionButton(title: OmniL10n.loc("反转义"), role: .secondary) {
                        do {
                            output = try DevToolsEngine.jsonUnescape(input)
                            errorMsg = nil
                            isValidJSON = false
                        } catch {
                            errorMsg = error.localizedDescription
                            isValidJSON = false
                        }
                    }
                } else {
                    OmniSegmentedControl(
                        options: JSONModelTarget.allCases.map { ($0, $0.title) },
                        selection: $modelTarget
                    )
                    .onChange(of: modelTarget) { _, _ in runGenerateModel() }

                    HStack(spacing: 5) {
                        Text(OmniL10n.loc("根类型"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        TextField("RootModel", text: $rootModelName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 120)
                            .onChange(of: rootModelName) { _, _ in runGenerateModel() }
                    }
                }

                Spacer()
                if isValidJSON && errorMsg == nil && !output.isEmpty {
                    OmniBadge(
                        text: jsonMode == 0 ? OmniL10n.loc("JSON 合法") : modelTarget.title,
                        color: jsonMode == 0 ? .green : .cyan,
                        showDot: true
                    )
                }
            }

            if let errorMsg, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("输入 JSON"), text: $input, language: .json, placeholder: "{\"hello\": \"omnikit\"}")
                    .onChange(of: input) { _, _ in runPrimaryAction() }
                OmniCodeViewer(
                    title: jsonMode == 0 ? OmniL10n.loc("输出结果") : OmniL10n.locf("生成 %@ 模型", "\(modelTarget.title)"),
                    text: output,
                    language: jsonMode == 0 ? .json : .plain
                )
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
        .onAppear {
            if !input.isEmpty { runPrimaryAction() }
        }
    }

    private func runPrimaryAction() {
        if jsonMode == 0 {
            runFormat()
        } else {
            runGenerateModel()
        }
    }

    private func runFormat() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            output = ""
            errorMsg = nil
            isValidJSON = false
            return
        }
        do {
            output = try DevToolsEngine.formatJSON(input, indentSpaces: indent, sortedKeys: sortedKeys)
            errorMsg = nil
            isValidJSON = true
        } catch {
            errorMsg = error.localizedDescription
            isValidJSON = false
        }
    }

    private func runGenerateModel() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            output = ""
            errorMsg = nil
            isValidJSON = false
            return
        }
        do {
            let root = rootModelName.trimmingCharacters(in: .whitespacesAndNewlines)
            output = try JSONModelGenerator.generate(
                from: input,
                rootName: root.isEmpty ? "RootModel" : root,
                target: modelTarget
            )
            errorMsg = nil
            isValidJSON = true
        } catch {
            errorMsg = error.localizedDescription
            isValidJSON = false
        }
    }

    private func runMinify() {
        do {
            output = try DevToolsEngine.minifyJSON(input)
            errorMsg = nil
            isValidJSON = true
        } catch {
            errorMsg = error.localizedDescription
            isValidJSON = false
        }
    }
}

// MARK: - 2. Encoder (Base64 / URL / HTML / Unicode)
struct EncoderToolPane: View {
    @State private var rawText: String
    @State private var encodedText: String
    @State private var mode = 0
    @State private var urlSafeBase64 = false
    @State private var errorMsg: String?

    init(initialInput: String? = nil) {
        if let initial = initialInput?.trimmingCharacters(in: .whitespacesAndNewlines), !initial.isEmpty {
            if initial.contains("%"), let decoded = try? DevToolsEngine.urlDecode(initial), decoded != initial {
                _mode = State(initialValue: 1)
                _encodedText = State(initialValue: initial)
                _rawText = State(initialValue: decoded)
            } else if initial.contains("\\u") {
                _mode = State(initialValue: 3)
                _encodedText = State(initialValue: initial)
                _rawText = State(initialValue: DevToolsEngine.unicodeUnescape(initial))
            } else if let decoded = try? DevToolsEngine.base64Decode(initial), initial.count >= 8 {
                _mode = State(initialValue: 0)
                _encodedText = State(initialValue: initial)
                _rawText = State(initialValue: decoded)
            } else {
                _mode = State(initialValue: initial.hasPrefix("http") ? 1 : 0)
                _rawText = State(initialValue: initial)
                _encodedText = State(initialValue: initial.hasPrefix("http") ? DevToolsEngine.urlEncode(initial) : DevToolsEngine.base64Encode(initial))
            }
        } else {
            _rawText = State(initialValue: "")
            _encodedText = State(initialValue: "")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniSegmentedControl(
                    options: [(0, "Base64"), (1, "URL"), (2, OmniL10n.loc("HTML 实体")), (3, "Unicode \\u")],
                    selection: $mode
                )

                if mode == 0 {
                    OmniPillToggle(title: "URL-Safe", isOn: $urlSafeBase64)
                }

                Spacer()
                OmniActionButton(title: OmniL10n.loc("编码 →"), role: .primary) { encode() }
                OmniActionButton(title: OmniL10n.loc("← 解码"), role: .secondary) { decode() }
            }

            if let errorMsg {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("原文"), text: $rawText, showLineNumbers: false)
                OmniCodeEditor(title: OmniL10n.loc("编码结果"), text: $encodedText, showLineNumbers: false)
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
    }

    private func encode() {
        errorMsg = nil
        switch mode {
        case 0: encodedText = DevToolsEngine.base64Encode(rawText, urlSafe: urlSafeBase64)
        case 1: encodedText = DevToolsEngine.urlEncode(rawText)
        case 2: encodedText = DevToolsEngine.htmlEntityEncode(rawText)
        default: encodedText = DevToolsEngine.unicodeEscape(rawText)
        }
    }

    private func decode() {
        do {
            errorMsg = nil
            switch mode {
            case 0: rawText = try DevToolsEngine.base64Decode(encodedText)
            case 1: rawText = try DevToolsEngine.urlDecode(encodedText)
            case 2: rawText = DevToolsEngine.htmlEntityDecode(encodedText)
            default: rawText = DevToolsEngine.unicodeUnescape(encodedText)
            }
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

// MARK: - 3. JWT
struct JWTToolPane: View {
    @State private var token: String
    @State private var decoded: DevToolsEngine.DecodedJWT?
    @State private var claims: [DevToolsEngine.JWTClaimRow] = []
    @State private var errorMsg: String?

    init(initialInput: String? = nil) {
        _token = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(OmniL10n.loc("粘贴 JWT Token 本地解码 Header、Payload 与过期时间"))
                    .font(OmniFont.secondary)
                    .foregroundStyle(.secondary)
                Spacer()
                if let exp = decoded?.isExpired {
                    OmniBadge(text: exp ? OmniL10n.loc("已过期") : OmniL10n.loc("签名未过期"), color: exp ? .red : .green, showDot: true)
                }
            }

            OmniCodeEditor(title: "JWT Token", text: $token, showLineNumbers: false, placeholder: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...")
                .frame(height: 108)
                .onChange(of: token) { _, _ in parse() }

            if let errorMsg, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(spacing: 12) {
                OmniCodeViewer(title: "Header", text: decoded?.headerJSON ?? "", language: .json)
                OmniCodeViewer(title: "Payload", text: decoded?.payloadJSON ?? "", language: .json)
            }
            .frame(minHeight: 190, maxHeight: .infinity)

            if !claims.isEmpty {
                OmniCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(OmniL10n.loc("Claims 语义表"))
                            .font(OmniFont.secondaryMedium)
                            .foregroundStyle(.secondary)
                        ForEach(claims) { row in
                            HStack {
                                Text(row.key)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(width: 110, alignment: .leading)
                                Text(row.value)
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1)
                                    .textSelection(.enabled)
                                Spacer()
                                if let note = row.note {
                                    OmniBadge(text: note, color: .blue)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if !token.isEmpty { parse() }
        }
    }

    private func parse() {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            decoded = nil
            claims = []
            errorMsg = nil
            return
        }
        do {
            decoded = try DevToolsEngine.decodeJWT(trimmed)
            claims = DevToolsEngine.extractJWTClaims(trimmed)
            errorMsg = nil
        } catch {
            decoded = nil
            claims = []
            errorMsg = error.localizedDescription
        }
    }
}

// MARK: - 4. Timestamp
struct TimestampToolPane: View {
    @State private var tsInput: String
    @State private var dateInput = ""
    @State private var result: DevToolsEngine.TimestampConversion?
    @State private var relativeLabel = ""
    @State private var errorMsg: String?
    @State private var nowSeconds: Int64 = Int64(Date().timeIntervalSince1970)
    @State private var suppressDateChange = false
    @State private var suppressTSChange = false

    init(initialInput: String? = nil) {
        _tsInput = State(initialValue: initialInput ?? String(Int(Date().timeIntervalSince1970)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 12) {
                HStack(spacing: 10) {
                    Label(OmniL10n.loc("当前 Unix 时间戳"), systemImage: "clock.fill")
                        .font(OmniFont.bodyMedium)
                        .foregroundStyle(.blue)
                    Spacer()
                    Text("\(nowSeconds)")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .textSelection(.enabled)
                    CopyActionButton(title: OmniL10n.loc("复制秒"), valueToCopy: "\(nowSeconds)", compact: true)
                }
            }

            OmniCard(padding: 12) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        OmniTextField(placeholder: OmniL10n.loc("输入秒或毫秒时间戳…"), text: $tsInput)
                            .onChange(of: tsInput) { _, _ in
                                guard !suppressTSChange else {
                                    suppressTSChange = false
                                    return
                                }
                                convertTS()
                            }
                        OmniActionButton(title: OmniL10n.loc("时间戳 → 日期"), role: .primary) { convertTS() }
                        OmniActionButton(title: OmniL10n.loc("设为当前"), role: .secondary) {
                            tsInput = String(Int(Date().timeIntervalSince1970))
                            convertTS()
                        }
                    }

                    HStack(spacing: 8) {
                        OmniTextField(placeholder: OmniL10n.loc("输入日期 (2026-11-28 16:30:00 或 ISO8601)…"), text: $dateInput)
                            .onChange(of: dateInput) { _, _ in
                                guard !suppressDateChange else {
                                    suppressDateChange = false
                                    return
                                }
                            }
                        OmniActionButton(title: OmniL10n.loc("日期 → 时间戳"), role: .primary) { convertDate() }
                    }
                }
            }

            if let errorMsg {
                OmniBadge(text: errorMsg, color: .red)
            }

            if let r = result {
                OmniCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(OmniL10n.loc("转换结果"))
                                .font(OmniFont.secondaryMedium)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !relativeLabel.isEmpty {
                                OmniBadge(text: relativeLabel, color: .orange)
                            }
                        }
                        resultRow(OmniL10n.loc("Unix 秒 (s)"), "\(r.seconds)")
                        Divider().opacity(0.45)
                        resultRow(OmniL10n.loc("Unix 毫秒 (ms)"), "\(r.milliseconds)")
                        Divider().opacity(0.45)
                        resultRow(OmniL10n.loc("本地时间"), r.localFormatted)
                        Divider().opacity(0.45)
                        resultRow("ISO 8601 (UTC)", r.iso8601UTC)
                    }
                }
            }
        }
        .onAppear {
            convertTS()
        }
        .task {
            while !Task.isCancelled {
                nowSeconds = Int64(Date().timeIntervalSince1970)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func convertTS() {
        let trimmed = tsInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            result = nil
            relativeLabel = ""
            errorMsg = nil
            return
        }
        do {
            let res = try DevToolsEngine.timestampToDate(trimmed)
            result = res
            suppressDateChange = true
            dateInput = res.localFormatted
            relativeLabel = DevToolsEngine.relativeTimeDescription(from: Date(timeIntervalSince1970: TimeInterval(res.seconds)))
            errorMsg = nil
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func convertDate() {
        let trimmed = dateInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            result = nil
            relativeLabel = ""
            errorMsg = nil
            return
        }
        do {
            let res = try DevToolsEngine.dateToTimestamp(trimmed)
            result = res
            suppressTSChange = true
            tsInput = String(res.seconds)
            relativeLabel = DevToolsEngine.relativeTimeDescription(from: Date(timeIntervalSince1970: TimeInterval(res.seconds)))
            errorMsg = nil
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func resultRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(OmniFont.secondary)
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
            Spacer()
            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value, compact: true)
        }
    }
}

// MARK: - 5. UUID, NanoID & Password
struct GeneratorToolPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var idType = 0 // 0: UUID v4, 1: NanoID
    @State private var idCount = 5
    @State private var uppercaseUUID = false
    @State private var nanoIDLength = 21
    @State private var generatedIDs: [String] = []

    @State private var pwdLength = 20
    @State private var includeUpper = true
    @State private var includeDigits = true
    @State private var includeSymbols = true
    @State private var generatedPassword = ""

    var body: some View {
        let strength = DevToolsEngine.passwordStrengthScore(generatedPassword)
        HStack(alignment: .top, spacing: 12) {
            OmniCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        OmniSegmentedControl(
                            options: [(0, "UUID v4"), (1, "NanoID")],
                            selection: $idType
                        )
                        .onChange(of: idType) { _, _ in regenerateIDs() }

                        Spacer()

                        if idType == 0 {
                            OmniPillToggle(title: OmniL10n.loc("大写"), isOn: $uppercaseUUID)
                                .onChange(of: uppercaseUUID) { _, _ in regenerateIDs() }
                        }

                        OmniActionButton(title: OmniL10n.loc("生成"), systemImage: "arrow.clockwise", role: .primary) { regenerateIDs() }
                    }

                    HStack(spacing: 12) {
                        Stepper(OmniL10n.locf("数量：%@", "\(idCount)"), value: $idCount, in: 1...50)
                            .font(OmniFont.secondary)
                            .onChange(of: idCount) { _, _ in regenerateIDs() }
                        if idType == 1 {
                            Stepper(OmniL10n.locf("长度：%@", "\(nanoIDLength)"), value: $nanoIDLength, in: 6...64)
                                .font(OmniFont.secondary)
                                .onChange(of: nanoIDLength) { _, _ in regenerateIDs() }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(generatedIDs, id: \.self) { id in
                            HStack {
                                Text(id)
                                    .font(OmniFont.monoSmall)
                                    .textSelection(.enabled)
                                Spacer()
                                CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: id, compact: true)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                        }
                    }

                    if !generatedIDs.isEmpty {
                        CopyActionButton(title: OmniL10n.loc("复制全部"), valueToCopy: generatedIDs.joined(separator: "\n"))
                    }
                }
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(OmniL10n.loc("安全密码生成"))
                            .font(OmniFont.cardTitle)
                        Spacer()
                        OmniBadge(
                            text: OmniL10n.locf("强度：%@", "\(strength.label)"),
                            color: strength.score >= 4 ? .green : (strength.score >= 2 ? .orange : .red),
                            showDot: true
                        )
                    }

                    Stepper(OmniL10n.locf("长度：%@ 位", "\(pwdLength)"), value: $pwdLength, in: 6...64)
                        .font(OmniFont.secondary)
                        .onChange(of: pwdLength) { _, _ in regeneratePwd() }

                    HStack(spacing: 6) {
                        OmniPillToggle(title: "A-Z", isOn: $includeUpper)
                            .onChange(of: includeUpper) { _, _ in regeneratePwd() }
                        OmniPillToggle(title: "0-9", isOn: $includeDigits)
                            .onChange(of: includeDigits) { _, _ in regeneratePwd() }
                        OmniPillToggle(title: "!@#$", isOn: $includeSymbols)
                            .onChange(of: includeSymbols) { _, _ in regeneratePwd() }
                    }

                    HStack {
                        OmniActionButton(title: OmniL10n.loc("重新生成密码"), systemImage: "arrow.clockwise", role: .primary) { regeneratePwd() }
                        Spacer()
                        CopyActionButton(title: OmniL10n.loc("复制密码"), valueToCopy: generatedPassword)
                    }

                    Text(generatedPassword)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.insetFill(colorScheme)))
                        .textSelection(.enabled)
                }
            }
        }
        .onAppear {
            regenerateIDs()
            regeneratePwd()
        }
    }

    private func regenerateIDs() {
        if idType == 0 {
            generatedIDs = DevToolsEngine.generateUUIDs(count: idCount, uppercase: uppercaseUUID)
        } else {
            generatedIDs = DevToolsEngine.generateNanoIDs(count: idCount, length: nanoIDLength)
        }
    }

    private func regeneratePwd() {
        generatedPassword = DevToolsEngine.generatePassword(
            length: pwdLength,
            includeUppercase: includeUpper,
            includeLowercase: true,
            includeDigits: includeDigits,
            includeSymbols: includeSymbols
        )
    }
}

// MARK: - 6. Hash + HMAC + File Checksum
struct HashToolPane: View {
    @State private var input: String
    @State private var hmacKey = ""
    @State private var fileURL: URL?
    @State private var fileDigests: DevToolsEngine.HashDigests?
    @State private var textDigests = DevToolsEngine.computeHashes("")
    @State private var hmacDigest = ""
    @State private var isHashingFile = false

    init(initialInput: String? = nil) {
        _input = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        let digests = fileDigests ?? textDigests
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if isHashingFile {
                    ProgressView().controlSize(.small)
                    Text(OmniL10n.loc("正在计算文件摘要…"))
                        .font(OmniFont.secondary)
                        .foregroundStyle(.secondary)
                } else if let fileURL {
                    OmniBadge(text: OmniL10n.locf("文件校验：%@", "\(fileURL.lastPathComponent)"), color: .blue, showDot: true)
                    OmniActionButton(title: OmniL10n.loc("清除文件"), role: .secondary, height: 26) {
                        self.fileURL = nil
                        self.fileDigests = nil
                    }
                } else {
                    Text(OmniL10n.loc("输入文本实时计算，或选择本地文件校验 Checksum"))
                        .font(OmniFont.secondary)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                OmniActionButton(title: OmniL10n.loc("选择文件校验…"), systemImage: "doc", role: .secondary) { pickFileForHash() }
                    .disabled(isHashingFile)
            }

            if fileDigests == nil {
                OmniCodeEditor(title: OmniL10n.loc("输入文本"), text: $input, showLineNumbers: false)
                    .frame(height: 120)

                HStack(spacing: 8) {
                    Text(OmniL10n.loc("HMAC Secret（可选）："))
                        .font(OmniFont.secondary)
                        .foregroundStyle(.secondary)
                    OmniTextField(placeholder: OmniL10n.loc("输入密钥实时计算 HMAC-SHA256…"), text: $hmacKey)
                }
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    hashRow("MD5", digests.md5)
                    Divider().opacity(0.45)
                    hashRow("SHA-1", digests.sha1)
                    Divider().opacity(0.45)
                    hashRow("SHA-256", digests.sha256)
                    Divider().opacity(0.45)
                    hashRow("SHA-512", digests.sha512)
                    if !hmacKey.isEmpty && fileDigests == nil {
                        Divider().opacity(0.45)
                        hashRow("HMAC-256", hmacDigest)
                    }
                }
            }
        }
        .task(id: "\(input)\0\(hmacKey)") {
            let textSnapshot = input
            let keySnapshot = hmacKey
            let result = await Task.detached(priority: .userInitiated) { () -> (DevToolsEngine.HashDigests, String) in
                let d = DevToolsEngine.computeHashes(textSnapshot)
                let h = keySnapshot.isEmpty ? "" : DevToolsEngine.computeHMACSHA256(message: textSnapshot, key: keySnapshot)
                return (d, h)
            }.value
            guard !Task.isCancelled else { return }
            textDigests = result.0
            hmacDigest = result.1
        }
    }

    private func pickFileForHash() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            isHashingFile = true
            Task {
                do {
                    let computed = try await Task.detached(priority: .userInitiated) {
                        try DevToolsEngine.computeFileHashes(url: url)
                    }.value
                    fileURL = url
                    fileDigests = computed
                } catch {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("计算文件校验失败：%@", "\(error.localizedDescription)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: .red
                    )
                }
                isHashingFile = false
            }
        }
    }

    private func hashRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(OmniFont.secondaryMedium)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(OmniFont.monoSmall)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value, compact: true)
        }
    }
}

// MARK: - 7. Regex + Presets + Replace
struct RegexToolPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    @State private var pattern = ""
    @State private var sample: String
    @State private var replacement = ""
    @State private var showReplace = false
    @State private var caseInsensitive = false
    @State private var multiline = false
    @State private var matches: [DevToolsEngine.RegexMatchResult] = []
    @State private var replacedText: String?
    @State private var evalError: String?

    init(initialInput: String? = nil) {
        _sample = State(initialValue: initialInput ?? "")
    }

    private var regexTaskKey: String {
        "\(pattern)\0\(sample)\0\(replacement)\0\(showReplace)\0\(caseInsensitive)\0\(multiline)"
    }

    private let presets: [(title: String, pattern: String)] = [
        (OmniL10n.loc("邮箱"), #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#),
        ("URL", #"https?://[^\s/$.?#].[^\s]*"#),
        ("IPv4", #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#),
        (OmniL10n.loc("手机号(CN)"), #"1[3-9]\d{9}"#),
        (OmniL10n.loc("日期"), #"\d{4}-\d{2}-\d{2}"#),
        (OmniL10n.loc("中文"), #"[\u4e00-\u9fa5]+"#)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text(OmniL10n.loc("常用预设："))
                        .font(OmniFont.caption)
                        .foregroundStyle(.secondary)
                    ForEach(presets, id: \.title) { preset in
                        OmniActionButton(title: preset.title, role: .secondary, height: 26) {
                            pattern = preset.pattern
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                OmniTextField(placeholder: OmniL10n.loc("输入正则表达式…"), text: $pattern)
                OmniPillToggle(title: OmniL10n.loc("忽略大小写"), isOn: $caseInsensitive)
                OmniPillToggle(title: OmniL10n.loc("多行 ^$"), isOn: $multiline)
                OmniPillToggle(title: OmniL10n.loc("替换模式"), isOn: $showReplace)
                if let omniAskAI {
                    OmniActionButton(title: OmniL10n.loc("AI 解释/生成"), systemImage: "sparkles", role: .secondary, height: 28) {
                        let prompt = "Regex: \(pattern)\nSample:\n\(String(sample.prefix(600)))\nExplain this regex or suggest a pattern matching the sample."
                        omniAskAI(.generateCommand, prompt)
                    }
                }
            }

            if showReplace {
                HStack(spacing: 8) {
                    OmniTextField(placeholder: OmniL10n.loc("替换为（支持 $1, $2 捕获组）…"), text: $replacement)
                    if let replacedText, !pattern.isEmpty {
                        CopyActionButton(title: OmniL10n.loc("复制替换结果"), valueToCopy: replacedText)
                    }
                }
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("测试文本"), text: $sample)
                    .frame(minHeight: 280, maxHeight: .infinity)

                if showReplace, !pattern.isEmpty, let replacedText {
                    OmniCodeViewer(title: OmniL10n.loc("替换后输出"), text: replacedText)
                        .frame(minHeight: 280, maxHeight: .infinity)
                } else {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 8) {
                            if let evalError {
                                OmniBadge(text: evalError, color: .red)
                            } else {
                                HStack {
                                    Text(OmniL10n.loc("匹配结果"))
                                        .font(OmniFont.cardTitle)
                                    Spacer()
                                    OmniBadge(text: OmniL10n.locf("%@ 处", "\(matches.count)"), color: .blue)
                                }
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 8) {
                                        ForEach(matches, id: \.matchIndex) { m in
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text("#\(m.matchIndex): \(m.fullMatch)")
                                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                                if !m.groups.isEmpty {
                                                    Text(OmniL10n.locf("捕获组: %@", "\(m.groups.joined(separator: " | "))"))
                                                        .font(OmniFont.monoSmall)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RoundedRectangle(cornerRadius: 7).fill(OmniPalette.subtleSurface(colorScheme)))
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(minHeight: 280, maxHeight: .infinity)
                }
            }
        }
        .task(id: regexTaskKey) {
            let p = pattern
            let s = sample
            let rep = replacement
            let doReplace = showReplace
            let ci = caseInsensitive
            let ml = multiline

            guard !p.isEmpty else {
                matches = []
                replacedText = nil
                evalError = nil
                return
            }
            let outcome = await Task.detached(priority: .userInitiated) { () -> (matches: [DevToolsEngine.RegexMatchResult], replaced: String?, error: String?) in
                do {
                    let m = try DevToolsEngine.evaluateRegex(pattern: p, text: s, caseInsensitive: ci, multiline: ml)
                    let r = doReplace ? try? DevToolsEngine.regexReplace(pattern: p, text: s, replacement: rep, caseInsensitive: ci, multiline: ml) : nil
                    return (m, r, nil)
                } catch {
                    return ([], nil, error.localizedDescription)
                }
            }.value
            guard !Task.isCancelled else { return }
            matches = outcome.matches
            replacedText = outcome.replaced
            evalError = outcome.error
        }
    }
}

// MARK: - 8. Diff
struct DiffToolPane: View {
    @Environment(\.omniAskAI) private var omniAskAI
    @State private var leftText: String
    @State private var rightText = ""
    @State private var ignoreWhitespace = false
    @State private var lines: [DevToolsEngine.DiffLine] = []
    @State private var addedCount = 0
    @State private var removedCount = 0

    init(initialInput: String? = nil) {
        _leftText = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                OmniPillToggle(title: OmniL10n.loc("忽略行首尾空白"), isOn: $ignoreWhitespace)
                Spacer()
                OmniBadge(text: OmniL10n.locf("+%@ 新增", "\(addedCount)"), color: .green)
                OmniBadge(text: OmniL10n.locf("-%@ 删除", "\(removedCount)"), color: .red)
                if let omniAskAI, (!leftText.isEmpty || !rightText.isEmpty) {
                    OmniActionButton(title: OmniL10n.loc("AI 生成 Commit"), systemImage: "sparkles", role: .secondary, height: 24) {
                        let prompt = "Left:\n\(String(leftText.prefix(1200)))\n\nRight:\n\(String(rightText.prefix(1200)))\n\nWrite a concise Conventional Commit message and bullet changelog for this diff."
                        omniAskAI(.reviewCode, prompt)
                    }
                }
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("左侧原文"), text: $leftText)
                OmniCodeEditor(title: OmniL10n.loc("右侧新文"), text: $rightText)
            }
            .frame(height: 185)

            OmniCard(padding: 8) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(lines) { line in
                            HStack(spacing: 8) {
                                Text(prefixSymbol(line.kind))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(textColor(line.kind))
                                    .frame(width: 14)
                                Text(line.content)
                                    .font(OmniFont.monoSmall)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(rowBackground(line.kind))
                        }
                    }
                }
                .frame(minHeight: 190, maxHeight: .infinity)
            }
        }
        .task(id: "\(leftText)\0\(rightText)\0\(ignoreWhitespace)") {
            let lRaw = leftText
            let rRaw = rightText
            let trim = ignoreWhitespace
            let computed = await Task.detached(priority: .userInitiated) { () -> ([DevToolsEngine.DiffLine], Int, Int) in
                let l = trim ? lRaw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") : lRaw
                let r = trim ? rRaw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") : rRaw
                let diff = DevToolsEngine.diffLines(left: l, right: r)
                let add = diff.filter { $0.kind == .added }.count
                let rem = diff.filter { $0.kind == .removed }.count
                return (diff, add, rem)
            }.value
            guard !Task.isCancelled else { return }
            lines = computed.0
            addedCount = computed.1
            removedCount = computed.2
        }
    }

    private func prefixSymbol(_ kind: DevToolsEngine.DiffKind) -> String {
        switch kind {
        case .unchanged: return " "
        case .added: return "+"
        case .removed: return "-"
        }
    }

    private func textColor(_ kind: DevToolsEngine.DiffKind) -> Color {
        switch kind {
        case .unchanged: return .secondary
        case .added: return .green
        case .removed: return .red
        }
    }

    private func rowBackground(_ kind: DevToolsEngine.DiffKind) -> Color {
        switch kind {
        case .unchanged: return .clear
        case .added: return Color.green.opacity(0.12)
        case .removed: return Color.red.opacity(0.12)
        }
    }
}

// MARK: - 9. Cron
struct CronToolPane: View {
    @Environment(\.omniAskAI) private var omniAskAI
    @State private var expression: String
    @State private var evaluated: Result<DevToolsEngine.CronExplanation, Error>?

    init(initialInput: String? = nil) {
        _expression = State(initialValue: initialInput ?? "*/15 9-18 * * 1-5")
    }

    var body: some View {
        let presets = [
            (OmniL10n.loc("每 5 分钟"), "*/5 * * * *"),
            (OmniL10n.loc("每天凌晨 2 点"), "0 2 * * *"),
            (OmniL10n.loc("工作日早 9 点"), "0 9 * * 1-5"),
            (OmniL10n.loc("每周一上午 10 点"), "0 10 * * 1")
        ]

        VStack(alignment: .leading, spacing: 12) {
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    OmniTextField(placeholder: OmniL10n.loc("5 段 Cron 表达式 (分 时 日 月 周)"), text: $expression)

                    HStack(spacing: 8) {
                        ForEach(presets, id: \.1) { title, expr in
                            OmniActionButton(title: title, role: .secondary, height: 26) {
                                expression = expr
                            }
                        }
                        Spacer()
                        if let omniAskAI {
                            OmniActionButton(title: OmniL10n.loc("AI 解释"), systemImage: "sparkles", role: .secondary, height: 26) {
                                omniAskAI(.generateCommand, "Cron expression: \(expression)\nExplain this schedule concisely and note any timezone caveats.")
                            }
                        }
                    }
                }
            }

            if let evaluated {
                switch evaluated {
                case .failure(let err):
                    OmniBadge(text: err.localizedDescription, color: .red)
                case .success(let info):
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(OmniL10n.locf("执行规则：%@", "\(info.summary)"))
                                .font(.system(size: 14.5, weight: .semibold))
                            Divider().opacity(0.45)
                            Text(OmniL10n.loc("接下来 5 次触发时间："))
                                .font(OmniFont.secondary)
                                .foregroundStyle(.secondary)
                            ForEach(info.nextRuns, id: \.self) { run in
                                Text(run.formatted(date: .numeric, time: .standard))
                                    .font(OmniFont.mono)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .task(id: expression) {
            let expr = expression
            let res: Result<DevToolsEngine.CronExplanation, Error> = await Task.detached(priority: .userInitiated) {
                Result { try DevToolsEngine.explainCron(expr) }
            }.value
            guard !Task.isCancelled else { return }
            evaluated = res
        }
    }
}
