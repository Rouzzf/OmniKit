import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

@Observable
@MainActor
private final class OmniNotchState {
    var isExpanded = false
    var isDropTargeted = false
    var isPhysicalNotch = false
    var notchWidth: CGFloat = 0
    var topSafeHeight: CGFloat = 0
}

private final class OmniNotchMonitorBag {
    var globalMoveMonitor: Any?
    var localMoveMonitor: Any?
    var globalClickMonitor: Any?
    var localKeyMonitor: Any?
    var globalKeyMonitor: Any?
    var screenChangeObserver: Any?

    func removeAll() {
        if let m = globalMoveMonitor { NSEvent.removeMonitor(m); globalMoveMonitor = nil }
        if let m = localMoveMonitor { NSEvent.removeMonitor(m); localMoveMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let obs = screenChangeObserver {
            NotificationCenter.default.removeObserver(obs)
            screenChangeObserver = nil
        }
    }

    deinit {
        removeAll()
    }
}

/// Adaptive Apple-grade Notch / Dynamic Pill Live Hub (`NSScreen.safeAreaInsets.top > 0` notch ear vs floating pill on external displays).
/// Consumes 0% CPU when disabled or sleeping.
@MainActor
final class OmniNotchController: NSObject {
    private let appState: AppState
    private let state = OmniNotchState()
    private var panel: NSPanel?
    @ObservationIgnored private let monitorBag = OmniNotchMonitorBag()
    private var hoverDwellTask: Task<Void, Never>?
    private var autoCollapseTask: Task<Void, Never>?
    private var isPausedForSleep = false

    private let compactPillWidth: CGFloat = 236
    private let compactEarWidth: CGFloat = 68
    private let compactHeight: CGFloat = 34
    private let expandedWidth: CGFloat = 468
    private let expandedHeight: CGFloat = 248

    init(appState: AppState) {
        self.appState = appState
        super.init()
        syncEnabled()
    }

    func syncEnabled() {
        if appState.enableOmniNotch && !isPausedForSleep {
            ensurePanelAndMonitors()
            reposition(animated: false)
        } else {
            teardown()
        }
    }

    func setPausedForSleep(_ paused: Bool) {
        isPausedForSleep = paused
        syncEnabled()
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        panel?.appearance = mode.nsAppearance
    }

    func shutdown() {
        teardown()
    }

    private func teardown() {
        hoverDwellTask?.cancel()
        hoverDwellTask = nil
        autoCollapseTask?.cancel()
        autoCollapseTask = nil
        monitorBag.removeAll()
        panel?.orderOut(nil)
        panel = nil
        state.isExpanded = false
        state.isDropTargeted = false
    }

    private func notchMetrics(for screen: NSScreen) -> (hasNotch: Bool, notchWidth: CGFloat, topSafeHeight: CGFloat) {
        let topSafe = screen.safeAreaInsets.top
        let hasNotch = topSafe > 0
        guard hasNotch else { return (false, 0, 0) }
        let leftW = screen.auxiliaryTopLeftArea?.width ?? 0
        let rightW = screen.auxiliaryTopRightArea?.width ?? 0
        let raw = (leftW > 0 && rightW > 0) ? max(160, screen.frame.width - leftW - rightW) : 200
        return (true, min(260, ceil(raw)), topSafe)
    }

