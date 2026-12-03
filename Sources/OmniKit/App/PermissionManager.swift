import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class PermissionManager {
    private(set) var hasScreenRecording: Bool = false
    private(set) var hasAccessibility: Bool = false
    private(set) var hasCalendar: Bool = false

    init() {
        refresh()
    }

    func refresh() {
        hasScreenRecording = CGPreflightScreenCaptureAccess()
        hasAccessibility = AXIsProcessTrusted()
        hasCalendar = (CalendarMeetingEngine.authorizationStatus() == .authorized)
    }

    func isGranted(_ permission: SystemPermission) -> Bool {
        switch permission {
        case .screenRecording:
            return hasScreenRecording
        case .accessibility:
            return hasAccessibility
        case .calendar:
            return hasCalendar
        }
    }

    func request(_ permission: SystemPermission) {
        switch permission {
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
            openSystemSettings(for: .screenRecording)
        case .accessibility:
            let key = "AXTrustedCheckOptionPrompt" as CFString
            let options = [key: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        case .calendar:
            Task { @MainActor [weak self] in
                let granted = await CalendarMeetingEngine.requestAccess()
                self?.refresh()
                if !granted {
                    self?.openSystemSettings(for: .calendar)
                }
            }
        }
        refresh()
    }

    func openSystemSettings(for permission: SystemPermission) {
        let urlString: String
        switch permission {
        case .screenRecording:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .calendar:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
