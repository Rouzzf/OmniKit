import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class ClipboardMonitorService {
    private let store: ClipboardStore
    private var timer: Timer?
    private var lastChangeCount: Int
    private var ignoreNextChangeCount: Int?

    private static let privacyBundleDenylist: [String] = [
        "1password", "agilebits", "bitwarden", "keychainaccess",
        "keepassxc", "lastpass", "dashlane", "enpass", "roboform",
        "com.apple.passwords"
    ]

    var onDidChange: (() -> Void)?
    var isSuppressed: Bool = false

    private(set) var items: [ClipboardItem] = []

    func syncChangeCount() {
        lastChangeCount = NSPasteboard.general.changeCount
        ignoreNextChangeCount = lastChangeCount
    }

    init(storageDirectory: URL) {
        self.store = ClipboardStore(maxItems: 500, storageDirectory: storageDirectory)
        self.lastChangeCount = NSPasteboard.general.changeCount
        self.items = store.items
    }

    func startMonitoring() {
        stopMonitoring()
        lastChangeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollPasteboard()
            }
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    func imageURL(for item: ClipboardItem) -> URL? {
        store.imageURL(for: item)
    }

    func filtered(query: String, kind: ClipboardKind? = nil, pinnedOnly: Bool = false) -> [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if pinnedOnly && !item.isPinned { return false }
            if let kind, item.kind != kind { return false }
            if trimmed.isEmpty { return true }
            let haystack = [item.text, item.hexColor, item.sourceApp, item.imageFileName]
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")
            return haystack.contains(trimmed)
        }
    }

    func togglePin(id: UUID) {
        store.togglePin(id: id)
        items = store.items
        onDidChange?()
    }

    func delete(id: UUID) {
        store.delete(id: id)
        items = store.items
        onDidChange?()
    }

    func clearUnpinned() {
        store.clearUnpinned()
        items = store.items
        onDidChange?()
    }

    func clearAll() {
        store.clearAll()
        items = store.items
        onDidChange?()
    }

    func copyToPasteboard(_ item: ClipboardItem, autoPaste: Bool = false, targetApp: NSRunningApplication? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()

        switch item.kind {
        case .image:
            if let url = store.imageURL(for: item), let image = NSImage(contentsOf: url) {
                pb.writeObjects([image])
            }
        case .file:
            let urls = item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            if !urls.isEmpty {
                pb.writeObjects(urls)
            }
        case .richText:
            if let url = store.richTextURL(for: item), let rtf = try? Data(contentsOf: url) {
                pb.setData(rtf, forType: .rtf)
            }
            if let text = item.text {
                pb.setString(text, forType: .string)
            }
        case .text, .url, .color:
            if let text = item.text ?? item.hexColor {
                pb.setString(text, forType: .string)
            }
        }

        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount

        if autoPaste && AXIsProcessTrusted(), let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                Self.sendPasteKeystroke()
            }
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("已复制到剪贴板"), symbol: "doc.on.clipboard.fill", accent: .green)
        }
    }

    func copyPlainText(_ text: String, toastMessage: String = OmniL10n.loc("已复制")) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount
        ToastHUDController.shared.show(message: toastMessage, symbol: "checkmark.circle.fill", accent: .green)
    }

    func copyAndAutoPastePlainText(_ text: String, targetApp: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount

        if AXIsProcessTrusted(), let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                Self.sendPasteKeystroke()
            }
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("已复制结果"), symbol: "doc.on.clipboard.fill", accent: .green)
        }
    }

    private func pollPasteboard() {
        guard !isSuppressed else { return }
        let pb = NSPasteboard.general
        let current = pb.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current

        if let ignore = ignoreNextChangeCount, ignore == current {
            ignoreNextChangeCount = nil
            return
        }

        let typeIDs = (pb.types ?? []).map(\.rawValue)
        if ClipboardStore.shouldIgnorePasteboardTypes(typeIDs) {
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        if let bid = frontApp?.bundleIdentifier?.lowercased(),
           Self.privacyBundleDenylist.contains(where: { bid.contains($0) }) {
            return
        }
        let sourceApp = frontApp?.localizedName

        // Finder-style file copies first: they may also carry a plain-text path rendering,
        // but the file entry is the faithful record.
        if typeIDs.contains(NSPasteboard.PasteboardType.fileURL.rawValue),
           let nsURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
           !nsURLs.isEmpty {
            store.addFiles(nsURLs.map { $0.path ?? "" }, sourceApp: sourceApp)
            items = store.items
            onDidChange?()
            return
        }

        if let str = pb.string(forType: .string), !str.isEmpty {
            // Prefer a rich-text record when the copy carries RTF: paste-back then keeps formatting.
            if let rtfData = pb.data(forType: .rtf), !rtfData.isEmpty {
                store.addRichText(plainText: str, rtfData: rtfData, sourceApp: sourceApp)
            } else {
                store.addText(str, sourceApp: sourceApp)
            }
            items = store.items
            onDidChange?()
            return
        }

        if let pngData = pb.data(forType: .png) {
            store.addImageData(pngData, sourceApp: sourceApp)
            items = store.items
            onDidChange?()
            return
        }

        if let tiffData = pb.data(forType: .tiff) {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard let rep = NSBitmapImageRep(data: tiffData),
                      let pngData = rep.representation(using: .png, properties: [:]) else {
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.store.addImageData(pngData, sourceApp: sourceApp)
                    self.items = self.store.items
                    self.onDidChange?()
                }
            }
        }
    }

    private static func sendPasteKeystroke() {
        let source = CGEventSource(stateID: .privateState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