    private func anchoredScreen() -> NSScreen? {
        if let panelScreen = panel?.screen {
            return panelScreen
        }
        return NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func targetFrame(expanded: Bool, on screen: NSScreen) -> NSRect {
        let metrics = notchMetrics(for: screen)
        let w: CGFloat
        let h: CGFloat
        if metrics.hasNotch {
            w = expanded ? max(expandedWidth, metrics.notchWidth + 280) : (metrics.notchWidth + compactEarWidth * 2)
            h = expanded ? (expandedHeight + metrics.topSafeHeight) : max(compactHeight, metrics.topSafeHeight)
        } else {
            w = expanded ? expandedWidth : compactPillWidth
            h = expanded ? expandedHeight : compactHeight
        }
        let topInset: CGFloat = metrics.hasNotch ? 0 : 8
        let x = round(screen.frame.midX - w * 0.5)
        let y = round(screen.frame.maxY - h - topInset)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private func applyScreenMetrics(for screen: NSScreen) {
        let metrics = notchMetrics(for: screen)
        state.isPhysicalNotch = metrics.hasNotch
        state.notchWidth = metrics.notchWidth
        state.topSafeHeight = metrics.topSafeHeight
    }

    private func ensurePanelAndMonitors() {
        guard let screen = anchoredScreen() else { return }
        if panel == nil {
            applyScreenMetrics(for: screen)
            let initFrame = targetFrame(expanded: false, on: screen)
            let p = NSPanel(
                contentRect: initFrame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.hidesOnDeactivate = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.appearance = appState.appearanceMode.nsAppearance

            let view = OmniNotchHubView(
                appState: appState,
                notchState: state,
                onExpandChanged: { [weak self] expand in
                    self?.setExpanded(expand)
                },
                onDropFiles: { [weak self] urls in
                    guard let self, !urls.isEmpty else { return }
                    self.appState.addDropShelfURLs(urls)
                    OmniHaptics.alignment()
                    self.setExpanded(true)
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已接住 %@ 个文件到灵动岛中转站", "\(urls.count)"),
                        symbol: "tray.and.arrow.down.fill",
                        accent: .accentColor
                    )
                }
            )
            p.contentViewController = NSHostingController(rootView: view)
            p.orderFrontRegardless()
            panel = p
        }

        if monitorBag.globalMoveMonitor == nil {
            monitorBag.globalMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.handlePointerMovement()
                    }
                } else {
                    DispatchQueue.main.async {
                        self?.handlePointerMovement()
                    }
                }
            }
        }
        if monitorBag.localMoveMonitor == nil {
            monitorBag.localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] ev in
                self?.handlePointerMovement()
                return ev
            }
        }
        if monitorBag.globalClickMonitor == nil {
            monitorBag.globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.state.isExpanded, let panel = self.panel else { return }
                    if !panel.frame.contains(NSEvent.mouseLocation) {
                        self.setExpanded(false)
                    }
                }
            }
        }
        if monitorBag.localKeyMonitor == nil {
            monitorBag.localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
                guard let self,
                      self.state.isExpanded,
                      ev.keyCode == 53,
                      let panel = self.panel,
                      ev.window == nil || ev.window === panel else {
                    return ev
                }
                if let textInput = panel.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                    return ev
                }
                self.setExpanded(false)
                return nil
            }
        }
        if monitorBag.globalKeyMonitor == nil {
            monitorBag.globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] ev in
                guard ev.keyCode == 53 else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.state.isExpanded else { return }
                    self.setExpanded(false)
                }
            }
        }
        if monitorBag.screenChangeObserver == nil {
            monitorBag.screenChangeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reposition(animated: false)
                }
            }
        }
    }

    private func handlePointerMovement() {
        guard appState.enableOmniNotch, !isPausedForSleep, let screen = anchoredScreen() else { return }
        let loc = NSEvent.mouseLocation
        let compactZone = targetFrame(expanded: false, on: screen).insetBy(dx: -18, dy: -8)

        if let panel, state.isExpanded {
            let expandedZone = panel.frame.insetBy(dx: -28, dy: -24)
            if expandedZone.contains(loc) || state.isDropTargeted || NSEvent.pressedMouseButtons != 0 {
                autoCollapseTask?.cancel()
                autoCollapseTask = nil
            } else if autoCollapseTask == nil {
                autoCollapseTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(520))
                    guard !Task.isCancelled, let self else { return }
                    if NSEvent.pressedMouseButtons != 0 || self.state.isDropTargeted {
                        self.autoCollapseTask = nil
                        return
                    }
                    if let p = self.panel, !p.frame.insetBy(dx: -24, dy: -20).contains(NSEvent.mouseLocation) {
                        self.setExpanded(false)
                    }
                    self.autoCollapseTask = nil
                }
            }
            return
        }

        if compactZone.contains(loc) {
            if hoverDwellTask == nil {
                hoverDwellTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(160))
                    guard !Task.isCancelled, let self, let scr = self.anchoredScreen() else { return }
                    if self.targetFrame(expanded: false, on: scr).insetBy(dx: -22, dy: -12).contains(NSEvent.mouseLocation) {
                        self.setExpanded(true)
                    }
                    self.hoverDwellTask = nil
                }
            }
        } else {
            hoverDwellTask?.cancel()
            hoverDwellTask = nil
        }
    }

    private func setExpanded(_ expand: Bool) {
        guard state.isExpanded != expand else { return }
        hoverDwellTask?.cancel()
        hoverDwellTask = nil
        autoCollapseTask?.cancel()
        autoCollapseTask = nil
        withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: OmniMotion.isReducedMotionEnabled)) {
            state.isExpanded = expand
        }
        OmniHaptics.alignment()
        reposition(animated: true)
    }

    private func reposition(animated: Bool) {
        guard let panel, let screen = anchoredScreen() else { return }
        applyScreenMetrics(for: screen)
        let frame = targetFrame(expanded: state.isExpanded, on: screen)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = OmniMotion.isReducedMotionEnabled ? 0.14 : 0.28
                ctx.timingFunction = OmniMotion.appleEaseOut
                ctx.allowsImplicitAnimation = true
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}

