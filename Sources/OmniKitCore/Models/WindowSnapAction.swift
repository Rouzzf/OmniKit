import CoreGraphics
import Foundation

public enum WindowSnapAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case maximize
    case almostMaximize
    case center
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case leftThird
    case centerThird
    case rightThird
    case nextDisplay
    case previousDisplay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: return OmniL10n.loc("左半屏")
        case .rightHalf: return OmniL10n.loc("右半屏")
        case .topHalf: return OmniL10n.loc("上半屏")
        case .bottomHalf: return OmniL10n.loc("下半屏")
        case .maximize: return OmniL10n.loc("最大化")
        case .almostMaximize: return OmniL10n.loc("居中大窗 (90%)")
        case .center: return OmniL10n.loc("居中 (65%)")
        case .topLeft: return OmniL10n.loc("左上四分屏")
        case .topRight: return OmniL10n.loc("右上四分屏")
        case .bottomLeft: return OmniL10n.loc("左下四分屏")
        case .bottomRight: return OmniL10n.loc("右下四分屏")
        case .leftThird: return OmniL10n.loc("左三分之一")
        case .centerThird: return OmniL10n.loc("中三分之一")
        case .rightThird: return OmniL10n.loc("右三分之一")
        case .nextDisplay: return OmniL10n.loc("移至下一显示器")
        case .previousDisplay: return OmniL10n.loc("移至上一显示器")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .maximize: return "rectangle.inset.filled"
        case .almostMaximize: return "macwindow"
        case .center: return "rectangle.center.inset.filled"
        case .topLeft: return "rectangle.split.2x2"
        case .topRight: return "rectangle.split.2x2"
        case .bottomLeft: return "rectangle.split.2x2"
        case .bottomRight: return "rectangle.split.2x2"
        case .leftThird: return "rectangle.split.3x1"
        case .centerThird: return "rectangle.split.3x1"
        case .rightThird: return "rectangle.split.3x1"
        case .nextDisplay: return "display.2"
        case .previousDisplay: return "display.2"
        }
    }

    public var defaultShortcutLabel: String? {
        switch self {
        case .leftHalf: return "⌃⌥←"
        case .rightHalf: return "⌃⌥→"
        case .topHalf: return "⌃⌥↑"
        case .bottomHalf: return "⌃⌥↓"
        case .maximize: return "⌃⌥↩"
        case .center: return "⌃⌥C"
        default: return nil
        }
    }
}

public enum WindowSnapGeometry {
    /// Computes the target CGRect in AppKit screen coordinates (bottom-left origin) within `visibleFrame`.
    public static func targetRect(
        for action: WindowSnapAction,
        in visibleFrame: CGRect,
        currentWindowSize: CGSize? = nil,
        gap: CGFloat = 0
    ) -> CGRect {
        let x = visibleFrame.origin.x + gap
        let y = visibleFrame.origin.y + gap
        let w = max(100, visibleFrame.width - gap * 2)
        let h = max(100, visibleFrame.height - gap * 2)

        switch action {
        case .leftHalf:
            return CGRect(x: x, y: y, width: floor(w / 2), height: h)
        case .rightHalf:
            let half = floor(w / 2)
            return CGRect(x: x + (w - half), y: y, width: half, height: h)
        case .topHalf:
            let half = floor(h / 2)
            return CGRect(x: x, y: y + (h - half), width: w, height: half)
        case .bottomHalf:
            return CGRect(x: x, y: y, width: w, height: floor(h / 2))
        case .maximize:
            return CGRect(x: x, y: y, width: w, height: h)
        case .almostMaximize:
            let targetW = floor(w * 0.90)
            let targetH = floor(h * 0.90)
            return CGRect(
                x: x + floor((w - targetW) / 2),
                y: y + floor((h - targetH) / 2),
                width: targetW,
                height: targetH
            )
        case .center:
            let targetW = floor(w * 0.65)
            let targetH = floor(h * 0.72)
            return CGRect(
                x: x + floor((w - targetW) / 2),
                y: y + floor((h - targetH) / 2),
                width: targetW,
                height: targetH
            )
        case .topLeft:
            let halfW = floor(w / 2)
            let halfH = floor(h / 2)
            return CGRect(x: x, y: y + (h - halfH), width: halfW, height: halfH)
        case .topRight:
            let halfW = floor(w / 2)
            let halfH = floor(h / 2)
            return CGRect(x: x + (w - halfW), y: y + (h - halfH), width: halfW, height: halfH)
        case .bottomLeft:
            return CGRect(x: x, y: y, width: floor(w / 2), height: floor(h / 2))
        case .bottomRight:
            let halfW = floor(w / 2)
            return CGRect(x: x + (w - halfW), y: y, width: halfW, height: floor(h / 2))
        case .leftThird:
            return CGRect(x: x, y: y, width: floor(w / 3), height: h)
        case .centerThird:
            let third = floor(w / 3)
            return CGRect(x: x + third, y: y, width: third, height: h)
        case .rightThird:
            let third = floor(w / 3)
            return CGRect(x: x + (w - third), y: y, width: third, height: h)
        case .nextDisplay, .previousDisplay:
            if let current = currentWindowSize {
                let targetW = min(w, max(320, current.width))
                let targetH = min(h, max(240, current.height))
                return CGRect(
                    x: x + floor((w - targetW) / 2),
                    y: y + floor((h - targetH) / 2),
                    width: targetW,
                    height: targetH
                )
            }
            return CGRect(x: x, y: y, width: w, height: h)
        }
    }

    /// Converts an AppKit screen-coordinate rect (bottom-left origin relative to primary screen)
    /// into Accessibility API coordinates (top-left origin relative to primary screen).
    public static func toAXCoordinates(appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let axY = primaryScreenHeight - appKitRect.origin.y - appKitRect.height
        return CGRect(x: appKitRect.origin.x, y: axY, width: appKitRect.width, height: appKitRect.height)
    }

    /// Converts an Accessibility API rect (top-left origin) into AppKit screen coordinates (bottom-left origin).
    public static func fromAXCoordinates(axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let appKitY = primaryScreenHeight - axRect.origin.y - axRect.height
        return CGRect(x: axRect.origin.x, y: appKitY, width: axRect.width, height: axRect.height)
    }
}
