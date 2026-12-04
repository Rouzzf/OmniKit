import AppKit
import EventKit
import Foundation

public struct CalendarMeetingLink: Sendable, Equatable {
    public let provider: String
    public let url: URL

    public init(provider: String, url: URL) {
        self.provider = provider
        self.url = url
    }
}

public struct CalendarEventItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let calendarTitle: String
    public let calendarColorHex: String
    public let location: String?
    public let meetingLink: CalendarMeetingLink?
    public let notes: String?
    public let attendees: [String]

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarTitle: String,
        calendarColorHex: String,
        location: String?,
        meetingLink: CalendarMeetingLink?,
        notes: String? = nil,
        attendees: [String] = []
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.location = location
        self.meetingLink = meetingLink
        self.notes = notes
        self.attendees = attendees
    }
}

public struct MonthDayCell: Identifiable, Sendable, Equatable {
    public let id: String
    public let date: Date
    public let dayNumber: Int
    public let isInCurrentMonth: Bool
    public let isToday: Bool
    public let weekOfYear: Int
    public let lunarLabel: String
    public let isLunarFestival: Bool

    public init(
        id: String,
        date: Date,
        dayNumber: Int,
        isInCurrentMonth: Bool,
        isToday: Bool,
        weekOfYear: Int,
        lunarLabel: String = "",
        isLunarFestival: Bool = false
    ) {
        self.id = id
        self.date = date
        self.dayNumber = dayNumber
        self.isInCurrentMonth = isInCurrentMonth
        self.isToday = isToday
        self.weekOfYear = weekOfYear
        self.lunarLabel = lunarLabel
        self.isLunarFestival = isLunarFestival
    }
}

public enum CalendarAuthState: String, Sendable {
    case notDetermined
    case authorized
    case denied
}

/// Pure calendar month-grid builder, meeting-URL extractor (Zoom/Meet/Teams/Tencent/Feishu), and EventKit bridge.
public enum CalendarMeetingEngine {
    private static let sharedStore = EKEventStore()

