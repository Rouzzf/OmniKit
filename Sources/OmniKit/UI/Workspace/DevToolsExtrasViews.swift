import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 10. Number Base Converter
struct NumberBaseToolPane: View {
    var appState: AppState? = nil
    @State private var input: String
    @State private var base: Int = 10
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        let initial = initialInput?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _input = State(initialValue: initial)
        if initial.lowercased().hasPrefix("0x") {
            _base = State(initialValue: 16)
        } else if initial.lowercased().hasPrefix("0b") {
            _base = State(initialValue: 2)
        }
    }

    var body: some View {
        let result = DevToolsExtrasEngine.convertNumberBase(input, fromBase: base)
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 12) {
                HStack(spacing: 10) {
                    OmniSegmentedControl(
                        options: [(2, "BIN (2)"), (8, "OCT (8)"), (10, "DEC (10)"), (16, "HEX (16)")],
                        selection: $base
                    )
                    OmniTextField(placeholder: OmniL10n.loc("输入数值（如 255、0xFF、11111111）…"), text: $input)
                }
            }

            if let res = result {
                OmniCard {
                    VStack(alignment: .leading, spacing: 12) {
                        baseRow(OmniL10n.loc("十进制 (DEC)"), res.decimal)
                        Divider().opacity(0.45)
                        baseRow(OmniL10n.loc("十六进制 (HEX)"), res.hex)
                        Divider().opacity(0.45)
                        baseRow(OmniL10n.loc("二进制 (BIN)"), res.binary)
                        Divider().opacity(0.45)
                        baseRow(OmniL10n.loc("八进制 (OCT)"), res.octal)
                        Divider().opacity(0.45)
                        baseRow(OmniL10n.loc("ASCII 字符"), res.asciiPreview)
                    }
                }
            } else if !input.trimmingCharacters(in: .whitespaces).isEmpty {
                OmniBadge(text: OmniL10n.loc("输入数值与所选进制不匹配"), color: .red)
            } else {
                OmniEmptyState(icon: "number", title: OmniL10n.loc("输入任意整数实时转换"), subtitle: OmniL10n.loc("支持 2 / 8 / 10 / 16 进制互转及 ASCII 码查看"))
            }
        }
        .onAppear {
            consumeInbox()
        }
        .onChange(of: appState?.toolInboxRevision(for: .devNumberBase) ?? 0) { _, _ in
            consumeInbox()
        }
    }

    private func consumeInbox() {
        guard let appState else { return }
        let rev = appState.toolInboxRevision(for: .devNumberBase)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        if let incoming = appState.latestToolInput(for: .devNumberBase)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !incoming.isEmpty {
            input = incoming
            if incoming.lowercased().hasPrefix("0x") { base = 16 }
            else if incoming.lowercased().hasPrefix("0b") { base = 2 }
        }
    }

    private func baseRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
            Spacer()
            if value != "—" {
                CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value)
            }
        }
    }
}

