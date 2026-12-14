import AppKit
import OmniKitCore
import SwiftUI

struct InputPeripheralsView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var selectedTab = 0 // 0: 输入法, 1: 鼠标滚轮, 2: 全局文本展开
    @State private var selectedAppBundleID = ""
    @State private var appSearchQuery = ""
    @State private var selectedInputSourceID = ""
    @State private var installedApps: [(bundleID: String, name: String)] = []

    @State private var newTrigger = ""
    @State private var newExpansion = ""
    @State private var newNote = ""
    @State private var editingTextRule: TextExpansionRule? = nil
    @State private var expanderTestInput = ""

    private var filteredAppsForPicker: [(bundleID: String, name: String)] {
        let q = appSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return installedApps }
        return installedApps.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }

    private var service: InputPeripheralsService {
        appState.inputPeripheralsService
    }

    var body: some View {
        @Bindable var bindableService = appState.inputPeripheralsService

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSegmentedControl(
                    options: [
                        (0, appState.t("按应用切输入法", "Per-App Input")),
                        (1, appState.t("外接鼠标滚轮", "Mouse Scroll")),
                        (2, appState.t("文本缩写展开", "Text Expander"))
                    ],
                    selection: $selectedTab
                )
                Spacer()
                if !appState.permissionManager.isGranted(.accessibility) {
                    OmniActionButton(title: appState.t("前往授予辅助功能权限", "Grant Accessibility"), systemImage: "hand.raised.fill", role: .secondary, height: 26) {
                        appState.permissionManager.request(.accessibility)
                    }
                }
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case 0: inputSourcePane($bindableService)
                    case 1: mouseScrollPane($bindableService)
                    default: textExpanderPane($bindableService)
                    }
                }
                .padding(16)
            }
        }
            .sheet(item: $editingTextRule) { initial in
                TextRuleEditSheet(rule: initial) { updated in
                    service.updateTextRule(updated)
                }
            }
            .onAppear {
            loadApps()
            service.refreshInputSources()
            if selectedInputSourceID.isEmpty {
                selectedInputSourceID = service.availableInputSources.first?.id ?? ""
            }
        }
    }

    // MARK: - 1. Input Source Per App

    private func inputSourcePane(_ svc: Bindable<InputPeripheralsService>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(appState.t("切换应用时自动切换指定键盘输入法 (Input Source Pro)", "Auto-switch input source per active app"), isOn: svc.autoSwitchInputEnabled)
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle(appState.t("切换时在屏幕顶部轻量气泡提示当前输入法", "Show HUD banner on input switch"), isOn: svc.showSwitchToast)
                        .font(.system(size: 12))
                }
            }

            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(appState.t("新增应用输入法规则", "Add Per-App Input Rule"))
                        .font(.system(size: 13, weight: .semibold))

                    OmniSearchField(placeholder: OmniL10n.loc("筛选本机应用…"), text: $appSearchQuery)

                    HStack(spacing: 10) {
                        Picker(OmniL10n.loc("应用"), selection: $selectedAppBundleID) {
                            ForEach(filteredAppsForPicker, id: \.bundleID) { item in
                                Text(item.name).tag(item.bundleID)
                            }
                        }
                        .frame(maxWidth: 240)

                        Picker(OmniL10n.loc("目标输入法"), selection: $selectedInputSourceID) {
                            ForEach(service.availableInputSources) { src in
                                Text("\(src.localizedName) [\(src.shortBadge)]").tag(src.id)
                            }
                        }
                        .frame(maxWidth: 260)

                        OmniActionButton(title: OmniL10n.loc("添加 / 覆盖规则"), systemImage: "plus", role: .primary) {
                            guard let app = installedApps.first(where: { $0.bundleID == selectedAppBundleID }) ?? filteredAppsForPicker.first,
                                  let source = service.availableInputSources.first(where: { $0.id == selectedInputSourceID }) else { return }
                            service.addInputRule(AppInputSourceRule(
                                bundleID: app.bundleID,
                                appName: app.name,
                                inputSourceID: source.id,
                                inputSourceName: source.localizedName
                            ))
                        }
                    }
                }
            }

            VStack(spacing: 8) {
                ForEach(service.inputRules) { rule in
                    OmniCard(padding: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "keyboard")
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.appName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(rule.bundleID)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            OmniBadge(text: rule.inputSourceName, color: .cyan, showDot: true)
                            Button {
                                service.removeInputRule(id: rule.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. External Mouse Wheel Enhancer

    private func mouseScrollPane(_ svc: Bindable<InputPeripheralsService>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let err = service.tapError {
                OmniBadge(text: err, color: .orange, showDot: true)
            }

            OmniCard(padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(OmniL10n.loc("启用外接鼠标滚轮独立反转与倍速 (保持 Mac 触控板自然滚动不变)"), isOn: svc.mouseScrollConfig.enabled)
                        .font(.system(size: 13.5, weight: .semibold))

                    Divider().opacity(0.45)

                    Toggle(OmniL10n.loc("仅反转外接鼠标垂直滚轮方向 (Scroll-Reverser 经典手感)"), isOn: svc.mouseScrollConfig.reverseExternalWheelY)
                        .font(.system(size: 12.5))
                        .disabled(!service.mouseScrollConfig.enabled)

                    Toggle(OmniL10n.loc("同时反转水平侧滚轮方向"), isOn: svc.mouseScrollConfig.reverseExternalWheelX)
                        .font(.system(size: 12.5))
                        .disabled(!service.mouseScrollConfig.enabled)

                    HStack(spacing: 12) {
                        Text(String(format: OmniL10n.loc("滚轮速度倍率：%.1fx"), service.mouseScrollConfig.speedMultiplier))
                            .font(.system(size: 12.5, weight: .medium))
                            .frame(width: 150, alignment: .leading)
                        Slider(value: svc.mouseScrollConfig.speedMultiplier, in: 0.5...3.0, step: 0.25)
                            .disabled(!service.mouseScrollConfig.enabled)
                    }

                    Text(OmniL10n.loc("说明：通过识别 CGEvent 的 Continuous 属性精确区分「触控板」与「离散刻度鼠标滚轮」，需「辅助功能」权限。"))
                        .font(OmniFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 3. Global Text Expander (Espanso-style)

    private func textExpanderPane(_ svc: Bindable<InputPeripheralsService>) -> some View {
        let trimmedNewTrigger = newTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let triggerTooShort = !trimmedNewTrigger.isEmpty && trimmedNewTrigger.count < 2
        return VStack(alignment: .leading, spacing: 12) {
            if let err = service.tapError {
                OmniBadge(text: err, color: .orange, showDot: true)
            }

            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Toggle(OmniL10n.loc("启用全局文本缩写自动展开 (在任意输入框敲出触发词自动替换)"), isOn: svc.textExpanderEnabled)
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        if service.textExpanderEnabled {
                            OmniBadge(
                                text: appState.permissionManager.isGranted(.accessibility)
                                    ? OmniL10n.loc("实时监听中")
                                    : OmniL10n.loc("需辅助功能权限"),
                                color: appState.permissionManager.isGranted(.accessibility) ? .green : .orange,
                                showDot: true
                            )
                        }
                    }
                    Text(OmniL10n.loc("支持动态变量宏：{{date}}（今日日期）、{{datetime}}、{{timestamp}}、{{uuid}}、{{clipboard}}"))
                        .font(OmniFont.caption)
                        .foregroundStyle(.secondary)
                }
            }

            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(OmniL10n.loc("新增缩写展开规则"))
                        .font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 8) {
                        OmniTextField(placeholder: OmniL10n.loc("触发词（至少 2 字符），如 ;mail"), text: $newTrigger)
                            .frame(width: 170)
                        OmniTextField(placeholder: OmniL10n.loc("替换内容或宏，如 {{date}} 已完成"), text: $newExpansion)
                        OmniTextField(placeholder: OmniL10n.loc("备注"), text: $newNote)
                            .frame(width: 110)
                        OmniActionButton(title: OmniL10n.loc("添加规则"), systemImage: "plus", role: .primary) {
                            guard trimmedNewTrigger.count >= 2, !newExpansion.isEmpty else { return }
                            service.addTextRule(TextExpansionRule(trigger: trimmedNewTrigger, expansion: newExpansion, note: newNote))
                            newTrigger = ""
                            newExpansion = ""
                            newNote = ""
                        }
                        .disabled(trimmedNewTrigger.count < 2 || newExpansion.isEmpty)
                    }
                    if triggerTooShort {
                        Text(OmniL10n.loc("触发词至少需要 2 个字符，建议使用 ; 或 / 前缀避免误触发"))
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
            }

            VStack(spacing: 8) {
                ForEach(service.textRules) { rule in
                    OmniCard(padding: 10) {
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { _ in service.toggleTextRule(id: rule.id) }
                            ))
                            .labelsHidden()

                            OmniBadge(text: rule.trigger, color: .indigo)

                            Image(systemName: "arrow.right")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)

                            Text(rule.expansion)
                                .font(.system(size: 12, design: .monospaced))
                                .lineLimit(1)

                            Spacer()

                            if !rule.note.isEmpty {
                                Text(rule.note)
                                    .font(OmniFont.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                editingTextRule = rule
                            } label: {
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("编辑规则"))
                            Button {
                                service.removeTextRule(id: rule.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            OmniCard(padding: 12) {
                HStack(spacing: 10) {
                    OmniTextField(placeholder: OmniL10n.loc("沙盒试输测试（例如输入 ;date 或 ;uuid）"), text: $expanderTestInput)
                    if let matched = TextExpanderEngine.matchSuffix(
                        buffer: expanderTestInput,
                        rules: service.textRules,
                        clipboardText: NSPasteboard.general.string(forType: .string) ?? ""
                    ) {
                        OmniBadge(text: OmniL10n.locf("预览：%@", "\(matched.expanded)"), color: .green, showDot: true)
                    }
                }
            }
        }
    }

    private func loadApps() {
        Task.detached(priority: .userInitiated) {
            let discovered = LocalSearchEngine.scanInstalledApplications()
            var seen = Set<String>()
            var pairs: [(bundleID: String, name: String)] = []
            for app in discovered where !app.bundleIdentifier.isEmpty {
                if seen.insert(app.bundleIdentifier).inserted {
                    pairs.append((bundleID: app.bundleIdentifier, name: app.displayName))
                }
            }
            let finalPairs = pairs.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            await MainActor.run {
                self.installedApps = finalPairs
                if self.selectedAppBundleID.isEmpty, let first = finalPairs.first {
                    self.selectedAppBundleID = first.bundleID
                }
            }
        }
    }
}

private struct TextRuleEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var trigger: String
    @State private var expansion: String
    @State private var note: String
    let original: TextExpansionRule
    let onSave: (TextExpansionRule) -> Void

    init(rule: TextExpansionRule, onSave: @escaping (TextExpansionRule) -> Void) {
        self.original = rule
        _trigger = State(initialValue: rule.trigger)
        _expansion = State(initialValue: rule.expansion)
        _note = State(initialValue: rule.note)
        self.onSave = onSave
    }

    var body: some View {
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 12) {
            Text(OmniL10n.loc("编辑缩写展开规则"))
                .font(.system(size: 15, weight: .bold))
            OmniTextField(placeholder: OmniL10n.loc("触发词（至少 2 字符）"), text: $trigger)
            OmniCodeEditor(title: OmniL10n.loc("替换内容或宏"), text: $expansion, showPasteClear: false, showLineNumbers: false)
                .frame(height: 120)
            OmniTextField(placeholder: OmniL10n.loc("备注"), text: $note, monospaced: false)
            HStack {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { dismiss() }
                OmniActionButton(title: OmniL10n.loc("保存"), role: .primary) {
                    var updated = original
                    updated.trigger = cleanTrigger
                    updated.expansion = expansion
                    updated.note = note
                    onSave(updated)
                    dismiss()
                }
                .disabled(cleanTrigger.count < 2 || expansion.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
    }
}
