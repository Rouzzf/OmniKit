import Foundation
import IOKit.pwr_mgt
import Observation
import OmniKitCore

private final class KeepAwakeResourceBag {
    var assertionID: IOPMAssertionID = 0
    var countdownTimer: Timer?

    deinit {
        countdownTimer?.invalidate()
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
        }
    }
}

@Observable
@MainActor
final class KeepAwakeService {
    enum DurationPreset: String, CaseIterable, Identifiable {
        case indefinite
        case minutes15
        case minutes30
        case hour1
        case hours2
        case hours4

        var id: String { rawValue }

        var title: String {
            switch self {
            case .indefinite: return OmniL10n.loc("一直开启")
            case .minutes15: return OmniL10n.loc("15 分钟")
            case .minutes30: return OmniL10n.loc("30 分钟")
            case .hour1: return OmniL10n.loc("1 小时")
            case .hours2: return OmniL10n.loc("2 小时")
            case .hours4: return OmniL10n.loc("4 小时")
            }
        }

        var seconds: TimeInterval? {
            switch self {
            case .indefinite: return nil
            case .minutes15: return 15 * 60
            case .minutes30: return 30 * 60
            case .hour1: return 60 * 60
            case .hours2: return 2 * 60 * 60
            case .hours4: return 4 * 60 * 60
            }
        }
    }

    private(set) var isActive: Bool = false
    private(set) var activePreset: DurationPreset = .indefinite
    private(set) var expiresAt: Date?
    private(set) var remainingSeconds: TimeInterval?
    var autoDisableOnLowBattery: Bool = false {
        didSet {
            UserDefaults.standard.set(autoDisableOnLowBattery, forKey: "omnikit.keepAwake.autoDisableLowBattery")
        }
    }

    init() {
        self.autoDisableOnLowBattery = UserDefaults.standard.object(forKey: "omnikit.keepAwake.autoDisableLowBattery") as? Bool ?? false
    }

    @ObservationIgnored private let resources = KeepAwakeResourceBag()

    func toggle(preset: DurationPreset = .hour1) {
        if isActive {
            deactivate(showToast: true)
        } else {
            activate(preset: preset, showToast: true)
        }
    }

    func activate(preset: DurationPreset, showToast: Bool = true) {
        deactivate(showToast: false)

        let reason = "OmniKit KeepAwake" as CFString
        let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
        var newID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &newID)

        if status == kIOReturnSuccess {
            resources.assertionID = newID
            isActive = true
            activePreset = preset
            if let duration = preset.seconds {
                expiresAt = Date().addingTimeInterval(duration)
                remainingSeconds = duration
                startCountdownTimer()
            } else {
                expiresAt = nil
                remainingSeconds = nil
            }
            if showToast {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("防休眠已开启（%@）", "\(preset.title)"),
                    symbol: "cup.and.saucer.fill",
                    accent: .orange
                )
            }
        } else if showToast {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("创建防休眠电源断言失败 (错误码 %@)", "\(status)"),
                symbol: "exclamationmark.triangle.fill",
                accent: .orange
            )
        }
    }

    func deactivate(showToast: Bool = false) {
        resources.countdownTimer?.invalidate()
        resources.countdownTimer = nil

        if resources.assertionID != 0 {
            IOPMAssertionRelease(resources.assertionID)
            resources.assertionID = 0
        }
        let wasActive = isActive
        isActive = false
        expiresAt = nil
        remainingSeconds = nil

        if showToast && wasActive {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("防休眠已关闭"),
                symbol: "moon.zzz.fill",
                accent: .secondary
            )
        }
    }

    private func startCountdownTimer() {
        resources.countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                guard let self else {
                    timer.invalidate()
                    return
                }
                guard let expiresAt = self.expiresAt else { return }
                let left = expiresAt.timeIntervalSinceNow
                if left <= 0 {
                    self.deactivate(showToast: true)
                } else {
                    self.remainingSeconds = left
                }
            }
        }
    }
}
