import OmniKitCore
import SwiftUI

struct LocalServicesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var services: [LocalManagedService] = []
    @State private var hasBrew = false
    @State private var hasDocker = false
    @State private var isLoading = false
    @State private var providerFilter = 0 // 0: 全部, 1: Homebrew, 2: Docker
    @State private var query = ""
    @State private var busyID: String?
    @State private var logTargetService: LocalManagedService?
    @State private var serviceLogs = ""
    @State private var isLoadingLogs = false

    private var filteredServices: [LocalManagedService] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return services.filter { svc in
            if providerFilter == 1 && svc.provider != .homebrew { return false }
            if providerFilter == 2 && svc.provider != .docker { return false }
            if q.isEmpty { return true }
            return svc.name.lowercased().contains(q)
                || svc.detail.lowercased().contains(q)
                || svc.ports.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSegmentedControl(
                    options: [
                        (0, OmniL10n.locf("全部 (%@)", "\(services.count)")),
                        (1, "Homebrew"),
                        (2, appState.t("Docker 容器", "Docker"))
                    ],
                    selection: $providerFilter
                )

                OmniSearchField(placeholder: appState.t("筛选服务名、镜像或端口…", "Filter services, images, or ports…"), text: $query)
                    .frame(maxWidth: 260)

                Spacer()

                OmniBadge(text: hasBrew ? appState.t("Brew 就绪", "Brew Ready") : appState.t("未装 Brew", "No Brew"), color: hasBrew ? .green : .secondary)
                OmniBadge(text: hasDocker ? appState.t("Docker 就绪", "Docker Ready") : appState.t("未装 Docker", "No Docker"), color: hasDocker ? .cyan : .secondary)

                OmniActionButton(
                    title: isLoading ? appState.t("扫描中…", "Scanning…") : appState.t("刷新状态", "Refresh"),
                    systemImage: "arrow.clockwise",
                    role: .primary
                ) {
                    reload()
                }
                .disabled(isLoading)
                .keyboardShortcut("r", modifiers: .command)
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            if filteredServices.isEmpty {
                OmniEmptyState(
                    icon: "server.rack",
                    title: services.isEmpty ? OmniL10n.loc("暂未发现本地后台服务或容器") : OmniL10n.loc("无匹配服务"),
                    subtitle: OmniL10n.loc("自动探测本机 `brew services`（MySQL / Redis / Postgres / Nginx）与 Docker / OrbStack 容器，支持一键启停与重启")
                )
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(filteredServices) { svc in
                            OmniCard(padding: 12) {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(svc.isRunning ? Color.green : Color.secondary.opacity(0.45))
                                        .frame(width: 9, height: 9)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(svc.name)
                                                .font(.system(size: 13.5, weight: .semibold))
                                            OmniBadge(
                                                text: svc.provider.rawValue,
                                                color: svc.provider == .homebrew ? .orange : .cyan
                                            )
                                            OmniBadge(
                                                text: svc.status,
                                                color: svc.isRunning ? .green : .secondary
                                            )
                                        }
                                        HStack(spacing: 10) {
                                            if !svc.detail.isEmpty {
                                                Text(svc.detail)
                                                    .font(OmniFont.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            if !svc.ports.isEmpty {
                                                Text(svc.ports)
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(.cyan)
                                            }
                                        }
                                    }

                                    Spacer()

                                    if let hostPort = firstExposedPort(from: svc.ports) {
                                        OmniActionButton(title: ":\(hostPort)", systemImage: "network", role: .secondary, height: 26) {
                                            omniOpenTool?(.portManager, "\(hostPort)")
                                        }
                                        OmniActionButton(title: "API", systemImage: "paperplane", role: .secondary, height: 26) {
                                            omniOpenTool?(.apiClient, "http://127.0.0.1:\(hostPort)")
                                        }
                                    }

                                    OmniActionButton(title: OmniL10n.loc("日志"), systemImage: "doc.plaintext", role: .secondary, height: 26) {
                                        openLogs(for: svc)
                                    }

                                    let isBusy = busyID == svc.id
                                    if svc.isRunning {
                                        OmniActionButton(title: isBusy ? "…" : OmniL10n.loc("重启"), role: .secondary, height: 26) {
                                            perform(svc, action: "restart")
                                        }
                                        .disabled(isBusy)

                                        OmniActionButton(title: OmniL10n.loc("停止"), role: .destructive, height: 26) {
                                            perform(svc, action: "stop")
                                        }
                                        .disabled(isBusy)
                                    } else {
                                        OmniActionButton(title: isBusy ? OmniL10n.loc("启动中…") : OmniL10n.loc("启动"), systemImage: "play.fill", role: .primary, height: 26) {
                                            perform(svc, action: "start")
                                        }
                                        .disabled(isBusy)
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .onAppear {
            if services.isEmpty { reload() }
        }
        .sheet(item: $logTargetService) { svc in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(OmniL10n.locf("%@ 服务日志", svc.name))
                        .font(.system(size: 15, weight: .bold))
                    OmniBadge(text: svc.provider.rawValue, color: svc.provider == .homebrew ? .orange : .cyan)
                    Spacer()
                    if appState.isAIReady && !serviceLogs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        OmniActionButton(title: OmniL10n.loc("AI 诊断日志"), systemImage: "sparkles", role: .secondary, height: 26) {
                            let sample = String(serviceLogs.suffix(3000))
                            omniAskAI?(.explainError, OmniL10n.locf("请分析以下本地 %@ 服务「%@」的最近日志输出，排查错误、警告或启动失败原因：\n%@", svc.provider.rawValue, svc.name, sample))
                        }
                    }
                    OmniActionButton(title: isLoadingLogs ? OmniL10n.loc("读取中…") : OmniL10n.loc("刷新"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                        openLogs(for: svc)
                    }
                    .disabled(isLoadingLogs)
                    OmniActionButton(title: OmniL10n.loc("关闭"), role: .primary, height: 26) {
                        logTargetService = nil
                    }
                }

                if isLoadingLogs {
                    ProgressView(OmniL10n.loc("正在读取服务日志…"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    OmniCodeViewer(title: svc.name, text: serviceLogs, language: .plain)
                }
            }
            .padding(16)
            .frame(width: 720, height: 480)
        }
    }

    private func openLogs(for service: LocalManagedService) {
        logTargetService = service
        isLoadingLogs = true
        serviceLogs = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let text = LocalServicesEngine.fetchServiceLogs(service, tailLines: 140)
            Task { @MainActor in
                if self.logTargetService?.id == service.id {
                    self.serviceLogs = text
                    self.isLoadingLogs = false
                }
            }
        }
    }

    private func firstExposedPort(from rawPorts: String) -> Int? {
        let trimmed = rawPorts.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for token in trimmed.components(separatedBy: CharacterSet(charactersIn: ", ")) {
            if let colon = token.lastIndex(of: ":") {
                let afterColon = token[token.index(after: colon)...]
                let digits = afterColon.prefix { $0.isNumber }
                if let port = Int(digits), (1...65535).contains(port) {
                    return port
                }
            }
        }
        return nil
    }

    private func reload() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = LocalServicesEngine.refreshAllServices()
            Task { @MainActor in
                self.services = res.services
                self.hasBrew = res.hasBrew
                self.hasDocker = res.hasDocker
                self.isLoading = false
            }
        }
    }

    private func perform(_ service: LocalManagedService, action: String) {
        busyID = service.id
        DispatchQueue.global(qos: .userInitiated).async {
            let res = LocalServicesEngine.controlService(service, action: action)
            let refreshed = LocalServicesEngine.refreshAllServices()
            Task { @MainActor in
                self.busyID = nil
                self.services = refreshed.services
                ToastHUDController.shared.show(
                    message: res.ok ? OmniL10n.locf("%@ 已执行 %@", "\(service.name)", "\(action)") : OmniL10n.locf("操作失败：%@", "\(res.message.prefix(60))"),
                    symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
            }
        }
    }
}