private struct OmniNotchHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let appState: AppState
    @Bindable var notchState: OmniNotchState
    let onExpandChanged: (Bool) -> Void
    let onDropFiles: ([URL]) -> Void

    private var surfaceShape: UnevenRoundedRectangle {
        let topRadius: CGFloat = notchState.isPhysicalNotch ? 6 : (notchState.isExpanded ? 22 : 17)
        let bottomRadius: CGFloat = notchState.isExpanded ? 24 : 17
        return UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius,
            topTrailingRadius: topRadius,
            style: .continuous
        )
    }

    var body: some View {
        Group {
            if notchState.isExpanded {
                expandedBody
            } else {
                compactBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            surfaceShape
                .fill(
                    notchState.isPhysicalNotch
                        ? AnyShapeStyle(Color.black.opacity(reduceTransparency ? 1.0 : 0.92))
                        : (reduceTransparency ? AnyShapeStyle(OmniPalette.elevatedFill(colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                )
        )
        .overlay(
            surfaceShape
                .strokeBorder(
                    notchState.isDropTargeted
                        ? Color.accentColor
                        : (contrast == .increased
                            ? OmniPalette.borderColor(notchState.isPhysicalNotch ? .dark : colorScheme, increasedContrast: true)
                            : Color.white.opacity(notchState.isPhysicalNotch ? 0.14 : 0.22)),
                    lineWidth: notchState.isDropTargeted ? 1.5 : (contrast == .increased ? 1.25 : 0.75)
                )
        )
        .environment(\.colorScheme, notchState.isPhysicalNotch ? .dark : colorScheme)
        .onDrop(of: [.fileURL], isTargeted: $notchState.isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private var compactBody: some View {
        HStack(spacing: 8) {
            if appState.screenRecorderService.isRecording {
                Circle()
                    .fill(Color.red)
                    .frame(width: 7, height: 7)
                Text(SystemMetricsFormatter.formatCountdown(appState.screenRecorderService.elapsedSeconds))
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.red)
            } else if appState.focusModeService.isActive {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.indigo)
            } else if appState.focusTimerService.isRunning {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.pink)
                Text(appState.focusTimerService.menuBarLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.pink)
            } else {
                Image(systemName: appState.keepAwake.isActive ? "cup.and.saucer.fill" : "square.grid.2x2.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appState.keepAwake.isActive ? Color.orange : Color.accentColor)
            }

            if notchState.isPhysicalNotch && notchState.notchWidth > 0 {
                Spacer(minLength: 4)
                    .frame(width: notchState.notchWidth)
            } else {
                Spacer(minLength: 4)
            }

            if !appState.dropShelfURLs.isEmpty {
                Label("\(appState.dropShelfURLs.count)", systemImage: "tray.full.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.blue)
            } else if let sysW = appState.metrics.systemPowerWatts ?? appState.metrics.batteryPowerWatts {
                Text(String(format: "%.1fW", sysW))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            } else {
                Text(SystemMetricsFormatter.formatPercent(appState.metrics.cpuTotal))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .onTapGesture {
            onExpandChanged(true)
        }
    }

    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("OmniNotch")
                    .font(.system(size: 12, weight: .bold))
                Spacer()
                HStack(spacing: 8) {
                    metricChip(label: "CPU", value: SystemMetricsFormatter.formatPercent(appState.metrics.cpuTotal))
                    metricChip(label: "RAM", value: SystemMetricsFormatter.formatPercent(appState.metrics.memoryPressureRatio))
                    if let w = appState.metrics.systemPowerWatts ?? appState.metrics.batteryPowerWatts {
                        metricChip(label: "PWR", value: String(format: "%.1fW", w))
                    }
                }
                Button {
                    onExpandChanged(false)
                } label: {
                    Image(systemName: "chevron.up.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Live Activity Controls
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if appState.screenRecorderService.isRecording {
                        activityButton(
                            title: OmniL10n.locf("停止录屏 (%@)", SystemMetricsFormatter.formatCountdown(appState.screenRecorderService.elapsedSeconds)),
                            icon: "stop.circle.fill",
                            tint: .red
                        ) {
                            appState.screenRecorderService.stopRecording()
                        }
                    }
                    if appState.focusTimerService.isRunning {
                        activityButton(
                            title: OmniL10n.locf("番茄 %@", appState.focusTimerService.menuBarLabel),
                            icon: "pause.circle.fill",
                            tint: .pink
                        ) {
                            appState.focusTimerService.pause()
                        }
                    }
                    activityButton(
                        title: appState.focusModeService.isActive ? OmniL10n.loc("退出专注模式") : OmniL10n.loc("专注模式"),
                        icon: appState.focusModeService.isActive ? "moon.stars.fill" : "moon.stars",
                        tint: appState.focusModeService.isActive ? .indigo : .secondary
                    ) {
                        appState.toggleFocusMode()
                    }
                    activityButton(
                        title: appState.keepAwake.isActive ? OmniL10n.loc("防休眠中") : OmniL10n.loc("防休眠"),
                        icon: appState.keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                        tint: appState.keepAwake.isActive ? .orange : .secondary
                    ) {
                        appState.keepAwake.toggle()
                        OmniHaptics.alignment()
                    }
                    if let nextMeet = appState.meetingReminderService.nextUpcomingMeeting,
                       let url = nextMeet.meetingLink?.url {
                        activityButton(title: OmniL10n.loc("一键入会"), icon: "video.fill", tint: .green) {
                            NSWorkspace.shared.open(url)
                            onExpandChanged(false)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            // Drop Shelf Zone inside Notch
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(
                        appState.dropShelfURLs.isEmpty
                            ? OmniL10n.loc("拖入文件到灵动岛中转站")
                            : OmniL10n.locf("中转站 (%@)", "\(appState.dropShelfURLs.count)"),
                        systemImage: "tray.and.arrow.down.fill"
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appState.dropShelfURLs.isEmpty ? .secondary : .primary)

                    Spacer()
                    if !appState.dropShelfURLs.isEmpty {
                        Button(OmniL10n.loc("全部打开")) {
                            onExpandChanged(false)
                            appState.onShowDropShelf?()
                        }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)

                        Button(OmniL10n.loc("清空")) {
                            appState.clearDropShelf()
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }

                if appState.dropShelfURLs.isEmpty {
                    Text(OmniL10n.loc("支持批量重命名、PDF 工具、局域网快传与快捷拖拽"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(appState.dropShelfURLs.prefix(6), id: \.self) { url in
                                HStack(spacing: 4) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable()
                                        .frame(width: 14, height: 14)
                                    Text(url.lastPathComponent)
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                        .frame(maxWidth: 110)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
                                .onDrag {
                                    NSItemProvider(object: url as NSURL)
                                }
                            }
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(notchState.isDropTargeted ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
                    )
            )

            // Quick Actions Footer
            HStack(spacing: 6) {
                quickChip(icon: "camera.viewfinder", title: OmniL10n.loc("截图")) {
                    onExpandChanged(false)
                    appState.triggerScreenshot()
                }
                quickChip(icon: "magnifyingglass", title: OmniL10n.loc("面板")) {
                    onExpandChanged(false)
                    appState.onToggleCommandPalette?()
                }
                quickChip(icon: "character.book.closed.fill", title: OmniL10n.loc("翻译")) {
                    onExpandChanged(false)
                    appState.openStandaloneTool(.translator)
                }
                quickChip(icon: "sparkles", title: "AI") {
                    onExpandChanged(false)
                    appState.openAIAssistant(action: .ask, autoRun: false)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, notchState.isPhysicalNotch ? max(12, notchState.topSafeHeight + 8) : 12)
        .padding(.bottom, 12)
    }

    private func metricChip(label: String, value: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
    }

    private func activityButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14)))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }

    private func quickChip(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .symbolRenderingMode(.hierarchical)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let typeId = UTType.fileURL.identifier
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(typeId) }
        guard !matching.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in matching {
            group.enter()
            provider.loadItem(forTypeIdentifier: typeId, options: nil) { item, _ in
                defer { group.leave() }
                var raw: URL?
                if let data = item as? Data {
                    raw = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    raw = url
                }
                if let resolved = raw.map({ ($0 as NSURL).filePathURL ?? $0.standardizedFileURL }) {
                    lock.lock()
                    urls.append(resolved)
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            if !urls.isEmpty {
                onDropFiles(urls)
            }
        }
        return true
    }
}
