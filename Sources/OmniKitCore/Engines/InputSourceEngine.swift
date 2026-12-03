import Carbon.HIToolbox
import Foundation

public struct InputSourceDescriptor: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let localizedName: String
    public let isASCIICapable: Bool

    public init(id: String, localizedName: String, isASCIICapable: Bool) {
        self.id = id
        self.localizedName = localizedName
        self.isASCIICapable = isASCIICapable
    }

    public var shortBadge: String {
        if localizedName.lowercased().contains("abc") || localizedName.lowercased().contains("english") || localizedName.lowercased().contains("u.s.") {
            return "EN"
        }
        if localizedName.contains("拼音") || localizedName.contains("五笔") || localizedName.contains("双拼") || localizedName.contains("中文") {
            return "中"
        }
        return String(localizedName.prefix(3))
    }
}

public struct AppInputSourceRule: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var bundleID: String
    public var appName: String
    public var inputSourceID: String
    public var inputSourceName: String

    public init(
        id: UUID = UUID(),
        bundleID: String,
        appName: String,
        inputSourceID: String,
        inputSourceName: String
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.inputSourceID = inputSourceID
        self.inputSourceName = inputSourceName
    }
}

/// Lists and switches macOS keyboard input sources (Input Source Pro-style).
public enum InputSourceEngine {
    public static func listSelectableInputSources() -> [InputSourceDescriptor] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue as Any
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }

        var result: [InputSourceDescriptor] = []
        var seen: Set<String> = []
        for src in list {
            guard let idPtr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else { continue }
            let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
            guard !seen.contains(id) else { continue }
            seen.insert(id)

            let name: String
            if let namePtr = TISGetInputSourceProperty(src, kTISPropertyLocalizedName) {
                name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
            } else {
                name = id
            }

            let isASCII: Bool
            if let asciiPtr = TISGetInputSourceProperty(src, kTISPropertyInputSourceIsASCIICapable) {
                let cfBool = Unmanaged<CFBoolean>.fromOpaque(asciiPtr).takeUnretainedValue()
                isASCII = CFBooleanGetValue(cfBool)
            } else {
                isASCII = false
            }

            result.append(InputSourceDescriptor(id: id, localizedName: name, isASCIICapable: isASCII))
        }
        return result
    }

    public static func currentInputSource() -> InputSourceDescriptor? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let idPtr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else {
            return nil
        }
        let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
        let name: String
        if let namePtr = TISGetInputSourceProperty(src, kTISPropertyLocalizedName) {
            name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
        } else {
            name = id
        }
        return InputSourceDescriptor(id: id, localizedName: name, isASCIICapable: false)
    }

    @discardableResult
    public static func selectInputSource(id: String) -> Bool {
        let filter: [CFString: Any] = [kTISPropertyInputSourceID: id as CFString]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource],
              let target = list.first else {
            return false
        }
        return TISSelectInputSource(target) == noErr
    }

    public static func defaultRules(asciiSource: InputSourceDescriptor?) -> [AppInputSourceRule] {
        guard let asciiSource else { return [] }
        let devApps: [(String, String)] = [
            ("com.apple.Terminal", "Terminal"),
            ("com.googlecode.iterm2", "iTerm2"),
            ("dev.warp.Warp-Stable", "Warp"),
            ("com.microsoft.VSCode", "Visual Studio Code"),
            ("com.todesktop.230313mzl4w4u92", "Cursor"),
            ("com.apple.dt.Xcode", "Xcode")
        ]
        return devApps.map { bundleID, name in
            AppInputSourceRule(
                bundleID: bundleID,
                appName: name,
                inputSourceID: asciiSource.id,
                inputSourceName: asciiSource.localizedName
            )
        }
    }
}
