import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import Observation
import OmniKitCore
@preconcurrency import Vision

@Observable
@MainActor
final class ClipboardMonitorService {
    private let store: ClipboardStore
    private var timer: Timer?
    private var lastChangeCount: Int
    private var ignoreNextChangeCount: Int?
    private var ignorePendingChangeCount: Int = 0

    private static let customExcludedBundlesKey = "omnikit.clipboard.excludedBundleIDs"

    private static let privacyBundleDenylist: [String] = [
        "1password", "agilebits", "bitwarden", "keychainaccess",
        "keepassxc", "lastpass", "dashlane", "enpass", "roboform",
        "com.apple.passwords"
    ]

    var onDidChange: (() -> Void)?
    var isSuppressed: Bool = false

    private(set) var items: [ClipboardItem] = []
    private(set) var customExcludedBundleIDs: [String] = [] {
        didSet {
            UserDefaults.standard.set(customExcludedBundleIDs, forKey: Self.customExcludedBundlesKey)
        }
    }

    func syncChangeCount() {
        lastChangeCount = NSPasteboard.general.changeCount
        ignoreNextChangeCount = lastChangeCount
    }

    init(storageDirectory: URL) {
        self.store = ClipboardStore(maxItems: 500, storageDirectory: storageDirectory, asyncSave: true)
        self.lastChangeCount = NSPasteboard.general.changeCount
        self.items = store.items
        self.customExcludedBundleIDs = UserDefaults.standard.stringArray(forKey: Self.customExcludedBundlesKey) ?? []
    }

    func addExcludedBundleID(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              !customExcludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) else {
            return
        }
        customExcludedBundleIDs.append(clean)
    }

    func removeExcludedBundleID(_ id: String) {
        customExcludedBundleIDs.removeAll { $0.caseInsensitiveCompare(id) == .orderedSame }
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

    func richTextURL(for item: ClipboardItem) -> URL? {
        store.richTextURL(for: item)
    }

    func filtered(query: String, kind: ClipboardKind? = nil, pinnedOnly: Bool = false) -> [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if pinnedOnly && !item.isPinned { return false }
            if let kind, item.kind != kind { return false }
            if trimmed.isEmpty { return true }
            let haystack = [item.text, item.ocrText, item.hexColor, item.sourceApp]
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

        switch item.kind {
        case .image:
            guard let url = store.imageURL(for: item),
                  let pngData = try? Data(contentsOf: url),
                  let image = NSImage(data: pngData) else {
                ToastHUDController.shared.show(message: OmniL10n.loc("原文件已移动或删除，无法复制"), symbol: "exclamationmark.triangle", accent: .orange)
                return
            }
            let pbItem = NSPasteboardItem()
            pbItem.setData(pngData, forType: .png)
            if let tiff = image.tiffRepresentation {
                pbItem.setData(tiff, forType: .tiff)
            }
            pb.clearContents()
            pb.writeObjects([pbItem])
        case .file:
            let existingURLs = item.filePaths
                .filter { FileManager.default.fileExists(atPath: $0) }
                .map { URL(fileURLWithPath: $0) as NSURL }
            guard !existingURLs.isEmpty else {
                ToastHUDController.shared.show(message: OmniL10n.loc("原文件已移动或删除，无法复制"), symbol: "exclamationmark.triangle", accent: .orange)
                return
            }
            pb.clearContents()
            pb.writeObjects(existingURLs)
        case .richText:
            pb.clearContents()
            if let url = store.richTextURL(for: item), let rtf = try? Data(contentsOf: url) {
                pb.setData(rtf, forType: .rtf)
            }
            if let text = item.text {
                pb.setString(text, forType: .string)
            }
        case .text, .url, .color:
            guard let text = item.text ?? item.hexColor else { return }
            pb.clearContents()
            pb.setString(text, forType: .string)
        }

        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount

        if autoPaste && AXIsProcessTrusted(), let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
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

    func ignoreNextCaptureCycle() {
        ignorePendingChangeCount += 1
        let pb = NSPasteboard.general
        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount
    }

    func copyAndAutoPastePlainText(_ text: String, targetApp: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ignoreNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount

        if AXIsProcessTrusted(), let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                Self.sendPasteKeystroke()
            }
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("已复制结果"), symbol: "doc.on.clipboard.fill", accent: .green)
        }
    }

    private func isBundleExcluded(_ bundleIdentifier: String?) -> Bool {
        guard let bid = bundleIdentifier?.lowercased(), !bid.isEmpty else { return false }
        if Self.privacyBundleDenylist.contains(where: { bid.contains($0) }) { return true }
        return customExcludedBundleIDs.contains(where: { bid.contains($0.lowercased()) })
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
        if ignorePendingChangeCount > 0 {
            ignorePendingChangeCount -= 1
            return
        }

        let typeIDs = (pb.types ?? []).map(\.rawValue)
        if ClipboardStore.shouldIgnorePasteboardTypes(typeIDs) {
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let pasteboardSourceBid = pb.string(forType: NSPasteboard.PasteboardType("org.nspasteboard.source"))
        if isBundleExcluded(frontApp?.bundleIdentifier) || isBundleExcluded(pasteboardSourceBid) {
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
            if let inserted = store.addImageData(pngData, sourceApp: sourceApp) {
                items = store.items
                onDidChange?()
                indexImageOCRInBackground(itemID: inserted.id, pngData: pngData)
            }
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
                    if let inserted = self.store.addImageData(pngData, sourceApp: sourceApp) {
                        self.items = self.store.items
                        self.onDidChange?()
                        self.indexImageOCRInBackground(itemID: inserted.id, pngData: pngData)
                    }
                }
            }
        }
    }

    private func indexImageOCRInBackground(itemID: UUID, pngData: Data) {
        Task.detached(priority: .utility) { [weak self] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(data: pngData, options: [:])
            try? handler.perform([request])
            let recognized = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !recognized.isEmpty else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.store.updateOCRText(recognized, for: itemID)
                self.items = self.store.items
                self.onDidChange?()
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