// MARK: - 11. Format Converter (JSON <-> YAML <-> Properties)
struct FormatConvertToolPane: View {
    var appState: AppState? = nil
    @State private var sourceFormat: DevToolsExtrasEngine.ConfigFormat = .json
    @State private var targetFormat: DevToolsExtrasEngine.ConfigFormat = .yaml
    @State private var input: String
    @State private var output = ""
    @State private var errorMsg: String?
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        _input = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                OmniSegmentedControl(
                    options: DevToolsExtrasEngine.ConfigFormat.allCases.map { ($0, $0.rawValue) },
                    selection: $sourceFormat
                )

                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)

                OmniSegmentedControl(
                    options: DevToolsExtrasEngine.ConfigFormat.allCases.map { ($0, $0.rawValue) },
                    selection: $targetFormat
                )

                OmniActionButton(title: OmniL10n.loc("立即转换"), role: .primary) { convert() }
                    .keyboardShortcut(.return, modifiers: .command)
                Spacer()
            }

            if let errorMsg {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.locf("输入 %@", "\(sourceFormat.rawValue)"), text: $input, language: syntaxLang(for: sourceFormat))
                OmniCodeViewer(title: OmniL10n.locf("输出 %@", "\(targetFormat.rawValue)"), text: output, language: syntaxLang(for: targetFormat))
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
        .onAppear {
            consumeInbox()
            if !input.isEmpty { convert() }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devFormatConvert) ?? 0) { _, _ in
            consumeInbox()
        }
        .task(id: "\(input)\0\(sourceFormat.rawValue)\0\(targetFormat.rawValue)") {
            let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                output = ""
                errorMsg = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            convert()
        }
    }

    private func consumeInbox() {
        guard let appState else { return }
        let rev = appState.toolInboxRevision(for: .devFormatConvert)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        if let incoming = appState.latestToolInput(for: .devFormatConvert),
           !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            input = incoming
            convert()
        }
    }

    private func syntaxLang(for format: DevToolsExtrasEngine.ConfigFormat) -> OmniSyntaxLanguage {
        switch format {
        case .json: return .json
        case .yaml: return .yaml
        case .properties: return .properties
        }
    }

    private func convert() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            output = ""
            errorMsg = nil
            return
        }
        do {
            output = try DevToolsExtrasEngine.convertConfig(trimmed, from: sourceFormat, to: targetFormat)
            errorMsg = nil
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

// MARK: - 12. QR Code Generator & Decoder
struct QRCodeToolPane: View {
    var appState: AppState? = nil
    @State private var input: String
    @State private var qrCGImage: CGImage?
    @State private var decodedResults: [String] = []
    @State private var isDropTargeted = false
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        _input = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("输入生成二维码的文本或 URL"), text: $input)
                    .frame(height: 220)

                OmniCard(padding: 14) {
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 24))
                            .foregroundStyle(isDropTargeted ? .blue : .secondary)
                        Text(OmniL10n.loc("拖拽包含二维码的图片到此处离线识别，或点击选择"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        OmniActionButton(title: OmniL10n.loc("选择二维码图片…"), systemImage: "photo", role: .secondary, height: 26) {
                            pickImageForQRDecode()
                        }

                        if !decodedResults.isEmpty {
                            Divider()
                            ForEach(Array(decodedResults.enumerated()), id: \.offset) { _, text in
                                HStack {
                                    Text(text)
                                        .font(.system(size: 12, design: .monospaced))
                                        .textSelection(.enabled)
                                    Spacer()
                                    CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: text)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                                let rawURL: URL?
                                if let data = item as? Data {
                                    rawURL = URL(dataRepresentation: data, relativeTo: nil)
                                } else if let direct = item as? URL {
                                    rawURL = direct
                                } else {
                                    rawURL = nil
                                }
                                if let rawURL {
                                    let normalized = (rawURL as NSURL).filePathURL ?? rawURL.standardizedFileURL
                                    Task { @MainActor in
                                        let res = await Task.detached(priority: .userInitiated) {
                                            DevToolsExtrasEngine.decodeQRCode(from: normalized)
                                        }.value
                                        decodedResults = res
                                        if res.isEmpty {
                                            ToastHUDController.shared.show(message: OmniL10n.loc("未识别到二维码"), symbol: "qrcode.viewfinder", accent: .orange)
                                        }
                                    }
                                }
                            }
                        }
                        return true
                    }
                }
            }

            OmniCard(padding: 16) {
                VStack(spacing: 12) {
                    if let qrCGImage {
                        Image(nsImage: NSImage(cgImage: qrCGImage, size: NSSize(width: 240, height: 240)))
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 240, height: 240)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        HStack(spacing: 10) {
                            OmniActionButton(title: OmniL10n.loc("复制图片"), systemImage: "doc.on.doc", role: .primary) {
                                let rep = NSBitmapImageRep(cgImage: qrCGImage)
                                if let png = rep.representation(using: .png, properties: [:]) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setData(png, forType: .png)
                                    ToastHUDController.shared.show(message: OmniL10n.loc("已复制二维码图片"), symbol: "qrcode", accent: .green)
                                }
                            }

                            OmniActionButton(title: OmniL10n.loc("保存 PNG"), systemImage: "square.and.arrow.down", role: .secondary) {
                                saveQRCode(qrCGImage)
                            }
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 46))
                                .foregroundStyle(.tertiary)
                            Text(OmniL10n.loc("在左侧输入内容生成二维码"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 240, height: 280)
                    }
                }
            }
        }
        .onAppear {
            if let appState {
                let rev = appState.toolInboxRevision(for: .devQRCode)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devQRCode), !s.isEmpty { input = s }
                }
            }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devQRCode) ?? 0) { _, _ in
            if let appState {
                let rev = appState.toolInboxRevision(for: .devQRCode)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devQRCode), !s.isEmpty { input = s }
                }
            }
        }
        .task(id: input) {
            let text = input
            if text.isEmpty {
                qrCGImage = nil
                return
            }
            let generated = await Task.detached(priority: .userInitiated) {
                DevToolsExtrasEngine.generateQRCode(text: text, pixelSize: 480)
            }.value
            guard !Task.isCancelled else { return }
            qrCGImage = generated
        }
    }

    private func pickImageForQRDecode() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                let res = await Task.detached(priority: .userInitiated) {
                    DevToolsExtrasEngine.decodeQRCode(from: url)
                }.value
                decodedResults = res
                if res.isEmpty {
                    ToastHUDController.shared.show(message: OmniL10n.loc("未识别到二维码"), symbol: "qrcode.viewfinder", accent: .orange)
                }
            }
        }
    }

    private func saveQRCode(_ cgImage: CGImage) {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "OmniKit_QRCode.png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try png.write(to: url, options: .atomic)
                ToastHUDController.shared.show(message: OmniL10n.loc("已保存二维码"), symbol: "square.and.arrow.down", accent: .green)
            } catch {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("保存失败：%@", "\(error.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            }
        }
    }
}

