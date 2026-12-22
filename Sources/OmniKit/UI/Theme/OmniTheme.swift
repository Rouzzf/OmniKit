import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

private struct OmniLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .system
}

private struct OmniAskAIEnvironmentKey: EnvironmentKey {
    static var defaultValue: (@MainActor @Sendable (AIQuickActionKind, String) -> Void)? { nil }
}

private struct OmniOpenToolEnvironmentKey: EnvironmentKey {
    static var defaultValue: (@MainActor @Sendable (StandaloneToolID, String?) -> Void)? { nil }
}

extension EnvironmentValues {
    var omniLanguage: AppLanguage {
        get { self[OmniLanguageEnvironmentKey.self] }
        set { self[OmniLanguageEnvironmentKey.self] = newValue }
    }

    var omniAskAI: (@MainActor @Sendable (AIQuickActionKind, String) -> Void)? {
        get { self[OmniAskAIEnvironmentKey.self] }
        set { self[OmniAskAIEnvironmentKey.self] = newValue }
    }

    var omniOpenTool: (@MainActor @Sendable (StandaloneToolID, String?) -> Void)? {
        get { self[OmniOpenToolEnvironmentKey.self] }
        set { self[OmniOpenToolEnvironmentKey.self] = newValue }
    }
}

enum OmniContrast {
    static func relativeLuminance(hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value), cleaned.count >= 6 else { return 0.5 }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        func linearize(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    static func swatchForeground(forHex hex: String) -> Color {
        relativeLuminance(hex: hex) > 0.52 ? Color.black.opacity(0.88) : Color.white
    }

    static func badgeForeground(_ color: Color, scheme: ColorScheme) -> Color {
        guard scheme == .light else { return color }
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.labelColor
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        nsColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if lum > 0.52 {
            // Darken bright accents (cyan/yellow/green) for WCAG AA legibility in Light Mode
            return Color(nsColor: NSColor(srgbRed: r * 0.52, green: g * 0.52, blue: b * 0.52, alpha: a))
        }
        return color
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return OmniL10n.loc("系统")
        case .dark: return OmniL10n.loc("深色")
        case .light: return OmniL10n.loc("浅色")
        }
    }

    var sfSymbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        }
    }
}

enum OmniHaptics {
    @MainActor
    static func alignment() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    @MainActor
    static func levelChange() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
    }

    @MainActor
    static func generic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
    }
}

enum OmniMotion {
    /// Critically damped default UI spring (`damping = 1.0`, zero overshoot).
    static let defaultSpring: Animation = .spring(response: 0.32, dampingFraction: 1.0)
    /// Critically damped snappy UI spring for controls and segmented indicators.
    static let snappy: Animation = .spring(response: 0.28, dampingFraction: 1.0)
    /// Critically damped structural layout spring.
    static let gentle: Animation = .spring(response: 0.36, dampingFraction: 1.0)
    /// Under-damped spring (`damping ~ 0.80`) reserved for momentum-driven drag/flick gestures.
    static let momentum: Animation = .spring(response: 0.34, dampingFraction: 0.80)
    /// Apple PiP / repositioning spring (`damping = 1.0`, `response = 0.4`).
    static let reposition: Animation = .spring(response: 0.40, dampingFraction: 1.0)
    /// Gentle opacity cross-fade equivalent when Reduce Motion is active.
    static let reduced: Animation = .easeOut(duration: 0.15)

    static func animation(_ base: Animation, reducedMotion: Bool) -> Animation {
        reducedMotion ? reduced : base
    }

    @MainActor static var isReducedMotionEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    @MainActor static var isReducedTransparencyEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    @MainActor static var isIncreasedContrastEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    static var appleEaseOut: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    }
}

