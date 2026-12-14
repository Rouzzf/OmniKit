import CoreAudio
import CoreMediaIO
import Foundation
import Observation
import OmniKitCore

struct PrivacyGuardEvent: Identifiable, Sendable {
    let id = UUID()
    let timestamp = Date()
    let hardwareKind: String // "麦克风" or "摄像头"
    let deviceName: String
    let becameActive: Bool
}

/// Polls macOS CoreAudio & CoreMediaIO live device activation flags (OverSight-style privacy sentinel).
@Observable
@MainActor
final class PrivacyGuardService {
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            syncPolling()
        }
    }
    private(set) var isMicActive: Bool = false
    private(set) var isCameraActive: Bool = false
    private(set) var activeMicName: String?
    private(set) var activeCameraName: String?
    private(set) var events: [PrivacyGuardEvent] = []

    private let smokeTestMode: Bool
    @ObservationIgnored private var timer: Timer?

    private enum Keys {
        static let enabled = "omnikit.privacyGuard.enabled"
    }

    init(smokeTestMode: Bool = false) {
        self.smokeTestMode = smokeTestMode
        self.isEnabled = UserDefaults.standard.object(forKey: Keys.enabled) as? Bool ?? false
        if !smokeTestMode {
            syncPolling()
        }
    }

    private var isModuleEnabled: Bool = true

    func shutdown() {
        timer?.invalidate()
        timer = nil
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled {
            shutdown()
            isMicActive = false
            isCameraActive = false
            activeMicName = nil
            activeCameraName = nil
        } else {
            syncPolling()
        }
    }

    func pauseForSleep() {
        timer?.invalidate()
        timer = nil
    }

    func resumeFromSleep() {
        syncPolling()
    }

    @ObservationIgnored private var isSampling = false

    func sampleNow(suppressNotifications: Bool = false) {
        guard !isSampling else { return }
        isSampling = true
        Task { @MainActor [weak self] in
            defer { self?.isSampling = false }
            let probe = await Task.detached(priority: .utility) {
                (mic: Self.detectActiveMicrophone(), cam: Self.detectActiveCamera())
            }.value
            guard let self else { return }
            self.applyProbeResult(mic: probe.mic, cam: probe.cam, suppressNotifications: suppressNotifications)
        }
    }

    private func applyProbeResult(
        mic: (active: Bool, name: String?),
        cam: (active: Bool, name: String?),
        suppressNotifications: Bool
    ) {

        if !suppressNotifications {
            if mic.active && !isMicActive {
                let dev = mic.name ?? OmniL10n.loc("默认麦克风")
                events.insert(PrivacyGuardEvent(hardwareKind: OmniL10n.loc("麦克风"), deviceName: dev, becameActive: true), at: 0)
                ToastHUDController.shared.show(message: OmniL10n.locf("隐私提醒：麦克风正在被调用（%@）", "\(dev)"), symbol: "mic.fill", accent: .orange)
            } else if !mic.active && isMicActive {
                events.insert(PrivacyGuardEvent(hardwareKind: OmniL10n.loc("麦克风"), deviceName: activeMicName ?? OmniL10n.loc("麦克风"), becameActive: false), at: 0)
            }

            if cam.active && !isCameraActive {
                let dev = cam.name ?? OmniL10n.loc("内置摄像头")
                events.insert(PrivacyGuardEvent(hardwareKind: OmniL10n.loc("摄像头"), deviceName: dev, becameActive: true), at: 0)
                ToastHUDController.shared.show(message: OmniL10n.locf("隐私提醒：摄像头已开启（%@）", "\(dev)"), symbol: "video.fill", accent: .red)
            } else if !cam.active && isCameraActive {
                events.insert(PrivacyGuardEvent(hardwareKind: OmniL10n.loc("摄像头"), deviceName: activeCameraName ?? OmniL10n.loc("摄像头"), becameActive: false), at: 0)
            }
        }

        if events.count > 50 {
            events = Array(events.prefix(50))
        }

        isMicActive = mic.active
        activeMicName = mic.name
        isCameraActive = cam.active
        activeCameraName = cam.name
    }

    private func syncPolling() {
        timer?.invalidate()
        timer = nil
        guard !smokeTestMode && isModuleEnabled && isEnabled else {
            isMicActive = false
            isCameraActive = false
            return
        }
        sampleNow(suppressNotifications: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleNow()
            }
        }
    }

    // MARK: - CoreAudio & CoreMediaIO Probes

    private nonisolated static func detectActiveMicrophone() -> (active: Bool, name: String?) {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else {
            return (false, nil)
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else {
            return (false, nil)
        }

        for dev in devices {
            // Confirm device has at least one input stream
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(dev, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                continue
            }

            var runAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var isRunning: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(dev, &runAddr, 0, nil, &runSize, &isRunning) == noErr, isRunning != 0 {
                return (true, audioDeviceName(dev))
            }
        }
        return (false, nil)
    }

    private nonisolated static func audioDeviceName(_ device: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &cfName) == noErr,
              let name = cfName?.takeRetainedValue() else {
            return nil
        }
        return name as String
    }

    private nonisolated static func detectActiveCamera() -> (active: Bool, name: String?) {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return (false, nil)
        }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, dataSize, &used, &devices) == noErr else {
            return (false, nil)
        }

        for dev in devices {
            var runAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var isRunning: UInt32 = 0
            var runUsed: UInt32 = 0
            let runSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectHasProperty(dev, &runAddr),
               CMIOObjectGetPropertyData(dev, &runAddr, 0, nil, runSize, &runUsed, &isRunning) == noErr,
               isRunning != 0 {
                return (true, cmioDeviceName(dev))
            }
        }
        return (false, nil)
    }

    private nonisolated static func cmioDeviceName(_ dev: CMIODeviceID) -> String? {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOObjectPropertyName),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var cfName: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard CMIOObjectGetPropertyData(dev, &addr, 0, nil, size, &used, &cfName) == noErr,
              let str = cfName?.takeRetainedValue() else {
            return nil
        }
        return str as String
    }
}