// MARK: - 13. Color Lab & Shades
struct ColorLabToolPane: View {
    var appState: AppState? = nil
    @State private var hexInput: String
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        _hexInput = State(initialValue: initialInput ?? "#3B82F6")
    }

    var body: some View {
        let info = DevToolsExtrasEngine.inspectColor(hex: hexInput)
        VStack(alignment: .leading, spacing: 14) {
            OmniCard(padding: 12) {
                HStack(spacing: 12) {
                    if let info {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(hex: info.hex))
                            .frame(width: 30, height: 30)
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
                    }
                    OmniTextField(placeholder: OmniL10n.loc("输入 HEX 色值（如 #3B82F6 或 #F60）"), text: $hexInput)
                }
            }

            if let info {
                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            CopyActionButton(title: info.hex, valueToCopy: info.hex)
                            CopyActionButton(title: info.rgb, valueToCopy: info.rgb)
                            CopyActionButton(title: info.hsl, valueToCopy: info.hsl)
                            CopyActionButton(title: "SwiftUI", valueToCopy: info.swiftUI)
                            CopyActionButton(title: OmniL10n.loc("CSS 变量"), valueToCopy: info.cssVar)
                        }

                        Divider().opacity(0.45)

                        HStack(spacing: 16) {
                            Text(String(format: OmniL10n.loc("白底对比度 %.2f:1 (%@)"), info.contrastWhite, info.contrastWhite >= 4.5 ? OmniL10n.loc("WCAG AA 通过") : OmniL10n.loc("对比度偏低")))
                                .foregroundStyle(info.contrastWhite >= 4.5 ? .green : .orange)
                            Text(String(format: OmniL10n.loc("黑底对比度 %.2f:1 (%@)"), info.contrastBlack, info.contrastBlack >= 4.5 ? OmniL10n.loc("WCAG AA 通过") : OmniL10n.loc("对比度偏低")))
                                .foregroundStyle(info.contrastBlack >= 4.5 ? .green : .orange)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                    }
                }

                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(OmniL10n.loc("Tailwind 风格明暗色阶（点击色块复制 HEX）"))
                            .font(.system(size: 13, weight: .semibold))
                        HStack(spacing: 6) {
                            ForEach(info.scales) { step in
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(step.hex, forType: .string)
                                    ToastHUDController.shared.show(message: OmniL10n.locf("已复制 %@: %@", "\(step.weight)", "\(step.hex)"), symbol: "paintpalette.fill", accent: Color(hex: step.hex))
                                } label: {
                                    VStack(spacing: 5) {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color(hex: step.hex))
                                            .frame(height: 54)
                                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
                                        Text("\(step.weight)")
                                            .font(.system(size: 10.5, weight: .semibold))
                                        Text(step.hex)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                OmniBadge(text: OmniL10n.loc("请输入合法的 3/6 位十六进制色值"), color: .red)
            }
        }
        .onAppear {
            if let appState {
                let rev = appState.toolInboxRevision(for: .devColorLab)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devColorLab), !s.isEmpty { hexInput = s }
                }
            }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devColorLab) ?? 0) { _, _ in
            if let appState {
                let rev = appState.toolInboxRevision(for: .devColorLab)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devColorLab), !s.isEmpty { hexInput = s }
                }
            }
        }
    }
}

// MARK: - 14. Text Inspector & Case Converter
struct TextInspectorToolPane: View {
    var appState: AppState? = nil
    @State private var text: String
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        _text = State(initialValue: initialInput ?? "")
    }

    var body: some View {
        let stats = DevToolsExtrasEngine.analyzeText(text)
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 12) {
                HStack(spacing: 16) {
                    statItem(OmniL10n.loc("总字符"), "\(stats.totalChars)")
                    statItem(OmniL10n.loc("非空白"), "\(stats.nonWhitespaceChars)")
                    statItem(OmniL10n.loc("词数"), "\(stats.words)")
                    statItem(OmniL10n.loc("中文字符"), "\(stats.cjkChars)")
                    statItem(OmniL10n.loc("行数"), "\(stats.lines)")
                    statItem(OmniL10n.loc("UTF-8 字节"), "\(stats.utf8Bytes) B")
                    Spacer()
                }
            }

            OmniCodeEditor(title: OmniL10n.loc("文本内容"), text: $text)
                .frame(minHeight: 180, maxHeight: .infinity)

            OmniCard(padding: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(OmniL10n.loc("命名风格转换"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 115, maximum: 145), spacing: 8)], spacing: 8) {
                        ForEach(DevToolsExtrasEngine.TextCaseStyle.allCases) { style in
                            OmniActionButton(title: style.rawValue, role: .secondary, height: 26) {
                                text = DevToolsExtrasEngine.transformCase(text, style: style)
                            }
                        }
                    }

                    Divider().opacity(0.45)

                    Text(OmniL10n.loc("行处理工具"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        OmniActionButton(title: OmniL10n.loc("行去重"), role: .secondary, height: 26) {
                            text = DevToolsExtrasEngine.deduplicateLines(text)
                        }
                        OmniActionButton(title: OmniL10n.loc("A → Z 排序"), role: .secondary, height: 26) {
                            text = DevToolsExtrasEngine.sortLines(text, ascending: true)
                        }
                        OmniActionButton(title: OmniL10n.loc("Z → A 排序"), role: .secondary, height: 26) {
                            text = DevToolsExtrasEngine.sortLines(text, ascending: false)
                        }
                        OmniActionButton(title: OmniL10n.loc("去除空行"), role: .secondary, height: 26) {
                            text = DevToolsExtrasEngine.removeEmptyLines(text)
                        }
                        Spacer()
                        CopyActionButton(title: OmniL10n.loc("复制全文"), valueToCopy: text)
                    }
                }
            }
        }
        .onAppear {
            if let appState {
                let rev = appState.toolInboxRevision(for: .devTextInspector)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devTextInspector), !s.isEmpty { text = s }
                }
            }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devTextInspector) ?? 0) { _, _ in
            if let appState {
                let rev = appState.toolInboxRevision(for: .devTextInspector)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devTextInspector), !s.isEmpty { text = s }
                }
            }
        }
    }

    private func statItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
    }
}