enum OmniPalette {
    static func windowBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.082, green: 0.082, blue: 0.090)
            : Color(red: 0.961, green: 0.961, blue: 0.969)
    }

    static func cardFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.118, green: 0.118, blue: 0.130, opacity: 0.96)
            : Color.white
    }

    static func elevatedFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.152, green: 0.152, blue: 0.168)
            : Color.white
    }

    static func subtleSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.04)
    }

    static func insetFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.062, green: 0.062, blue: 0.070)
            : Color(red: 0.925, green: 0.925, blue: 0.937)
    }

    static func codeSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.070, green: 0.070, blue: 0.078)
            : Color(red: 0.984, green: 0.984, blue: 0.990)
    }

    static func borderColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.075)
    }

    static func borderColor(_ scheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return borderColor(scheme) }
        return scheme == .dark
            ? Color.white.opacity(0.28)
            : Color.black.opacity(0.24)
    }

    static func specularBorder(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color.white.opacity(0.70), Color.black.opacity(0.09)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    static func topSpecularBorder(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.22), Color.white.opacity(0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color.white.opacity(0.85), Color.black.opacity(0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    static func shadowColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.22) : Color.black.opacity(0.045)
    }
}

enum OmniFont {
    static let heroMetric = Font.system(size: 22, weight: .bold)
    static let cardTitle = Font.system(size: 13.5, weight: .semibold)
    static let body = Font.system(size: 13, weight: .regular)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let secondary = Font.system(size: 12, weight: .regular)
    static let secondaryMedium = Font.system(size: 12, weight: .medium)
    static let caption = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 12.5, design: .monospaced)
    static let monoSmall = Font.system(size: 11.5, design: .monospaced)

    // Optical size-specific tracking tokens (negative on headings/hero metrics, slightly positive on tiny labels)
    static let displayTracking: CGFloat = -0.35
    static let headingTracking: CGFloat = -0.22
    static let captionTracking: CGFloat = 0.15
}

struct VisualEffectView: NSViewRepresentable {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        applyConfiguration(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        applyConfiguration(to: nsView)
    }

    private func applyConfiguration(to view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = blendingMode
        if reduceTransparency || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            view.state = .inactive
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        } else {
            view.state = state
            view.layer?.backgroundColor = nil
        }
    }
}

private struct OmniGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let shape: S
    var material: Material = .ultraThinMaterial

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(OmniPalette.elevatedFill(colorScheme))
                } else {
                    shape.fill(material)
                }
            }
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(OmniPalette.borderColor(colorScheme, increasedContrast: true), lineWidth: 1.25)
                } else {
                    shape.strokeBorder(OmniPalette.topSpecularBorder(colorScheme), lineWidth: 0.75)
                }
            }
    }
}

extension View {
    func omniGlassSurface<S: InsettableShape>(_ shape: S, material: Material = .ultraThinMaterial) -> some View {
        modifier(OmniGlassSurfaceModifier(shape: shape, material: material))
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (10, 132, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }
}

struct OmniCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = 11
    var highlightBorder: Color? = nil
    var fillWidth: Bool = true
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: fillWidth ? .infinity : nil, alignment: .leading)
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(reduceTransparency ? OmniPalette.elevatedFill(colorScheme) : OmniPalette.cardFill(colorScheme))
            )
            .overlay(
                Group {
                    if let highlightBorder {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(highlightBorder, lineWidth: contrast == .increased ? 1.4 : 1.1)
                    } else if contrast == .increased {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(OmniPalette.borderColor(colorScheme, increasedContrast: true), lineWidth: 1.15)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(OmniPalette.specularBorder(colorScheme), lineWidth: 0.75)
                    }
                }
            )
            .shadow(color: OmniPalette.shadowColor(colorScheme), radius: 3.5, y: 1.5)
    }
}

private struct OmniInteractivePressWrapper<BodyView: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isPressed: Bool
    @ViewBuilder let content: () -> BodyView

    var body: some View {
        content()
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isPressed)
    }
}

struct OmniInteractiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OmniInteractivePressWrapper(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

enum OmniActionRole {
    case primary
    case secondary
    case destructive
}

struct OmniActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var systemImage: String? = nil
    var role: OmniActionRole = .secondary
    var tint: Color = .accentColor
    var height: CGFloat = 30
    let action: () -> Void

    @State private var isHovered = false

    private var fillColor: Color {
        switch role {
        case .primary:
            return isHovered ? tint.opacity(0.9) : tint
        case .secondary:
            return isHovered ? OmniPalette.elevatedFill(colorScheme) : OmniPalette.subtleSurface(colorScheme)
        case .destructive:
            return isHovered ? Color.red.opacity(0.22) : Color.red.opacity(0.14)
        }
    }

    private var foreground: Color {
        switch role {
        case .primary: return .white
        case .secondary: return .primary
        case .destructive: return .red
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 11)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(role == .primary ? Color.clear : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .onHover { isHovered = $0 }
    }
}

struct OmniPillToggle: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    @Binding var isOn: Bool
    var systemImage: String? = nil

    var body: some View {
        Button {
            withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                isOn.toggle()
            }
            OmniHaptics.alignment()
        } label: {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11))
                } else {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11.5))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.15) : OmniPalette.subtleSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(isOn ? Color.accentColor.opacity(0.4) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
            )
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }
}

