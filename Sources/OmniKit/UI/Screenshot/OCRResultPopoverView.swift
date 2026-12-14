import AppKit
import SwiftUI
import OmniKitCore

@MainActor
final class OCRResultWindowController: NSObject, NSWindowDelegate {
    private let text: String
    private let onTranslate: ((String) -> Void)?
    private let onSendToAI: ((String, AIQuickActionKind) -> Void)?
    private let onSendToScratchpad: ((String) -> Void)?
    private let onSaveAsSnippet: ((String) -> Void)?
    private let onClosed: () -> Void
    private var window: StandaloneToolWindow?
    private var didClose = false

    init(
        text: String,
        onTranslate: ((String) -> Void)? = nil,
        onSendToAI: ((String, AIQuickActionKind) -> Void)? = nil,
        onSendToScratchpad: ((String) -> Void)? = nil,
        onSaveAsSnippet: ((String) -> Void)? = nil,
        onClosed: @escaping () -> Void
    ) {
        self.text = text
        self.onTranslate = onTranslate
        self.onSendToAI = onSendToAI
        self.onSendToScratchpad = onSendToScratchpad
        self.onSaveAsSnippet = onSaveAsSnippet
        self.onClosed = onClosed
        super.init()
    }

    func show() {
        let view = OCRResultView(
            initialText: text,
            onTranslate: onTranslate,
            onSendToAI: onSendToAI,
            onSendToScratchpad: onSendToScratchpad,
            onSaveAsSnippet: onSaveAsSnippet,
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
    @State private var lastCopiedText: String
    let onTranslate: ((String) -> Void)?
    let onSendToAI: ((String, AIQuickActionKind) -> Void)?
    let onSendToScratchpad: ((String) -> Void)?
    let onSaveAsSnippet: ((String) -> Void)?
    let onClose: () -> Void

    init(
        initialText: String,
        onTranslate: ((String) -> Void)?,
        onSendToAI: ((String, AIQuickActionKind) -> Void)?,
        onSendToScratchpad: ((String) -> Void)?,
        onSaveAsSnippet: ((String) -> Void)?,
        onClose: @escaping () -> Void
    ) {
        _editableText = State(initialValue: initialText)
        _lastCopiedText = State(initialValue: initialText)
        self.onTranslate = onTranslate
        self.onSendToAI = onSendToAI
        self.onSendToScratchpad = onSendToScratchpad
        self.onSaveAsSnippet = onSaveAsSnippet
        self.onClose = onClose
    }

    private var isSyncedWithClipboard: Bool {
        editableText == lastCopiedText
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
                Text(isSyncedWithClipboard ? OmniL10n.loc("已复制 ✓") : OmniL10n.loc("内容已修改 · 待复制"))
                    .font(OmniFont.caption)
                    .foregroundStyle(isSyncedWithClipboard ? .green : .orange)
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
                    if onSendToScratchpad != nil || onSaveAsSnippet != nil {
                        Menu {
                            if let onSendToScratchpad {
                                Button {
                                    onSendToScratchpad(editableText)
                                } label: {
                                    Label(OmniL10n.loc("保存到暂存便签"), systemImage: "note.text.badge.plus")
                                }
                            }
                            if let onSaveAsSnippet {
                                Button {
                                    onSaveAsSnippet(editableText)
                                } label: {
                                    Label(OmniL10n.loc("存为常用文本片段"), systemImage: "text.badge.plus")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 13))
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(OmniL10n.loc("更多操作"))
                    }
                    Spacer()
                    if let onSendToAI {
                        Menu {
                            Button {
                                onSendToAI(editableText, .ocrDigest)
                            } label: {
                                Label(OmniL10n.loc("AI 总结"), systemImage: "sparkles")
                            }
                            Button {
                                onSendToAI(editableText, .explainError)
                            } label: {
                                Label(OmniL10n.loc("AI 报错排查"), systemImage: "ladybug.fill")
                            }
                            Button {
                                onSendToAI(editableText, .polish)
                            } label: {
                                Label(OmniL10n.loc("AI 文本润色"), systemImage: "wand.and.stars")
                            }
                        } label: {
                            Label(OmniL10n.loc("AI 处理"), systemImage: "sparkles")
                                .font(.system(size: 12.5, weight: .medium))
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.purple.opacity(0.14))
                                )
                                .foregroundStyle(.purple)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    if let onTranslate {
                        OmniActionButton(title: OmniL10n.loc("翻译文本"), systemImage: "character.book.closed.fill", role: .primary) {
                            onTranslate(editableText)
                        }
                    }
                    OmniActionButton(
                        title: isSyncedWithClipboard ? OmniL10n.loc("复制文本") : OmniL10n.loc("复制更新内容"),
                        systemImage: "doc.on.doc",
                        role: isSyncedWithClipboard ? .secondary : .primary
                    ) {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(editableText, forType: .string)
                        lastCopiedText = editableText
                        ToastHUDController.shared.show(message: OmniL10n.loc("已复制 OCR 文本"), symbol: "doc.on.doc", accent: .green)
                    }
                }
            }
            .padding(16)
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 400, minHeight: 280)
    }
}