// MARK: - 15. CIDR Subnet Calculator

struct SubnetToolPane: View {
    var appState: AppState? = nil
    @State private var input: String
    @State private var result: DevToolsExtrasEngine.SubnetInfo?
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        let initial = initialInput ?? "192.168.10.42/24"
        _input = State(initialValue: initial)
        _result = State(initialValue: DevToolsExtrasEngine.calculateIPv4Subnet(initial))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text(OmniL10n.loc("CIDR / IPv4 网段"))
                            .font(.system(size: 12.5, weight: .semibold))
                        OmniTextField(placeholder: OmniL10n.loc("例如 192.168.1.10/24 或 10.0.0.1 255.255.252.0"), text: $input)
                            .onChange(of: input) { _, v in
                                result = DevToolsExtrasEngine.calculateIPv4Subnet(v)
                            }
                    }

                    HStack(spacing: 6) {
                        Text(OmniL10n.loc("常用前缀："))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        ForEach(["192.168.1.0/24", "10.0.0.0/16", "172.16.0.0/28", "10.10.1.0/30", "192.168.1.1/32"], id: \.self) { sample in
                            OmniActionButton(title: sample, role: .secondary, height: 22) {
                                input = sample
                                result = DevToolsExtrasEngine.calculateIPv4Subnet(sample)
                            }
                        }
                    }
                }
            }

            if let info = result {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    kvCard(OmniL10n.loc("标准 CIDR"), info.cidr)
                    kvCard(OmniL10n.loc("网络地址 (Network)"), info.networkAddress)
                    kvCard(OmniL10n.loc("子网掩码 (Netmask)"), info.netmask)
                    kvCard(OmniL10n.loc("广播地址 (Broadcast)"), info.broadcastAddress)
                    kvCard(OmniL10n.loc("可用首主机 (First)"), info.firstHost)
                    kvCard(OmniL10n.loc("可用末主机 (Last)"), info.lastHost)
                    kvCard(OmniL10n.loc("通配掩码 (Wildcard)"), info.wildcardMask)
                    kvCard(OmniL10n.loc("地址总数 / 可用主机"), "\(info.totalAddresses) / \(info.usableHosts)")
                }

                OmniCard(padding: 13) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            OmniBadge(text: info.ipClass, color: .blue)
                            OmniBadge(text: info.isPrivate ? OmniL10n.loc("私网/保留地址 (RFC1918)") : OmniL10n.loc("公网可路由地址"), color: info.isPrivate ? .green : .orange)
                        }
                        Text(OmniL10n.locf("IP 二进制:   %@", "\(info.binaryIP)"))
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                        Text(OmniL10n.locf("掩码二进制: %@", "\(info.binaryMask)"))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            } else {
                OmniEmptyState(
                    icon: "network.badge.shield.half.filled",
                    title: OmniL10n.loc("请输入有效的 IPv4 / CIDR 格式"),
                    subtitle: OmniL10n.loc("支持 192.168.1.10/24、10.0.0.1/16 或带子网掩码 192.168.1.1 255.255.255.0")
                )
            }
        }
        .onAppear {
            if let appState {
                let rev = appState.toolInboxRevision(for: .devSubnet)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devSubnet)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        input = s
                        result = DevToolsExtrasEngine.calculateIPv4Subnet(s)
                    }
                }
            }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devSubnet) ?? 0) { _, _ in
            if let appState {
                let rev = appState.toolInboxRevision(for: .devSubnet)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devSubnet)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        input = s
                        result = DevToolsExtrasEngine.calculateIPv4Subnet(s)
                    }
                }
            }
        }
    }

    private func kvCard(_ title: String, _ value: String) -> some View {
        OmniCard(padding: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                }
                Spacer()
                CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value, compact: true)
            }
        }
    }
}

