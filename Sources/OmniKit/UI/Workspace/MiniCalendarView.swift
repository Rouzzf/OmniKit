import AppKit
import OmniKitCore
import SwiftUI

struct MiniCalendarView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var displayedYear: Int
    @State private var displayedMonth: Int
    @State private var selectedDate: Date = Date()
    @State private var authState: CalendarAuthState = CalendarMeetingEngine.authorizationStatus()
    @State private var events: [CalendarEventItem] = []

    init(appState: AppState) {
        self.appState = appState
        let now = Date()
        let cal = Calendar.current
        _displayedYear = State(initialValue: cal.component(.year, from: now))
        _displayedMonth = State(initialValue: cal.component(.month, from: now))
    }

    private var gridCells: [MonthDayCell] {
        CalendarMeetingEngine.buildMonthGrid(year: displayedYear, month: displayedMonth)
    }

    private var weekRows: [[MonthDayCell]] {
        stride(from: 0, to: gridCells.count, by: 7).map {
            Array(gridCells[$0..<min($0 + 7, gridCells.count)])
        }
    }

    private var selectedDayEvents: [CalendarEventItem] {
        let cal = Calendar.current
        return events.filter { cal.isDate($0.startDate, inSameDayAs: selectedDate) }
    }

    private var nextUpcomingMeeting: CalendarEventItem? {
        let now = Date()
        return events.first { $0.endDate > now && $0.meetingLink != nil }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Month Grid (Itsycal-inspired)
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text(monthHeaderTitle)
                        .font(.system(size: 16, weight: .bold))
                        .monospacedDigit()

                    Spacer()

                    Button {
                        shiftMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.bordered)

                    Button(appState.t("今天", "Today")) {
                        jumpToToday()
                    }
                    .buttonStyle(.bordered)
                    .font(.system(size: 11.5))

                    Button {
                        shiftMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.bordered)
                }

                // Weekday headers
                let weekdayLabels = OmniL10n.resolvedLanguage(for: appState.appLanguage) == .en
                    ? ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                    : [OmniL10n.loc("一"), OmniL10n.loc("二"), OmniL10n.loc("三"), OmniL10n.loc("四"), OmniL10n.loc("五"), OmniL10n.loc("六"), OmniL10n.loc("日")]
                HStack(spacing: 4) {
                    Text(appState.t("周", "Wk"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 24)
                    ForEach(Array(weekdayLabels.enumerated()), id: \.offset) { idx, wd in
                        Text(wd)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(idx >= 5 ? Color.orange.opacity(0.85) : Color.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                VStack(spacing: 4) {
                    ForEach(Array(weekRows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 4) {
                            Text("\(row.first?.weekOfYear ?? 1)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 24)

                            ForEach(row) { cell in
                                let isSelected = Calendar.current.isDate(cell.date, inSameDayAs: selectedDate)
                                let hasEvents = events.contains { Calendar.current.isDate($0.startDate, inSameDayAs: cell.date) }
                                Button {
                                    selectedDate = cell.date
                                } label: {
                                    VStack(spacing: 1) {
                                        Text("\(cell.dayNumber)")
                                            .font(.system(size: 12.5, weight: cell.isToday || isSelected ? .bold : .regular, design: .monospaced))
                                            .foregroundStyle(
                                                cell.isToday ? .white : (cell.isInCurrentMonth ? .primary : .secondary.opacity(0.45))
                                            )
                                        HStack(spacing: 2) {
                                            if !cell.lunarLabel.isEmpty {
                                                Text(cell.lunarLabel)
                                                    .font(.system(size: 8.5, weight: cell.isLunarFestival ? .semibold : .regular))
                                                    .foregroundStyle(
                                                        cell.isToday
                                                            ? .white.opacity(0.92)
                                                            : (cell.isLunarFestival
                                                                ? Color.orange
                                                                : (cell.isInCurrentMonth ? Color.secondary.opacity(0.8) : Color.secondary.opacity(0.35)))
                                                    )
                                                    .lineLimit(1)
                                            }
                                            if hasEvents {
                                                Circle()
                                                    .fill(cell.isToday ? Color.white : Color.accentColor)
                                                    .frame(width: 3.5, height: 3.5)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(cell.isToday ? Color.accentColor : (isSelected ? Color.accentColor.opacity(0.18) : Color.clear))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding(16)
            .frame(width: 345)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            // Right Agenda & One-Click Meeting Join (MeetingBar-inspired)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(selectedDateTitle)
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    if authState == .authorized {
                        OmniActionButton(title: appState.t("刷新日程", "Refresh"), systemImage: "arrow.clockwise", role: .secondary, height: 24) {
                            reloadEvents()
                        }
                    }
                }

                if authState != .authorized {
                    OmniCard(padding: 16, highlightBorder: Color.accentColor.opacity(0.35)) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.plus")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                                Text(authState == .notDetermined
                                     ? appState.t("连接系统日历以启用会议提醒", "Connect macOS Calendar for Meeting Alerts")
                                     : appState.t("系统日历权限未开启", "Calendar Permission Required"))
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            Text(appState.t("授权后可同步 macOS 日历日程，自动识别 Zoom / Google Meet / Teams / 腾讯会议 / 飞书会议链接并一键入会。",
                                            "Sync events and detect Zoom, Google Meet, Teams, Tencent & Feishu meeting URLs for 1-click join."))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                if authState == .notDetermined {
                                    OmniActionButton(title: appState.t("授权读取日历", "Grant Calendar Access"), systemImage: "checkmark.shield", role: .primary) {
                                        Task {
                                            _ = await CalendarMeetingEngine.requestAccess()
                                            authState = CalendarMeetingEngine.authorizationStatus()
                                            appState.permissionManager.refresh()
                                            reloadEvents()
                                        }
                                    }
                                } else {
                                    OmniActionButton(title: appState.t("打开系统日历隐私设置", "Open Calendar Privacy Settings"), role: .secondary) {
                                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                            NSWorkspace.shared.open(url)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if let next = nextUpcomingMeeting, let link = next.meetingLink {
                    OmniCard(padding: 12, highlightBorder: .pink.opacity(0.5)) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    OmniBadge(
                                        text: CalendarMeetingEngine.relativeCountdownLabel(
                                            to: next.startDate,
                                            endDate: next.endDate,
                                            lang: appState.appLanguage
                                        ),
                                        color: .pink,
                                        showDot: true
                                    )
                                    OmniBadge(text: link.provider, color: .blue)
                                }
                                Text(next.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            Spacer()
                            OmniActionButton(title: appState.t("立即入会", "Join Now"), systemImage: "video.fill", role: .primary) {
                                NSWorkspace.shared.open(link.url)
                            }
                        }
                    }
                }

                if selectedDayEvents.isEmpty {
                    OmniEmptyState(
                        icon: "calendar",
                        title: authState == .authorized
                            ? appState.t("当日暂无日程安排", "No Events on This Day")
                            : appState.t("暂未同步日历日程", "Calendar Not Connected"),
                        subtitle: appState.t("可在左侧点击任意日期浏览排期与周数", "Select any date on the left to inspect schedule & week numbers")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(selectedDayEvents) { ev in
                                OmniCard(padding: 11) {
                                    HStack(spacing: 10) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color(hex: ev.calendarColorHex))
                                            .frame(width: 4, height: 34)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(ev.title)
                                                .font(.system(size: 13, weight: .semibold))
                                            HStack(spacing: 8) {
                                                Text(formatTimeSpan(ev))
                                                    .font(.system(size: 11.5, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                Text(ev.calendarTitle)
                                                    .font(OmniFont.caption)
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }

                                        Spacer()

                                        if let link = ev.meetingLink {
                                            OmniActionButton(title: appState.t("入会", "Join"), systemImage: "video.fill", role: .secondary, height: 26) {
                                                NSWorkspace.shared.open(link.url)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear {
            authState = CalendarMeetingEngine.authorizationStatus()
            if authState == .authorized {
                reloadEvents()
            }
        }
    }

    private var monthHeaderTitle: String {
        if OmniL10n.resolvedLanguage(for: appState.appLanguage) == .en {
            let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1)
            if let d = Calendar.current.date(from: comps) {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US")
                df.dateFormat = "MMM yyyy"
                return df.string(from: d)
            }
        }
        return OmniL10n.locf("%@年 %@月", "\(String(displayedYear))", "\(displayedMonth)")
    }

    private var selectedDateTitle: String {
        let isEn = OmniL10n.resolvedLanguage(for: appState.appLanguage) == .en
        let df = DateFormatter()
        df.locale = Locale(identifier: isEn ? "en_US" : "zh_CN")
        df.dateFormat = isEn ? "EEEE, MMM d" : OmniL10n.loc("M月d日 EEEE")
        return df.string(from: selectedDate)
    }

    private func formatTimeSpan(_ ev: CalendarEventItem) -> String {
        if ev.isAllDay { return appState.t("全天", "All Day") }
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return "\(df.string(from: ev.startDate)) – \(df.string(from: ev.endDate))"
    }

    private func shiftMonth(by delta: Int) {
        let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1)
        if let base = Calendar.current.date(from: comps),
           let next = Calendar.current.date(byAdding: .month, value: delta, to: base) {
            displayedYear = Calendar.current.component(.year, from: next)
            displayedMonth = Calendar.current.component(.month, from: next)
            reloadEvents()
        }
    }

    private func jumpToToday() {
        let now = Date()
        selectedDate = now
        displayedYear = Calendar.current.component(.year, from: now)
        displayedMonth = Calendar.current.component(.month, from: now)
        reloadEvents()
    }

    private func reloadEvents() {
        guard authState == .authorized else { return }
        let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1)
        guard let monthStart = Calendar.current.date(from: comps),
              let gridStart = Calendar.current.date(byAdding: .day, value: -7, to: monthStart),
              let gridEnd = Calendar.current.date(byAdding: .day, value: 45, to: monthStart) else {
            return
        }
        events = CalendarMeetingEngine.fetchEvents(from: gridStart, to: gridEnd)
    }
}
