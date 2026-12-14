import AppKit
import OmniKitCore
import SwiftUI

private enum BeautifierDefaults {
    static let key = "omnikit.beautifier.config"

    static func load() -> BeautifyConfig {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(BeautifyConfig.self, from: data) else {
            return BeautifyConfig()
        }
        return decoded
    }

    static func save(_ config: BeautifyConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

@Observable
@MainActor
private final class BeautifierSessionState {
    var config: BeautifyConfig = BeautifierDefaults.load() {
        didSet {
            BeautifierDefaults.save(config)
        }
    }
    var previewImage: CGImage?
    var isExporting = false
    var didJustCopy = false
}

@MainActor
final class ScreenshotBeautifierWindowController: NSObject, NSWindowDelegate {
    private let sourceImage: CGImage
    private let displayScale: CGFloat
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage) -> Void
    private let onClosed: (ScreenshotBeautifierWindowController) -> Void

    private var window: NSWindow?
    private var keyMonitor: Any?
    private let session = BeautifierSessionState()

    init(
        cgImage: CGImage,
        displayScale: CGFloat = 2.0,
        appearance: NSAppearance? = nil,
        onCopy: @escaping (CGImage) -> Void,
        onSave: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage) -> Void,
        onClosed: @escaping (ScreenshotBeautifierWindowController) -> Void
    ) {
        self.sourceImage = cgImage
        self.displayScale = displayScale > 0 ? displayScale : 2.0
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onClosed = onClosed
        super.init()
        buildWindow(appearance: appearance)
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        removeKeyMonitor()
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        onClosed(self)
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        window?.delegate = nil
        window = nil
        onClosed(self)
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func exportAndRun(closeAfter: Bool, handler: @escaping (CGImage) -> Void) {
        guard !session.isExporting else { return }
        session.isExporting = true
        let img = sourceImage
        let cfg = session.config
        let scale = displayScale
        Task { @MainActor [weak self] in
            let rendered = await Task.detached(priority: .userInitiated) {
                ScreenshotBeautifierEngine.render(
                    cgImage: img,
                    config: cfg,
                    maxOutputDimension: nil,
                    displayScale: scale
                )
            }.value
            guard let self else { return }
            self.session.isExporting = false
            guard let out = rendered else {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("美化渲染失败，请调小画布参数后重试"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .orange
                )
                return
            }
            if closeAfter {
                self.close()
            }
            handler(out)
        }
    }

    private func buildWindow(appearance: NSAppearance?) {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let initW = min(1000, vis.width * 0.86)
        let initH = min(690, vis.height * 0.86)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = OmniL10n.loc("截图美化工作室")
        win.center()
        win.appearance = appearance
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 800, height: 540)
        win.delegate = self

        let view = ScreenshotBeautifierView(
            sourceImage: sourceImage,
            displayScale: displayScale,
            session: session,
            onCopy: { [weak self] in
                guard let self else { return }
                self.exportAndRun(closeAfter: false) { [weak self] rendered in
                    guard let self else { return }
                    self.onCopy(rendered)
                    self.session.didJustCopy = true
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(1.8))
                        self?.session.didJustCopy = false
                    }
                }
            },
            onSave: { [weak self] in
                guard let self else { return }
                // Keep Beautifier open during NSSavePanel so cancelling or also copying preserves all tweaks
                self.exportAndRun(closeAfter: false, handler: self.onSave)
            },
            onPin: { [weak self] in
                guard let self else { return }
                self.exportAndRun(closeAfter: true, handler: self.onPin)
            }
        )
        win.contentViewController = NSHostingController(rootView: view)
        self.window = win

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.window, win.isKeyWindow, event.window === win,
                  win.attachedSheet == nil else {
                return event
            }
            if let textInput = win.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                return event
            }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let cmdOnly = mods == .command
            let plain = mods.isEmpty
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if (plain && event.keyCode == 53) || (cmdOnly && chars == "w") {
                self.close()
                return nil
            }
            if (plain && (event.keyCode == 36 || event.keyCode == 76) && !(win.firstResponder is NSTextView))
                || (cmdOnly && chars == "c") {
                self.exportAndRun(closeAfter: false) { [weak self] rendered in
                    guard let self else { return }
                    self.onCopy(rendered)
                    self.session.didJustCopy = true
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(1.8))
                        self?.session.didJustCopy = false
                    }
                }
                return nil
            }
            if cmdOnly && chars == "s" {
                self.exportAndRun(closeAfter: false, handler: self.onSave)
                return nil
            }
            if plain && chars == "p" {
                self.exportAndRun(closeAfter: true, handler: self.onPin)
                return nil
            }
            return event
        }
    }
}

private struct ScreenshotBeautifierView: View {
    @Environment(\.colorScheme) private var colorScheme
    let sourceImage: CGImage
    let displayScale: CGFloat
    @Bindable var session: BeautifierSessionState
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void

    @State private var hasRenderedOnce = false