// MARK: - 16. Unix Chmod Permissions Calculator

struct ChmodToolPane: View {
    @State private var perms = DevToolsExtrasEngine.ChmodPermissions()
    @State private var octalText = "755"
    @State private var targetPath = "deploy.sh"
    @State private var isSyncingText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 14) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(OmniL10n.loc("八进制模式 (Octal)"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        OmniTextField(placeholder: "755", text: $octalText)
                            .frame(width: 110)
                            .onChange(of: octalText) { _, val in
                                guard !isSyncingText else { return }
                                if let parsed = DevToolsExtrasEngine.parseChmodOctal(val) {
                                    perms = parsed
                                }
                            }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(OmniL10n.loc("Unix 符号表示"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text(perms.symbolic)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundStyle(.cyan)
                                .textSelection(.enabled)
                            CopyActionButton(title: OmniL10n.loc("符号"), valueToCopy: perms.symbolic, compact: true)
                        }
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(["600", "644", "755", "775", "777"], id: \.self) { preset in
                            OmniActionButton(title: preset, role: .secondary, height: 24) {
                                if let p = DevToolsExtrasEngine.parseChmodOctal(preset) {
                                    perms = p
                                    syncOctalFromPerms()
                                }
                            }
                        }
                    }
                }
            }

            // 3x3 Permissions Matrix
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("角色"))
                            .frame(width: 110, alignment: .leading)
                        Text(OmniL10n.loc("读 (r = 4)")).frame(maxWidth: .infinity)
                        Text(OmniL10n.loc("写 (w = 2)")).frame(maxWidth: .infinity)
                        Text(OmniL10n.loc("执行 (x = 1)")).frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                    Divider().opacity(0.45)

                    permRow(OmniL10n.loc("所有者 (Owner)"), r: binding(\.ownerRead), w: binding(\.ownerWrite), x: binding(\.ownerExecute))
                    permRow(OmniL10n.loc("所属组 (Group)"), r: binding(\.groupRead), w: binding(\.groupWrite), x: binding(\.groupExecute))
                    permRow(OmniL10n.loc("其他人 (Other)"), r: binding(\.otherRead), w: binding(\.otherWrite), x: binding(\.otherExecute))

                    Divider().opacity(0.45)

                    HStack(spacing: 16) {
                        Text(OmniL10n.loc("特殊权限位："))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Toggle("SetUID (4)", isOn: binding(\.setUID))
                        Toggle("SetGID (2)", isOn: binding(\.setGID))
                        Toggle("Sticky (1)", isOn: binding(\.sticky))
                    }
                    .font(.system(size: 12))
                }
            }

            // Generated Command
            OmniCard(padding: 13) {
                HStack(spacing: 10) {
                    Text(OmniL10n.loc("目标路径"))
                        .font(.system(size: 12, weight: .medium))
                    OmniTextField(placeholder: "script.sh", text: $targetPath)
                        .frame(width: 180)
                    Spacer()
                    let cmd = perms.command(for: targetPath)
                    Text(cmd)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                    CopyActionButton(title: OmniL10n.loc("复制命令"), valueToCopy: cmd)
                }
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<DevToolsExtrasEngine.ChmodPermissions, Bool>) -> Binding<Bool> {
        Binding(
            get: { perms[keyPath: keyPath] },
            set: { val in
                perms[keyPath: keyPath] = val
                syncOctalFromPerms()
            }
        )
    }

    private func syncOctalFromPerms() {
        isSyncingText = true
        octalText = perms.effectiveOctal
        DispatchQueue.main.async { isSyncingText = false }
    }

    private func permRow(_ label: String, r: Binding<Bool>, w: Binding<Bool>, x: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 110, alignment: .leading)
            Toggle("", isOn: r).labelsHidden().frame(maxWidth: .infinity)
            Toggle("", isOn: w).labelsHidden().frame(maxWidth: .infinity)
            Toggle("", isOn: x).labelsHidden().frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 17. SQL Formatter & Minifier

struct SQLToolPane: View {
    @Environment(\.omniAskAI) private var omniAskAI
    var appState: AppState? = nil
    @State private var input: String
    @State private var output = ""
    @State private var uppercaseKeywords = true
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        let initial = initialInput ?? "select u.id, u.name, count(o.id) as orders from users u left join orders o on u.id = o.user_id where u.active = 1 and u.role = 'admin' group by u.id, u.name order by orders desc limit 20;"
        _input = State(initialValue: initial)
        _output = State(initialValue: DevToolsExtrasEngine.formatSQL(initial, uppercaseKeywords: true))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Toggle(OmniL10n.loc("关键字大写"), isOn: $uppercaseKeywords)
                    .font(.system(size: 12))
                    .onChange(of: uppercaseKeywords) { _, _ in
                        output = DevToolsExtrasEngine.formatSQL(input, uppercaseKeywords: uppercaseKeywords)
                    }