struct OmniSegmentedControl<Option: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var segNS
    let options: [(value: Option, label: String)]
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let isSelected = selection == option.value
                Button {
                    withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                        selection = option.value
                    }
                    OmniHaptics.alignment()
                } label: {
                    Text(option.label)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(OmniPalette.elevatedFill(colorScheme))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(OmniPalette.topSpecularBorder(colorScheme), lineWidth: 0.5)
                                    )
                                    .shadow(color: OmniPalette.shadowColor(colorScheme), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "omniSegCapsule", in: segNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(OmniPalette.insetFill(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
        )
    }
}

struct ShortcutBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(OmniFont.captionTracking)
            .foregroundStyle(Color.primary.opacity(0.88))
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.65)
            )
    }
}

struct OmniBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String
    var color: Color = .accentColor
    var showDot: Bool = false

    var body: some View {
        let fg = OmniContrast.badgeForeground(color, scheme: colorScheme)
        HStack(spacing: 4.5) {
            if showDot {
                Circle()
                    .fill(color)
                    .frame(width: 5.5, height: 5.5)
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .tracking(OmniFont.captionTracking)
                .monospacedDigit()
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(colorScheme == .light ? 0.16 : 0.14)))
        .foregroundStyle(fg)
    }
}

struct OmniToolHeaderBar<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.45)
        }
    }
}

struct CopyActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let valueToCopy: String
    var toastMessage: String = OmniL10n.loc("已复制到剪贴板")
    var compact: Bool = false

    @State private var copied = false

    var body: some View {
        Button {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(valueToCopy, forType: .string)
            withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                copied = true
            }
            OmniHaptics.alignment()
            ToastHUDController.shared.show(message: toastMessage, symbol: "checkmark.circle.fill", accent: .green)
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(OmniMotion.animation(OmniMotion.reduced, reducedMotion: reduceMotion)) {
                    copied = false
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: compact ? 10.5 : 11, weight: .medium))
                Text(copied ? OmniL10n.loc("已复制") : title)
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(copied ? Color.green : Color.primary)
            .padding(.horizontal, compact ? 8 : 10)
            .frame(height: compact ? 26 : 28)
            .background(
                RoundedRectangle(cornerRadius: compact ? 5.5 : 7, style: .continuous)
                    .fill(copied ? Color.green.opacity(0.14) : OmniPalette.subtleSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 5.5 : 7, style: .continuous)
                    .strokeBorder(copied ? Color.green.opacity(0.35) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
            )
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }
}

struct SectionTitleHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .tracking(OmniFont.headingTracking)
            if let subtitle {
                Text(subtitle)
                    .font(OmniFont.secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct OmniSearchField: View {
    @Environment(\.colorScheme) private var colorScheme
    let placeholder: String
    @Binding var text: String
    var trailingBadge: String? = nil

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            } else if let trailingBadge {
                ShortcutBadge(text: trailingBadge)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(OmniPalette.insetFill(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
        )
    }
}

struct OmniTextField: View {
    @Environment(\.colorScheme) private var colorScheme
    let placeholder: String
    @Binding var text: String
    var monospaced: Bool = true

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: monospaced ? .monospaced : .default))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(OmniPalette.insetFill(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
            )
    }
}

