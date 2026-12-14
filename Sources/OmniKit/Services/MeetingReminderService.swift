import AppKit
import Foundation
import Observation
import OmniKitCore
import SwiftUI

@Observable
@MainActor
final class MeetingReminderService {
    private(set) var nextUpcomingMeeting: CalendarEventItem?
    private(set) var menuBarShortLabel: String?

    private let smokeTestMode: Bool
    private var isModuleEnabled = true
    private var isPausedForSleep = false
    private var pollTimer: Timer?
    private var dismissedIDs: Set<String> = []
    private var reminderPanel: MeetingReminderPanel?

    init(smokeTestMode: Bool = false) {
        self.smokeTestMode = smokeTestMode
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if enabled && !smokeTestMode && !isPausedForSleep {
            startPolling()
        } else {
            stopPolling()
            nextUpcomingMeeting = nil
            menuBarShortLabel = nil
            dismissBanner()
        }
    }

    func pauseForSleep() {
        isPausedForSleep = true
        stopPolling()
    }

    func resumeFromSleep() {
        isPausedForSleep = false
        if isModuleEnabled && !smokeTestMode {
            startPolling()
        }
    }

    func shutdown() {
        stopPolling()
        dismissBanner()
    }

    func dismissBanner(for eventID: String? = nil) {
        if let eventID {
            dismissedIDs.insert(eventID)
        }
        reminderPanel?.orderOut(nil)
        reminderPanel = nil
    }

    @ObservationIgnored private var refreshGeneration: Int = 0

    func refreshNow() {
        guard !smokeTestMode, isModuleEnabled, !isPausedForSleep else { return }
        guard CalendarMeetingEngine.authorizationStatus() == .authorized else {
            nextUpcomingMeeting = nil
            menuBarShortLabel = nil
            return
        }

        refreshGeneration &+= 1
        let gen = refreshGeneration
        let now = Date()
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: now)
        let lookaheadEnd = now.addingTimeInterval(12 * 3600)

        Task { @MainActor [weak self] in
            let events = await Task.detached(priority: .utility) {
                CalendarMeetingEngine.fetchEvents(from: startOfDay, to: lookaheadEnd)
                    .filter { !$0.isAllDay && $0.endDate > now }
            }.value
            guard let self, self.refreshGeneration == gen, !self.isPausedForSleep, self.isModuleEnabled else { return }

            let upcoming = events.first(where: { $0.meetingLink != nil }) ?? events.first
            self.nextUpcomingMeeting = upcoming

            if let next = upcoming {
                let delta = next.startDate.timeIntervalSince(now)
                if delta <= 0 && next.endDate > now {
                    self.menuBarShortLabel = OmniL10n.loc("开会中")
                } else if delta > 0 && delta <= 3600 {
                    let mins = max(1, Int(ceil(delta / 60.0)))
                    self.menuBarShortLabel = OmniL10n.locf("%@m 会议", "\(mins)")
                } else {
                    self.menuBarShortLabel = nil
                }

                // Trigger 3-minute floating pre-meeting banner if the meeting has a joinable URL
                if let link = next.meetingLink,
                   delta >= -30 && delta <= 180,
                   !self.dismissedIDs.contains(next.id) {
                    self.showBanner(for: next, link: link, now: now)
                }
            } else {
                self.menuBarShortLabel = nil
            }
        }
    }

    private func startPolling() {
        refreshNow()
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func showBanner(for event: CalendarEventItem, link: CalendarMeetingLink, now: Date) {
        dismissedIDs.insert(event.id)
        reminderPanel?.orderOut(nil)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 336
        let height: CGFloat = 104
        let rect = NSRect(x: vf.maxX - width - 16, y: vf.maxY - height - 14, width: width, height: height)

        let panel = MeetingReminderPanel(
            rect: rect,
            event: event,
            link: link,
            countdownLabel: CalendarMeetingEngine.relativeCountdownLabel(to: event.startDate, endDate: event.endDate, now: now),
            onJoin: { [weak self] in
                NSWorkspace.shared.open(link.url)
                self?.dismissBanner(for: event.id)
            },
            onDismiss: { [weak self] in
                self?.dismissBanner(for: event.id)
            }
        )
        panel.orderFrontRegardless()
        reminderPanel = panel
    }
}

private final class MeetingReminderPanel: NSPanel {
    init(
        rect: NSRect,
        event: CalendarEventItem,
        link: CalendarMeetingLink,
        countdownLabel: String,
        onJoin: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(
            rootView: MeetingReminderCardView(
                event: event,
                link: link,
                countdownLabel: countdownLabel,
                onJoin: onJoin,
                onDismiss: onDismiss
            )
        )
    }
}

private struct MeetingReminderCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    let event: CalendarEventItem
    let link: CalendarMeetingLink
    let countdownLabel: String
    let onJoin: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "video.badge.checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.blue)
                Text(countdownLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.blue)
                OmniBadge(text: link.provider, color: .cyan)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if let loc = event.location, !loc.isEmpty {
                        Text(loc)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                OmniActionButton(title: OmniL10n.loc("一键入会"), systemImage: "video.fill", role: .primary, height: 28, action: onJoin)
            }
        }
        .padding(12)
        .frame(width: 336, height: 104)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.9)
        )
    }
}