                OmniActionButton(title: OmniL10n.loc("格式化 SQL"), systemImage: "text.alignleft", role: .primary) {
                    output = DevToolsExtrasEngine.formatSQL(input, uppercaseKeywords: uppercaseKeywords)
                }
                .keyboardShortcut(.return, modifiers: .command)
                OmniActionButton(title: OmniL10n.loc("单行压缩"), systemImage: "arrow.down.right.and.arrow.up.left", role: .secondary) {
                    output = DevToolsExtrasEngine.minifySQL(input)
                }
                if let omniAskAI, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    OmniActionButton(title: OmniL10n.loc("AI 优化/解释"), systemImage: "sparkles", role: .secondary) {
                        omniAskAI(.reviewCode, OmniL10n.locf("请解释以下 SQL 查询的逻辑、潜在全表扫描风险，并给出索引或写法优化建议：\n%@", String(input.prefix(1800))))
                    }
                }
                Spacer()
                CopyActionButton(title: OmniL10n.loc("复制结果"), valueToCopy: output)
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("原始 SQL 语句"), text: $input, language: .sql)
                OmniCodeViewer(title: OmniL10n.loc("格式化 / 压缩输出"), text: output, language: .sql)
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
        .onAppear {
            if let appState {
                let rev = appState.toolInboxRevision(for: .devSQL)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devSQL), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        input = s
                        output = DevToolsExtrasEngine.formatSQL(s, uppercaseKeywords: uppercaseKeywords)
                    }
                }
            }
        }
        .onChange(of: appState?.toolInboxRevision(for: .devSQL) ?? 0) { _, _ in
            if let appState {
                let rev = appState.toolInboxRevision(for: .devSQL)
                if rev != lastConsumedInboxRev {
                    lastConsumedInboxRev = rev
                    if let s = appState.latestToolInput(for: .devSQL), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        input = s
                        output = DevToolsExtrasEngine.formatSQL(s, uppercaseKeywords: uppercaseKeywords)
                    }
                }
            }
        }
    }
}

// MARK: - 18. QA Mock Data Generator (GB 11643-1999 & Luhn Valid)

struct MockDataToolPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var records: [MockPersonRecord] = MockDataEngine.generateRecords(count: 5)
    @State private var batchCount = 5
    @State private var exportFormat = 0 // 0: JSON, 1: CSV

    private var batchOutput: String {
        exportFormat == 0
            ? MockDataEngine.exportJSON(records: records)
            : MockDataEngine.exportCSV(records: records)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("换一批"), systemImage: "arrow.triangle.2.circlepath", role: .primary) {
                    records = MockDataEngine.generateRecords(count: batchCount)
                }

                OmniSegmentedControl(
                    options: [(1, OmniL10n.loc("1 条")), (5, OmniL10n.loc("5 条")), (10, OmniL10n.loc("10 条")), (20, OmniL10n.loc("20 条")), (50, OmniL10n.loc("50 条"))],
                    selection: $batchCount
                )
                .onChange(of: batchCount) { _, next in
                    records = MockDataEngine.generateRecords(count: next)
                }

                OmniSegmentedControl(
                    options: [(0, OmniL10n.loc("JSON 数组")), (1, OmniL10n.loc("CSV 表格"))],
                    selection: $exportFormat
                )

                Spacer()

                OmniBadge(text: OmniL10n.loc("GB 11643 & Luhn 校验通过"), color: .green, showDot: true)
                CopyActionButton(title: OmniL10n.locf("复制全部 (%@条)", "\(records.count)"), valueToCopy: batchOutput)
            }

            HStack(alignment: .top, spacing: 12) {
                if let primary = records.first {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(OmniL10n.loc("首条记录单字段速拷"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("#1 / \(records.count)")
                                    .font(OmniFont.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            Divider().opacity(0.45)
                            ScrollView {
                                VStack(spacing: 7) {
                                    mockFieldRow(OmniL10n.loc("中文姓名"), primary.name)
                                    mockFieldRow(OmniL10n.loc("英文名"), primary.englishName)
                                    mockFieldRow(OmniL10n.loc("手机号"), primary.phone)
                                    mockFieldRow(OmniL10n.loc("电子邮箱"), primary.email)
                                    mockFieldRow(OmniL10n.loc("身份证号"), primary.idCard, badge: MockDataEngine.isValidChineseIDCard(primary.idCard) ? OmniL10n.loc("GB校验") : nil)
                                    mockFieldRow(OmniL10n.loc("银行卡号"), primary.bankCard, badge: MockDataEngine.isValidLuhn(primary.bankCard) ? "Luhn" : nil)
                                    mockFieldRow("IPv4", primary.ipv4)
                                    mockFieldRow(OmniL10n.loc("MAC 地址"), primary.macAddress)
                                    mockFieldRow("UUID", primary.id.uuidString)
                                    mockFieldRow(OmniL10n.loc("公司名称"), primary.company)
                                    mockFieldRow(OmniL10n.loc("联系地址"), primary.address)
                                }
                            }
                        }
                    }
                    .frame(width: 390)
                }

                OmniCodeViewer(
                    title: exportFormat == 0 ? OmniL10n.locf("批量 JSON 输出 (%@ 条)", "\(records.count)") : OmniL10n.locf("批量 CSV 输出 (%@ 条)", "\(records.count)"),
                    text: batchOutput,
                    language: exportFormat == 0 ? .json : .plain
                )
            }
            .frame(minHeight: 360, maxHeight: .infinity)
        }
    }

    private func mockFieldRow(_ label: String, _ value: String, badge: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if let badge {
                OmniBadge(text: badge, color: .green)
            }
            Spacer(minLength: 4)
            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value, compact: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
    }
}

