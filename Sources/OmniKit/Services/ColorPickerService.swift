import AppKit
import Foundation
import Observation
import OmniKitCore

struct PickedColorRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let red: Double
    let green: Double
    let blue: Double
    let pickedAt: Date

    init(id: UUID = UUID(), red: Double, green: Double, blue: Double, pickedAt: Date = Date()) {
        self.id = id
        self.red = red
        self.green = green
        self.blue = blue
        self.pickedAt = pickedAt
    }

    var hexString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    var rgbString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return "rgb(\(r), \(g), \(b))"
    }

    var hslString: String {
        let maxV = max(red, green, blue)
        let minV = min(red, green, blue)
        let l = (maxV + minV) / 2.0
        var h: Double = 0
        var s: Double = 0

        if maxV != minV {
            let d = maxV - minV
            s = l > 0.5 ? d / (2.0 - maxV - minV) : d / (maxV + minV)
            if maxV == red {
                h = (green - blue) / d + (green < blue ? 6 : 0)
            } else if maxV == green {
                h = (blue - red) / d + 2
            } else {
                h = (red - green) / d + 4
            }
            h /= 6.0
        }
        return "hsl(\(Int((h * 360).rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }

    var swiftUIString: String {
        String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", red, green, blue)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }

    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var contrastAgainstWhite: Double {
        (1.0 + 0.05) / (relativeLuminance + 0.05)
    }

    var contrastAgainstBlack: Double {
        (relativeLuminance + 0.05) / 0.05
    }
}

enum ColorCopyFormat: String, CaseIterable, Identifiable {
    case hex = "HEX"
    case rgb = "RGB"
    case hsl = "HSL"
    case swiftUI = "SwiftUI"

    var id: String { rawValue }
}

@Observable
@MainActor
final class ColorPickerService {
    private(set) var history: [PickedColorRecord] = []
    var preferredFormat: ColorCopyFormat {
        didSet {
            UserDefaults.standard.set(preferredFormat.rawValue, forKey: Self.preferredFormatKey)
        }
    }
    private let historyURL: URL
    private static let preferredFormatKey = "omnikit.colorPicker.preferredFormat"

    init(storageDirectory: URL) {
        self.historyURL = storageDirectory.appendingPathComponent("color_history.json")
        self.preferredFormat = UserDefaults.standard.string(forKey: Self.preferredFormatKey)
            .flatMap(ColorCopyFormat.init(rawValue:)) ?? .hex
        load()
    }

    func pickColor(clipboard: ClipboardMonitorService) {
        let sampler = NSColorSampler()
        sampler.show { [weak self] selectedColor in
            guard let color = selectedColor?.usingColorSpace(.sRGB) else { return }
            let record = PickedColorRecord(
                red: Double(color.redComponent),
                green: Double(color.greenComponent),
                blue: Double(color.blueComponent)
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.history.removeAll { $0.hexString == record.hexString }
                self.history.insert(record, at: 0)
                if self.history.count > 36 {
                    self.history = Array(self.history.prefix(36))
                }
                self.save()

                let formatted = self.formattedString(for: record, format: self.preferredFormat)
                clipboard.copyPlainText(formatted, toastMessage: OmniL10n.locf("已取色 %@", "\(formatted)"))
            }
        }
    }

    func recordPickedHex(_ hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        let record = PickedColorRecord(red: r, green: g, blue: b)
        history.removeAll { $0.hexString == record.hexString }
        history.insert(record, at: 0)
        if history.count > 36 {
            history = Array(history.prefix(36))
        }
        save()
    }

    func formattedString(for record: PickedColorRecord, format: ColorCopyFormat) -> String {
        switch format {
        case .hex: return record.hexString
        case .rgb: return record.rgbString
        case .hsl: return record.hslString
        case .swiftUI: return record.swiftUIString
        }
    }

    func clearHistory() {
        history.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([PickedColorRecord].self, from: data) {
            history = decoded
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(history) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }
}
