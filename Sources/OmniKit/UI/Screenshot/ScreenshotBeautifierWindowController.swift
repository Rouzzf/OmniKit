import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class ScreenshotBeautifierWindowController: NSObject, NSWindowDelegate {
    private let sourceImage: CGImage
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage) -> Void
    private let onClosed: (ScreenshotBeautifierWindowController) -> Void

    private var window: NSWindow?
    private var keyMonitor: Any?
    private var currentConfig = BeautifyConfig()

    init(
        cgImage: CGImage,
        appearance: NSAppearance? = nil,
        onCopy: @escaping (CGImage) -> Void,
        onSave: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage) -> Void,
        onClosed: @escaping (ScreenshotBeautifierWindowController) -> Void
    ) {
        self.sourceImage = cgImage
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

    private func exportFullResolution() -> CGImage {
        ScreenshotBeautifierEngine.render(cgImage: sourceImage, config: currentConfig, maxOutputDimension: nil) ?? sourceImage
    }

    private func buildWindow(appearance: NSAppearance?) {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let initW = min(980, vis.width * 0.86)
        let initH = min(680, vis.height * 0.86)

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
        win.minSize = NSSize(width: 780, height: 520)
        win.delegate = self

        let initialPreview = ScreenshotBeautifierEngine.render(
            cgImage: sourceImage,
            config: currentConfig,
            maxOutputDimension: 1200
        ) ?? sourceImage

        let view = ScreenshotBeautifierView(
            sourceImage: sourceImage,
            initialPreview: initialPreview,
            config: currentConfig,
            onConfigChanged: { [weak self] cfg in
                self?.currentConfig = cfg
            },
            onCopy: { [weak self] in
                guard let self else { return }
                let out = self.exportFullResolution()
                self.close()
                self.onCopy(out)
            },
            onSave: { [weak self] in
                guard let self else { return }
                let out = self.exportFullResolution()
                self.close()
                self.onSave(out)
            },
            onPin: { [weak self] in
                guard let self else { return }
                let out = self.exportFullResolution()
                self.close()
                self.onPin(out)
            }
        )
        win.contentViewController = NSHostingController(rootView: view)
        self.window = win

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.window, win.isKeyWindow, event.window === win else {
                return event
            }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let cmd = mods.contains(.command)
            let plain = !cmd && !mods.contains(.option) && !mods.contains(.control)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if event.keyCode == 53 || (cmd && chars == "w") {
                self.close()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 || (cmd && chars == "c") {
                let out = self.exportFullResolution()
                self.close()
                self.onCopy(out)
                return nil
            }
            if cmd && chars == "s" {
                let out = self.exportFullResolution()
                self.close()
                self.onSave(out)
                return nil
            }
            if plain && chars == "p" {
                let out = self.exportFullResolution()
                self.close()
                self.onPin(out)
                return nil
            }
            return event
        }
    }
}

private struct ScreenshotBeautifierView: View {
    @Environment(\.colorScheme) private var colorScheme
    let sourceImage: CGImage
    let initialPreview: CGImage
    @State var config: BeautifyConfig
    let onConfigChanged: (BeautifyConfig) -> Void
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void

    @State private var previewImage: CGImage?

    var body: some View {
        HStack(spacing: 0) {
            // Left Live Canvas Preview
            ZStack {
                checkerboardBackdrop

                let displayCG = previewImage ?? initialPreview
                Image(nsImage: NSImage(cgImage: displayCG, size: NSSize(width: displayCG.width, height: displayCG.height)))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(24)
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

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)], spacing: 8) {
                                ForEach(BeautifyBackgroundPreset.allCases) { preset in
                                    let selected = config.preset == preset
                                    Button {
                                        config.preset = preset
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
                                valueLabel: "\(Int(config.padding)) pt",
                                value: $config.padding,
                                range: 0...120,
                                step: 4
                            )
                            sliderRow(
                                title: OmniL10n.loc("圆角半径"),
                                valueLabel: "\(Int(config.cornerRadius)) pt",
                                value: $config.cornerRadius,
                                range: 0...32,
                                step: 2
                            )
                            sliderRow(
                                title: OmniL10n.loc("立体阴影"),
                                valueLabel: "\(Int(config.shadowRadius)) pt",
                                value: $config.shadowRadius,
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
                                    let selected = config.aspectRatio == ratio
                                    Button {
                                        config.aspectRatio = ratio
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
                            Toggle(OmniL10n.loc("模拟 macOS 窗口标题栏"), isOn: $config.showWindowChrome)
                                .toggleStyle(.switch)
                                .font(.system(size: 12.5))

                            if config.showWindowChrome {
                                OmniSegmentedControl(
                                    options: [
                                        (true, OmniL10n.loc("深色")),
                                        (false, OmniL10n.loc("浅色"))
                                    ],
                                    selection: $config.darkWindowChrome
                                )
                            }

                            Button {
                                config = BeautifyConfig()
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

                HStack(spacing: 8) {
                    OmniActionButton(title: OmniL10n.loc("贴图"), systemImage: "pin.fill", role: .secondary, height: 28, action: onPin)
                    OmniActionButton(title: OmniL10n.loc("保存 PNG"), systemImage: "square.and.arrow.down", role: .secondary, height: 28, action: onSave)
                    Spacer(minLength: 0)
                    OmniActionButton(title: OmniL10n.loc("复制 (↩)"), systemImage: "doc.on.doc", role: .primary, height: 28, action: onCopy)
                }
                .padding(14)
                .background(OmniPalette.subtleSurface(colorScheme))
            }
            .frame(width: 286)
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .task(id: config) {
            onConfigChanged(config)
            let snapshotConfig = config
            let imgCopy = sourceImage
            let rendered = await Task.detached(priority: .userInitiated) {
                ScreenshotBeautifierEngine.render(cgImage: imgCopy, config: snapshotConfig, maxOutputDimension: 1200)
            }.value
            if !Task.isCancelled, let rendered {
                previewImage = rendered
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