// MARK: - 19. JSONPath Query Evaluator

struct JSONPathToolPane: View {
    var appState: AppState? = nil
    @State private var jsonInput: String
    @State private var pathQuery = "$.services[?(@.port>=8000)]"
    @State private var resultOutput = ""
    @State private var matchesCount = 0
    @State private var errorMsg: String?
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        let sample = initialInput ?? """
        {
          "cluster": "prod-hk",
          "services": [
            {"name": "gateway", "port": 8080, "healthy": true},
            {"name": "auth", "port": 7001, "healthy": true},
            {"name": "billing", "port": 8443, "healthy": false}
          ]
        }
        """
        _jsonInput = State(initialValue: sample)
        if let res = try? DevToolsExtrasEngine.evaluateJSONPath(json: sample, path: "$.services[?(@.port>=8000)]") {
            _resultOutput = State(initialValue: res.formattedJSON)
            _matchesCount = State(initialValue: res.matchesCount)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniTextField(placeholder: OmniL10n.loc("JSONPath 表达式，如 $.services[*].name 或 $..port"), text: $pathQuery)
                    .onSubmit { evaluate() }

                OmniActionButton(title: OmniL10n.loc("查询"), systemImage: "magnifyingglass", role: .primary) { evaluate() }
                    .keyboardShortcut(.return, modifiers: .command)
                OmniBadge(text: OmniL10n.locf("匹配 %@ 项", "\(matchesCount)"), color: matchesCount > 0 ? .green : .secondary, showDot: true)
            }

            HStack(spacing: 6) {
                Text(OmniL10n.loc("常用示例:"))
                    .font(OmniFont.caption)
                    .foregroundStyle(.secondary)
                ForEach(["$.services[*]", "$..name", "$.services[0:2]", "$.services[?(@.port>=8000)]", "$.services[?(@.healthy==true)]"], id: \.self) { preset in
                    Button(preset) {
                        pathQuery = preset
                        evaluate()
                    }
                    .buttonStyle(.bordered)
                    .font(.system(size: 11, design: .monospaced))
                }
            }

