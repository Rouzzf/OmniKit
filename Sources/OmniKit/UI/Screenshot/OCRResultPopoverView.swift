import AppKit
import SwiftUI
import OmniKitCore

@MainActor
final class OCRResultWindowController: NSObject, NSWindowDelegate {
    private let text: String
    private let onTranslate: ((String) -> Void)?
    private let onClosed: () -> Void
    private var window: StandaloneToolWindow?
    private var didClose = false

    init(text: String, onTranslate: ((String) -> Void)? = nil, onClosed: @escaping () -> Void) {
        self.text = text
        self.onTranslate = onTranslate
        self.onClosed = onClosed
        super.init()
    }

    func show() {
        let view = OCRResultView(
            initialText: text,
            onTranslate: onTranslate.map { handler in
                { [weak self] currentText in
                    self?.close()
                    handler(currentText)
                }
            },
            onClose: { [weak self] in
                self?.close()
            }
        )

        let win = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "OmniKit.Toolbar.OCR")
        toolbar.showsBaselineSeparator = false
        win.toolbar = toolbar
        win.toolbarStyle = .unified
        win.title = OmniL10n.loc("OCR 识别结果")
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.hidesOnDeactivate = false
        win.level = .floating
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.appearance = NSApp.appearance
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = NSHostingController(rootView: view)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }

    func close() {
        guard !didClose else { return }
        didClose = true
        let w = window
        window = nil
        w?.delegate = nil
        w?.close()
        onClosed()
    }

    func windowWillClose(_ notification: Notification) {
        guard !didClose else { return }
        didClose = true
        window = nil
        onClosed()
    }
}

private struct OCRResultView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var editableText: String
    let onTranslate: ((String) -> Void)?
    let onClose: () -> Void

    init(initialText: String, onTranslate: ((String) -> Void)?, onClose: @escaping () -> Void) {
        _editableText = State(initialValue: initialText)
        self.onTranslate = onTranslate
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer().frame(width: 68)
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.blue)
                Text(OmniL10n.loc("OCR 文字识别结果"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text(OmniL10n.loc("已复制"))
                    .font(OmniFont.caption)
                    .foregroundStyle(.green)
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(.ultraThinMaterial)

            Divider().opacity(0.55)

            VStack(spacing: 12) {
                OmniCodeEditor(title: OmniL10n.loc("识别文本（可自由编辑）"), text: $editableText, language: .plain, showLineNumbers: false)

                HStack(spacing: 8) {
                    OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, action: onClose)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if let onTranslate {
                        OmniActionButton(title: OmniL10n.loc("翻译文本"), systemImage: "character.book.closed.fill", role: .primary) {
                            onTranslate(editableText)
                        }
                    }
                    CopyActionButton(title: OmniL10n.loc("重新复制"), valueToCopy: editableText, toastMessage: OmniL10n.loc("已复制 OCR 文本"))
                }
            }
            .padding(16)
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 400, minHeight: 280)
    }
}