    var body: some View {
        HStack(spacing: 0) {
            // Left Live Canvas Preview
            ZStack {
                checkerboardBackdrop

                let displayCG = session.previewImage ?? sourceImage
                Image(nsImage: NSImage(cgImage: displayCG, size: NSSize(width: displayCG.width, height: displayCG.height)))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(24)
                    .onDrag {
                        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("OmniKit_Beautified.png")
                        if let data = NSBitmapImageRep(cgImage: displayCG).representation(using: .png, properties: [:]) {
                            try? data.write(to: url, options: .atomic)
                        }
                        return NSItemProvider(object: url as NSURL)
                    }

                if session.isExporting {
                    ProgressView()
                        .controlSize(.regular)
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            Divider().opacity(0.5)

            // Right Parameter Sidebar
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("背景风格"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)], spacing: 8) {
                                ForEach(BeautifyBackgroundPreset.allCases) { preset in
                                    let selected = session.config.preset == preset
                                    Button {
                                        session.config.preset = preset
                                    } label: {
                                        VStack(spacing: 4) {
                                            presetSwatch(preset)
                                                .frame(height: 36)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: selected ? 2.2 : 0.8)
                                                )
                                            Text(preset.localizedTitle)
                                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                                .foregroundStyle(selected ? .primary : .secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().opacity(0.4)

                        VStack(alignment: .leading, spacing: 12) {
                            sliderRow(
                                title: OmniL10n.loc("背景边距"),
                                valueLabel: "\(Int(session.config.padding)) pt",
                                value: $session.config.padding,
                                range: 0...120,
                                step: 4
                            )
                            sliderRow(
                                title: OmniL10n.loc("圆角半径"),
                                valueLabel: "\(Int(session.config.cornerRadius)) pt",
                                value: $session.config.cornerRadius,
                                range: 0...32,
                                step: 2
                            )
                            sliderRow(
                                title: OmniL10n.loc("立体阴影"),
                                valueLabel: "\(Int(session.config.shadowRadius)) pt",
                                value: $session.config.shadowRadius,
                                range: 0...48,
                                step: 2
                            )
                        }

                        Divider().opacity(0.4)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("输出画布比例"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 6) {
                                ForEach(BeautifyAspectRatio.allCases) { ratio in
                                    let selected = session.config.aspectRatio == ratio
                                    Button {
                                        session.config.aspectRatio = ratio
                                    } label: {
                                        Text(ratio.displayLabel)
                                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme))
                                            )
                                            .foregroundStyle(selected ? Color.white : Color.primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().opacity(0.4)

                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(OmniL10n.loc("模拟 macOS 窗口标题栏"), isOn: $session.config.showWindowChrome)
                                .toggleStyle(.switch)
                                .font(.system(size: 12.5))

                            if session.config.showWindowChrome {
                                OmniSegmentedControl(
                                    options: [
                                        (true, OmniL10n.loc("深色")),
                                        (false, OmniL10n.loc("浅色"))
                                    ],
                                    selection: $session.config.darkWindowChrome
                                )
                            }

                            Button {
                                session.config = BeautifyConfig()
                            } label: {
                                Label(OmniL10n.loc("恢复默认参数"), systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)
                }

                Divider().opacity(0.5)

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        OmniActionButton(title: OmniL10n.loc("贴图"), systemImage: "pin.fill", role: .secondary, height: 28, action: onPin)
                        Spacer(minLength: 4)
                        OmniActionButton(title: OmniL10n.loc("保存 PNG"), systemImage: "square.and.arrow.down", role: .secondary, height: 28, action: onSave)
                    }
                    HStack {
                        Spacer(minLength: 0)
                        OmniActionButton(
                            title: session.didJustCopy ? OmniL10n.loc("已复制 ✓") : OmniL10n.loc("复制 (↩)"),
                            systemImage: session.didJustCopy ? "checkmark.circle.fill" : "doc.on.doc",
                            role: .primary,
                            height: 30,
                            action: onCopy
                        )
                        Spacer(minLength: 0)
                    }
                }
                .disabled(session.isExporting)
                .padding(14)
                .background(OmniPalette.subtleSurface(colorScheme))
            }
            .frame(width: 308)
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .task(id: session.config) {
            if hasRenderedOnce {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled else { return }
            }
            hasRenderedOnce = true
            let snapshotConfig = session.config
            let imgCopy = sourceImage
            let scale = displayScale
            let rendered = await Task.detached(priority: .userInitiated) {
                ScreenshotBeautifierEngine.render(
                    cgImage: imgCopy,
                    config: snapshotConfig,
                    maxOutputDimension: 1200,
                    displayScale: scale
                )
            }.value
            if !Task.isCancelled, let rendered {
                session.previewImage = rendered
            }
        }
    }

    @ViewBuilder
    private var checkerboardBackdrop: some View {
        let tileColor = colorScheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.04)
        let baseColor = colorScheme == .dark ? Color(hex: "#101216") : Color(hex: "#eceef2")
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(baseColor))
            let step: CGFloat = 14
            let cols = Int(ceil(size.width / step))
            let rows = Int(ceil(size.height / step))
            for r in 0..<rows {
                for c in 0..<cols where (r + c) % 2 == 0 {
                    ctx.fill(
                        Path(CGRect(x: CGFloat(c) * step, y: CGFloat(r) * step, width: step, height: step)),
                        with: .color(tileColor)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func presetSwatch(_ preset: BeautifyBackgroundPreset) -> some View {
        if preset == .transparent {
            ZStack {
                Color.gray.opacity(0.18)
                Image(systemName: "checkerboard.rectangle")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
            }
        } else {
            LinearGradient(
                colors: preset.previewColorsHex.map { Color(hex: $0) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func sliderRow(
        title: String,
        valueLabel: String,
        value: Binding<CGFloat>,
        range: ClosedRange<CGFloat>,
        step: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