            if let errorMsg {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("源 JSON 数据"), text: $jsonInput, language: .json)
                OmniCodeViewer(title: OmniL10n.locf("查询结果 (%@ 项)", "\(matchesCount)"), text: resultOutput, language: .json)
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
        .onAppear {
            consumeInbox()
        }
        .onChange(of: appState?.toolInboxRevision(for: .devJSONPath) ?? 0) { _, _ in
            consumeInbox()
        }
        .task(id: "\(jsonInput)\0\(pathQuery)") {
            guard !jsonInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                resultOutput = ""
                matchesCount = 0
                errorMsg = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            evaluate()
        }
    }

    private func consumeInbox() {
        guard let appState else { return }
        let rev = appState.toolInboxRevision(for: .devJSONPath)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        if let incoming = appState.latestToolInput(for: .devJSONPath),
           !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            jsonInput = incoming
            if !pathQuery.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("$") {
                pathQuery = "$"
            }
            evaluate()
        }
    }

    private func evaluate() {
        do {
            let res = try DevToolsExtrasEngine.evaluateJSONPath(json: jsonInput, path: pathQuery)
            resultOutput = res.formattedJSON
            matchesCount = res.matchesCount
            errorMsg = nil
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

// MARK: - 20. X.509 / SSL Certificate Inspector

struct CertInspectorToolPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    var appState: AppState? = nil
    @State private var hostInput = "apple.com:443"
    @State private var pemInput = ""
    @State private var summary: DevToolsExtrasEngine.CertificateSummary?
    @State private var errorMsg: String?
    @State private var isFetching = false
    @State private var lastConsumedInboxRev = 0

    init(initialInput: String? = nil, appState: AppState? = nil) {
        self.appState = appState
        if let raw = initialInput?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if raw.contains("BEGIN CERTIFICATE") {
                _pemInput = State(initialValue: raw)
                if let parsed = try? DevToolsExtrasEngine.inspectPEMCertificate(raw) {
                    _summary = State(initialValue: parsed)
                }
            } else {
                _hostInput = State(initialValue: raw)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniTextField(placeholder: OmniL10n.loc("输入域名、端口或 URL（如 github.com:443 或 https://example.com）"), text: $hostInput)
                    .onSubmit { inspectRemote() }
                OmniActionButton(
                    title: isFetching ? OmniL10n.loc("探测中…") : OmniL10n.loc("在线检测 HTTPS 证书"),
                    systemImage: "lock.shield",
                    role: .primary
                ) {
                    inspectRemote()
                }
                .disabled(isFetching || hostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                OmniActionButton(title: OmniL10n.loc("解析下方 PEM"), systemImage: "doc.text.magnifyingglass", role: .secondary) {
                    inspectPEM()
                }
                .disabled(pemInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let omniAskAI, (summary != nil || errorMsg != nil) {
                    OmniActionButton(title: OmniL10n.loc("AI 证书诊断"), systemImage: "sparkles", role: .secondary) {
                        let diagInfo: String
                        if let summary {
                            diagInfo = "Target: \(hostInput)\nSubject: \(summary.subject)\nIssuer: \(summary.issuer)\nValid: \(summary.notBefore) -> \(summary.notAfter) (Expired: \(summary.isExpired), Days left: \(summary.daysRemaining ?? -1))\nSANs: \(summary.sanDomains.joined(separator: ", "))"
                        } else {
                            diagInfo = "Target: \(hostInput)\nError: \(errorMsg ?? "unknown")"
                        }
                        omniAskAI(summary == nil ? .explainError : .ask, OmniL10n.locf("请对以下 X.509 SSL/TLS 证书检测结果做安全性与运维诊断（检查过期风险、SAN 域名匹配与颁发链问题）：\n%@", diagInfo))
                    }
                }
            }

            if let errorMsg {
                OmniBadge(text: errorMsg, color: .red)
            }

            HStack(alignment: .top, spacing: 12) {
                OmniCodeEditor(
                    title: OmniL10n.loc("PEM 证书原文（可选，粘贴 -----BEGIN CERTIFICATE-----）"),
                    text: $pemInput,
                    language: .plain
                )
                .frame(width: 360)

                if let summary {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            OmniCard(padding: 12) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(OmniL10n.loc("证书有效性与过期倒计时"))
                                            .font(.system(size: 13, weight: .semibold))
                                        Spacer()
                                        if let days = summary.daysRemaining {
                                            let badgeColor: Color = summary.isExpired ? .red : (days <= 30 ? .orange : .green)
                                            let badgeText = summary.isExpired ? OmniL10n.loc("已过期") : OmniL10n.locf("有效 · 剩余 %@ 天", "\(days)")
                                            OmniBadge(text: badgeText, color: badgeColor, showDot: true)
                                        }
                                    }
                                    certRow("Subject", summary.subject)
                                    certRow("Issuer", summary.issuer)
                                    certRow(OmniL10n.loc("生效时间"), summary.notBefore)
                                    certRow(OmniL10n.loc("过期时间"), summary.notAfter)
                                    certRow(OmniL10n.loc("SHA-256 指纹"), summary.sha256Fingerprint)
                                }
                            }

                            if !summary.sanDomains.isEmpty {
                                OmniCard(padding: 12) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(OmniL10n.locf("SAN 覆盖域名 (%@)", "\(summary.sanDomains.count)"))
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(summary.sanDomains.joined(separator: "\n"))
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    OmniEmptyState(
                        icon: "lock.shield",
                        title: OmniL10n.loc("输入域名探测或粘贴 PEM 证书"),
                        subtitle: OmniL10n.loc("快速查看 SSL 证书颁发者、剩余有效天数、SAN 多域名与 SHA-256 指纹")
                    )
                }
            }
            .frame(minHeight: 340, maxHeight: .infinity)
        }
        .onAppear {
            consumeInbox()
        }
        .onChange(of: appState?.toolInboxRevision(for: .devCertInspector) ?? 0) { _, _ in
            consumeInbox()
        }
    }

    private func consumeInbox() {
        guard let appState else { return }
        let rev = appState.toolInboxRevision(for: .devCertInspector)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        guard let raw = appState.latestToolInput(for: .devCertInspector)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return }
        if raw.contains("BEGIN CERTIFICATE") {
            pemInput = raw
            inspectPEM()
        } else {
            hostInput = raw
            inspectRemote()
        }
    }

    private func certRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer()
            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: value, compact: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
    }

    private func inspectPEM() {
        do {
            summary = try DevToolsExtrasEngine.inspectPEMCertificate(pemInput)
            errorMsg = nil
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func inspectRemote() {
        guard let parsedTarget = DevToolsExtrasEngine.parseCertificateTarget(hostInput) else {
            errorMsg = OmniL10n.loc("请输入有效域名或 https:// 地址")
            return
        }
        isFetching = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let parsed = try DevToolsExtrasEngine.inspectRemoteHostCertificate(host: parsedTarget.host, port: parsedTarget.port)
                Task { @MainActor in
                    self.summary = parsed
                    self.errorMsg = nil
                    self.isFetching = false
                }
            } catch {
                Task { @MainActor in
                    self.errorMsg = error.localizedDescription
                    self.isFetching = false
                }
            }
        }
    }
}
