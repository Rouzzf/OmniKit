import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class ExtensionResultPanelController {
    static let shared = ExtensionResultPanelController()
    private var panel: StandaloneToolWindow?

    private init() {}

    func show(title: String, output: String, exitCode: Int32, lang: AppLanguage) {
        panel?.orderOut(nil)

        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 540
        let height: CGFloat = 340
        let rect = NSRect(x: vf.midX - width / 2, y: vf.midY - height / 2 + 40, width: width, height: height)

        let p = StandaloneToolWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.appearance = NSApp?.appearance
        p.contentViewController = NSHostingController(
            rootView: ExtensionResultPanelView(
                title: title,
                output: output,
                exitCode: exitCode,
                lang: lang,
                onCopy: {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(output, forType: .string)
                    ToastHUDController.shared.show(
                        message: OmniL10n.tr("已复制扩展输出", "Copied extension output", lang: lang),
                        symbol: "doc.on.doc",
                        accent: .green
                    )
                },
                onClose: { [weak self] in
                    self?.panel?.orderOut(nil)
                    self?.panel = nil
                }
            )
        )
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel = p
    }
}

private struct ExtensionResultPanelView: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let output: String
    let exitCode: Int32
    let lang: AppLanguage
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer().frame(width: 72)
                Image(systemName: "puzzlepiece.extension.fill")
                    .foregroundStyle(.cyan)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                OmniBadge(
                    text: exitCode == 0 ? "EXIT 0" : "EXIT \(exitCode)",
                    color: exitCode == 0 ? .green : .orange
                )
                Spacer()
                OmniActionButton(title: OmniL10n.tr("复制输出", "Copy", lang: lang), systemImage: "doc.on.doc", role: .secondary, height: 24, action: onCopy)
                OmniActionButton(title: OmniL10n.tr("关闭", "Close", lang: lang), role: .primary, height: 24, action: onClose)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(.ultraThinMaterial)

            Divider().opacity(0.5)

            ScrollView {
                Text(output.isEmpty ? OmniL10n.tr("(无输出内容)", "(No output)", lang: lang) : output)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(14)
            }
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .frame(minWidth: 460, minHeight: 260)
    }
}