struct OmniRingGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let progress: Double
    let valueText: String
    let label: String
    var sublabel: String? = nil
    var tint: Color = .blue
    var size: CGFloat = 74
    var lineWidth: CGFloat = 7

    private var clamped: Double {
        max(0, min(1, progress))
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)

                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(
                            colors: [tint.opacity(0.75), tint],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(OmniMotion.animation(OmniMotion.defaultSpring, reducedMotion: reduceMotion), value: clamped)

                Text(valueText)
                    .font(.system(size: size * 0.22, weight: .bold))
                    .tracking(OmniFont.displayTracking)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(width: size, height: size)

            VStack(spacing: 2) {
                Text(label)
                    .font(OmniFont.secondaryMedium)
                if let sublabel {
                    Text(sublabel)
                        .font(OmniFont.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
    }
}

struct OmniStackedSegment: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let color: Color
}

struct OmniStackedBar: View {
    let segments: [OmniStackedSegment]
    var height: CGFloat = 10

    private var visibleSegments: [OmniStackedSegment] {
        segments.filter { $0.value > 0 }
    }

    private var total: Double {
        max(1e-6, visibleSegments.reduce(0) { $0 + $1.value })
    }

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 1.5
            let totalSpacing = CGFloat(max(0, visibleSegments.count - 1)) * spacing
            let availableWidth = max(0, geo.size.width - totalSpacing)
            HStack(spacing: spacing) {
                ForEach(visibleSegments) { seg in
                    let width = max(0, availableWidth * (seg.value / total))
                    if width > 0.5 {
                        Rectangle()
                            .fill(seg.color)
                            .frame(width: width)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.07))
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

struct OmniCodeEditor: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    @Binding var text: String
    var showPasteClear: Bool = true
    var language: OmniSyntaxLanguage = .plain
    var showLineNumbers: Bool = true
    var placeholder: String = ""

    private var lineCount: Int {
        text.isEmpty ? 0 : text.components(separatedBy: .newlines).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(OmniFont.secondaryMedium)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(OmniL10n.locf("%@ 行 · %@ 字符", "\(lineCount)", "\(text.count)"))
                    .font(OmniFont.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()

                if showPasteClear {
                    Button {
                        if let clip = NSPasteboard.general.string(forType: .string) {
                            text = clip
                        }
                    } label: {
                        Text(OmniL10n.loc("粘贴"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 5.5).fill(Color.accentColor.opacity(0.12)))
                    }
                    .buttonStyle(.plain)

                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            Text(OmniL10n.loc("清空"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(RoundedRectangle(cornerRadius: 5.5).fill(OmniPalette.subtleSurface(colorScheme)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            NativeCodeTextView(
                text: $text,
                isEditable: true,
                language: language,
                showLineNumbers: showLineNumbers,
                placeholder: placeholder
            )
            .clipped()
            .background(OmniPalette.codeSurface(colorScheme))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
        )
    }
}

struct OmniCodeViewer: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let text: String
    var language: OmniSyntaxLanguage = .plain
    var showLineNumbers: Bool = true

    private var lineCount: Int {
        text.isEmpty ? 0 : text.components(separatedBy: .newlines).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(OmniFont.secondaryMedium)
                    .foregroundStyle(.secondary)
                Spacer()
                if !text.isEmpty {
                    Text(OmniL10n.locf("%@ 行 · %@ 字符", "\(lineCount)", "\(text.count)"))
                        .font(OmniFont.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                    CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: text, compact: true)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            NativeCodeTextView(
                text: .constant(text.isEmpty ? "" : text),
                isEditable: false,
                language: language,
                showLineNumbers: showLineNumbers,
                placeholder: "—"
            )
            .clipped()
            .background(OmniPalette.codeSurface(colorScheme))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
        )
    }
}

struct OmniEmptyState: View {
    let icon: String
    let title: String
    let subtitle: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.05))
                    .frame(width: 52, height: 52)
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                Text(subtitle)
                    .font(OmniFont.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
            if let actionTitle, let action {
                OmniActionButton(title: actionTitle, role: .primary, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

private final class CachedProcessIconBox {
    let image: NSImage?
    let cachedAt: TimeInterval

    init(image: NSImage?, cachedAt: TimeInterval) {
        self.image = image
        self.cachedAt = cachedAt
    }
}

struct ProcessIconView: View {
    let pid: Int32
    var size: CGFloat = 18

    private static let iconCache: NSCache<NSNumber, CachedProcessIconBox> = {
        let cache = NSCache<NSNumber, CachedProcessIconBox>()
        cache.countLimit = 256
        return cache
    }()

    private static let appIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 128
        return cache
    }()

    private static let genericPlaceholderSignatures: [Data] = [
        NSWorkspace.shared.icon(for: .applicationBundle),
        NSWorkspace.shared.icon(for: .executable),
        NSWorkspace.shared.icon(forFile: "/__omnikit_missing__.app")
    ].compactMap { renderedSignature(of: $0) }

    private static func renderedSignature(of image: NSImage) -> Data? {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 16,
            pixelsHigh: 16,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
        NSGraphicsContext.restoreGraphicsState()
        return rep.tiffRepresentation
    }

    private static func isGenericPlaceholder(_ image: NSImage) -> Bool {
        guard let sig = renderedSignature(of: image) else { return true }
        return genericPlaceholderSignatures.contains(sig)
    }

    private static func resolveIcon(for pid: Int32) -> NSImage? {
        let now = Date().timeIntervalSinceReferenceDate
        let key = NSNumber(value: pid)
        if let cached = iconCache.object(forKey: key), now - cached.cachedAt < 20 {
            return cached.image
        }

        var result: NSImage?
        var buffer = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            let path = String(cString: buffer)
            if let range = path.range(of: ".app/") {
                let appPath = String(path[..<range.upperBound].dropLast())
                if let appCached = appIconCache.object(forKey: appPath as NSString) {
                    result = appCached
                } else if FileManager.default.fileExists(atPath: appPath) {
                    let icon = NSWorkspace.shared.icon(forFile: appPath)
                    if !isGenericPlaceholder(icon) {
                        appIconCache.setObject(icon, forKey: appPath as NSString)
                        result = icon
                    }
                }
            }
        }
        if result == nil,
           let app = NSRunningApplication(processIdentifier: pid),
           app.activationPolicy == .regular,
           let bundleURL = app.bundleURL,
           !bundleURL.path.contains("/Contents/"),
           let icon = app.icon,
           !isGenericPlaceholder(icon) {
            result = icon
        }

        iconCache.setObject(CachedProcessIconBox(image: result, cachedAt: now), forKey: key)
        return result
    }

    var body: some View {
        if let img = Self.resolveIcon(for: pid) {
            Image(nsImage: img)
                .resizable()
                .frame(width: size, height: size)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: max(4, size * 0.24), style: .continuous)
                    .fill(Color.primary.opacity(0.085))
                    .frame(width: size, height: size)
                Image(systemName: "terminal")
                    .font(.system(size: size * 0.54, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct FileIconView: View {
    let path: String
    var size: CGFloat = 24

    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 300
        return c
    }()

    private static func hasVisiblePixels(_ image: NSImage) -> Bool {
        guard !image.representations.isEmpty else { return false }
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 16,
            pixelsHigh: 16,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return true }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return true }
        for idx in stride(from: 3, to: 16 * 16 * 4, by: 4) where data[idx] > 10 {
            return true
        }
        return false
    }

    private static func icon(for path: String) -> NSImage? {
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: path)
        if hasVisiblePixels(img) {
            cache.setObject(img, forKey: key)
            return img
        }
        if path.lowercased().hasSuffix(".app") {
            let bundleURL = URL(fileURLWithPath: path, isDirectory: true)
            let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
            if let info = NSDictionary(contentsOf: plistURL) as? [String: Any],
               let rawIcon = (info["CFBundleIconFile"] as? String) ?? (info["CFBundleIconName"] as? String) {
                let resources = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
                let candidates = [rawIcon, rawIcon + ".icns", rawIcon + ".png"]
                for name in candidates {
                    let candidateURL = resources.appendingPathComponent(name)
                    if let loaded = NSImage(contentsOf: candidateURL), hasVisiblePixels(loaded) {
                        cache.setObject(loaded, forKey: key)
                        return loaded
                    }
                }
            }
            if let contents = try? FileManager.default.contentsOfDirectory(
                at: bundleURL.appendingPathComponent("Contents/Resources"),
                includingPropertiesForKeys: nil
            ),
               let firstIcns = contents.first(where: { $0.pathExtension.lowercased() == "icns" }),
               let loaded = NSImage(contentsOf: firstIcns),
               hasVisiblePixels(loaded) {
                cache.setObject(loaded, forKey: key)
                return loaded
            }
        }
        return nil
    }

    private var fallbackSymbol: String {
        if path.lowercased().hasSuffix(".app") { return "app.fill" }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return "folder.fill"
        }
        return "doc.fill"
    }

    var body: some View {
        if let img = Self.icon(for: path) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: max(5, size * 0.24), style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: size, height: size)
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}
