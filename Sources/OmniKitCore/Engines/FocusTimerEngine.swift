import Foundation

public enum FocusPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case pomodoro25
    case deepWork50
    case shortBreak5
    case longBreak15
    case custom
    case stopwatch

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pomodoro25: return OmniL10n.loc("番茄 25m")
        case .deepWork50: return OmniL10n.loc("深度 50m")
        case .shortBreak5: return OmniL10n.loc("短休 5m")
        case .longBreak15: return OmniL10n.loc("长休 15m")
        case .custom: return OmniL10n.loc("自定义")
        case .stopwatch: return OmniL10n.loc("正计时")
        }
    }

    public var defaultDurationSeconds: TimeInterval {
        switch self {
        case .pomodoro25: return 25 * 60
        case .deepWork50: return 50 * 60
        case .shortBreak5: return 5 * 60
        case .longBreak15: return 15 * 60
        case .custom: return 15 * 60
        case .stopwatch: return 0
        }
    }

    public var isBreak: Bool {
        self == .shortBreak5 || self == .longBreak15
    }
}

public struct FocusSessionRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var label: String
    public var durationSeconds: TimeInterval
    public var completedAt: Date
    public var mode: FocusPreset

    public init(
        id: UUID = UUID(),
        label: String,
        durationSeconds: TimeInterval,
        completedAt: Date = Date(),
        mode: FocusPreset
    ) {
        self.id = id
        self.label = label
        self.durationSeconds = durationSeconds
        self.completedAt = completedAt
        self.mode = mode
    }
}

public enum FocusTimerEngine {
    public static func formatStopwatch(_ seconds: TimeInterval) -> String {
        let clamped = (seconds.isFinite && seconds > 0) ? min(seconds, 86_400 * 99) : 0
        let totalTenths = Int((clamped * 10.0).rounded(.down))
        let tenths = totalTenths % 10
        let totalSecs = totalTenths / 10
        let hours = totalSecs / 3600
        let mins = (totalSecs % 3600) / 60
        let secs = totalSecs % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}

public final class FocusSessionStore {
    private let fileURL: URL
    public private(set) var sessions: [FocusSessionRecord] = []

    public init(storageDirectory: URL) {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        self.fileURL = storageDirectory.appendingPathComponent("focus_sessions.json")
        load()
    }

    public func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([FocusSessionRecord].self, from: data) else {
            sessions = []
            return
        }
        sessions = decoded
    }

    public func append(_ record: FocusSessionRecord) {
        sessions.insert(record, at: 0)
        if sessions.count > 300 {
            sessions.removeLast(sessions.count - 300)
        }
        save()
    }

    public func clearAll() {
        sessions.removeAll()
        save()
    }

    public func todayCompletedCount(now: Date = Date(), calendar: Calendar = .current) -> Int {
        sessions.filter { !$0.mode.isBreak && calendar.isDate($0.completedAt, inSameDayAs: now) }.count
    }

    public func todayTotalSeconds(now: Date = Date(), calendar: Calendar = .current) -> TimeInterval {
        sessions
            .filter { !$0.mode.isBreak && calendar.isDate($0.completedAt, inSameDayAs: now) }
            .reduce(0) { $0 + $1.durationSeconds }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