    public static func authorizationStatus() -> CalendarAuthState {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess, .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .writeOnly, .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    public static func requestAccess() async -> Bool {
        if #available(macOS 14.0, *) {
            return (try? await sharedStore.requestFullAccessToEvents()) ?? false
        } else {
            return await withCheckedContinuation { continuation in
                sharedStore.requestAccess(to: .event) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    public static func fetchEvents(from start: Date, to end: Date) -> [CalendarEventItem] {
        guard authorizationStatus() == .authorized else { return [] }
        let predicate = sharedStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let rawEvents = sharedStore.events(matching: predicate)
        return rawEvents.map { ev in
            let combinedText = [ev.url?.absoluteString, ev.location, ev.notes]
                .compactMap { $0 }
                .joined(separator: "\n")
            let link = extractMeetingLink(from: combinedText)
            let hex = colorHex(from: ev.calendar.cgColor)
            let attendeeNames: [String] = (ev.attendees ?? []).compactMap { att in
                let clean = att.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !clean.isEmpty { return clean }
                let raw = att.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
                return raw.isEmpty ? nil : raw
            }
            return CalendarEventItem(
                id: ev.eventIdentifier ?? UUID().uuidString,
                title: ev.title ?? "无标题日程",
                startDate: ev.startDate,
                endDate: ev.endDate,
                isAllDay: ev.isAllDay,
                calendarTitle: ev.calendar.title,
                calendarColorHex: hex,
                location: ev.location,
                meetingLink: link,
                notes: ev.notes,
                attendees: attendeeNames
            )
        }
        .sorted { $0.startDate < $1.startDate }
    }

    public static func extractMeetingLink(from text: String) -> CalendarMeetingLink? {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = detector.matches(in: text, options: [], range: range)
        let providers: [(pattern: String, label: String)] = [
            ("zoom.us", "Zoom"),
            ("meet.google.com", "Google Meet"),
            ("teams.microsoft.com", "Teams"),
            ("meeting.tencent.com", "腾讯会议"),
            ("voovmeeting.com", "VooV Meeting"),
            ("vc.feishu.cn", "飞书会议"),
            ("meetings.feishu.cn", "飞书会议"),
            ("meeting.dingtalk.com", "钉钉会议"),
            ("webex.com", "Webex")
        ]

        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            let host = (url.host ?? "").lowercased()
            for entry in providers {
                if host == entry.pattern || host.hasSuffix("." + entry.pattern) {
                    return CalendarMeetingLink(provider: entry.label, url: url)
                }
            }
        }
        return nil
    }

    /// Builds a 42-cell (6 rows x 7 cols, Monday-first) calendar grid for any month.
    public static func buildMonthGrid(year: Int, month: Int, referenceToday: Date = Date()) -> [MonthDayCell] {
        var cal = Calendar(identifier: .iso8601)
        cal.firstWeekday = 2 // Monday
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let firstOfMonth = cal.date(from: comps) else { return [] }

        let weekday = cal.component(.weekday, from: firstOfMonth) // 1=Sun, 2=Mon...
        let offsetFromMonday = (weekday - 2 + 7) % 7
        guard let gridStart = cal.date(byAdding: .day, value: -offsetFromMonday, to: firstOfMonth) else { return [] }

        let idFmt = DateFormatter()
        idFmt.dateFormat = "yyyy-MM-dd"

        var cells: [MonthDayCell] = []
        cells.reserveCapacity(42)
        for i in 0..<42 {
            guard let dayDate = cal.date(byAdding: .day, value: i, to: gridStart) else { continue }
            let dayNum = cal.component(.day, from: dayDate)
            let dayMonth = cal.component(.month, from: dayDate)
            let weekNum = cal.component(.weekOfYear, from: dayDate)
            let lunar = lunarSubtitle(for: dayDate)
            cells.append(MonthDayCell(
                id: idFmt.string(from: dayDate),
                date: dayDate,
                dayNumber: dayNum,
                isInCurrentMonth: dayMonth == month,
                isToday: cal.isDate(dayDate, inSameDayAs: referenceToday),
                weekOfYear: weekNum,
                lunarLabel: lunar.text,
                isLunarFestival: lunar.isFestival
            ))
        }
        return cells
    }

    public static func lunarSubtitle(for date: Date) -> (text: String, isFestival: Bool) {
        let chinese = Calendar(identifier: .chinese)
        let comps = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let isLeap = comps.isLeapMonth ?? false

        if !isLeap {
            if month == 12 && (day == 29 || day == 30),
               let nextDay = chinese.date(byAdding: .day, value: 1, to: date) {
                let nextComps = chinese.dateComponents([.month, .day, .isLeapMonth], from: nextDay)
                if nextComps.month == 1 && nextComps.day == 1 && !(nextComps.isLeapMonth ?? false) {
                    return ("除夕", true)
                }
            }
            switch (month, day) {
            case (1, 1): return ("春节", true)
            case (1, 15): return ("元宵", true)
            case (5, 5): return ("端午", true)
            case (7, 7): return ("七夕", true)
            case (8, 15): return ("中秋", true)
            case (9, 9): return ("重阳", true)
            case (12, 8): return ("腊八", true)
            default: break
            }
        }

        let gregorian = Calendar(identifier: .gregorian)
        let gMonth = gregorian.component(.month, from: date)
        let gDay = gregorian.component(.day, from: date)
        switch (gMonth, gDay) {
        case (1, 1): return ("元旦", true)
        case (5, 1): return ("劳动节", true)
        case (10, 1): return ("国庆", true)
        default: break
        }

        if day == 1 {
            let monthNames = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
            let idx = max(0, min(11, month - 1))
            return ((isLeap ? "闰" : "") + monthNames[idx], false)
        }

        let dayNames = [
            "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
            "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
            "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
        ]
        let dayIdx = max(0, min(dayNames.count - 1, day - 1))
        return (dayNames[dayIdx], false)
    }

    public static func relativeCountdownLabel(
        to eventStart: Date,
        endDate: Date? = nil,
        now: Date = Date(),
        lang: AppLanguage = .zhHans
    ) -> String {
        let isEn = OmniL10n.resolvedLanguage(for: lang) == .en
        if let endDate, now >= eventStart && now <= endDate {
            return isEn ? "In progress" : "正在进行"
        }
        let diff = eventStart.timeIntervalSince(now)
        if diff <= 0 {
            return isEn ? "Starting now" : "即将开始"
        }
        let mins = Int(ceil(diff / 60.0))
        if mins < 60 {
            return isEn ? "in \(mins)m" : "\(mins) 分钟后"
        }
        let hours = mins / 60
        let remMins = mins % 60
        if hours < 24 {
            if isEn {
                return remMins == 0 ? "in \(hours)h" : "in \(hours)h \(remMins)m"
            }
            return remMins == 0 ? "\(hours) 小时后" : "\(hours) 小时 \(remMins) 分后"
        }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: eventStart)
    }

    private static func colorHex(from cgColor: CGColor?) -> String {
        guard let cg = cgColor?.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
              let comps = cg.components, comps.count >= 3 else {
            return "#3B82F6"
        }
        let r = Int((max(0, min(1, comps[0])) * 255).rounded())
        let g = Int((max(0, min(1, comps[1])) * 255).rounded())
        let b = Int((max(0, min(1, comps[2])) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
