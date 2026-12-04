import AppKit
import OmniKitCore
import SwiftUI

struct BatchRenameView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var fileURLs: [URL] = []
    @State private var rule = BatchRenameRule()
    @State private var undoJournal: [BatchRenameUndoEntry] = []

    private var previewItems: [BatchRenamePreviewItem] {
        BatchRenameEngine.preview(urls: fileURLs, rule: rule)
    }

    private var hasCollisions: Bool {
        previewItems.contains { $0.hasCollision || $0.errorMessage != nil }
    }

    private var changedCount: Int {
        previewItems.filter { $0.isChanged && !$0.hasCollision && $0.errorMessage == nil }.count
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Rules Sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("查找与替换"))
                                .font(.system(size: 12.5, weight: .semibold))
                            OmniTextField(placeholder: OmniL10n.loc("查找内容（支持正则）"), text: $rule.findText)
                            OmniTextField(placeholder: OmniL10n.loc("替换为（可留空删除）"), text: $rule.replaceText)
                            HStack(spacing: 12) {
                                Toggle(OmniL10n.loc("正则模式"), isOn: $rule.useRegex)
                                Toggle(OmniL10n.loc("忽略大小写"), isOn: $rule.caseInsensitive)
                            }
                            .font(.system(size: 11.5))
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("前后缀与扩展名"))
                                .font(.system(size: 12.5, weight: .semibold))
                            OmniTextField(placeholder: OmniL10n.loc("添加前缀（如 2026_）"), text: $rule.prefix)
                            OmniTextField(placeholder: OmniL10n.loc("添加后缀（如 _final）"), text: $rule.suffix)
                            OmniTextField(placeholder: OmniL10n.loc("统一修改扩展名（留空保持）"), text: $rule.customExtension)
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(OmniL10n.loc("自动递增编号"), isOn: $rule.addNumbering)
                                .font(.system(size: 12.5, weight: .semibold))

                            if rule.addNumbering {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("起始")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberStart, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("步长")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberStep, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("位数")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberPadding, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                }
                                OmniSegmentedControl(
                                    options: RenameNumberPosition.allCases.map { ($0, $0.title) },
                                    selection: $rule.numberPosition
                                )
                            }
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("大小写与命名风格"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Picker(OmniL10n.loc("命名风格"), selection: $rule.caseMode) {
                                ForEach(RenameCaseMode.allCases) { m in
                                    Text(m.title).tag(m)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                }
                .padding(14)
            }
            .frame(width: 290)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            // Right Preview & Action Table
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    OmniActionButton(title: appState.t("添加文件…", "Add Files…"), systemImage: "plus", role: .secondary) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = true
                        if panel.runModal() == .OK {
                            for url in panel.urls where !fileURLs.contains(url) {
                                fileURLs.append(url)
                            }
                        }
                    }

                    if !fileURLs.isEmpty {
                        OmniActionButton(title: appState.t("清空列表", "Clear"), role: .secondary) {
                            fileURLs.removeAll()
                        }
                    }

                    if !undoJournal.isEmpty {
                        OmniActionButton(title: appState.t("撤销上次重命名", "Undo Rename"), systemImage: "arrow.uturn.backward", role: .secondary) {
                            let reverted = BatchRenameEngine.undo(journal: undoJournal)
                            fileURLs = undoJournal.map(\.to)
                            undoJournal.removeAll()
                            ToastHUDController.shared.show(message: OmniL10n.locf("已还原 %@ 个文件名", "\(reverted)"), symbol: "arrow.uturn.backward", accent: .green)
                        }
                    }

                    Spacer()

                    if hasCollisions {
                        OmniBadge(text: appState.t("存在重名冲突", "Name Conflict"), color: .red, showDot: true)
                    } else {
                        OmniBadge(text: OmniL10n.locf("待修改 %@ / %@", "\(changedCount)", "\(previewItems.count)"), color: changedCount > 0 ? .green : .secondary)
                    }

                    OmniActionButton(title: appState.t("执行重命名", "Apply Rename"), systemImage: "checkmark.circle.fill", role: .primary) {
                        let result = BatchRenameEngine.apply(items: previewItems)
                        if result.renamedCount > 0 {
                            fileURLs = result.undoJournal.map(\.from)
                            undoJournal = result.undoJournal
                            ToastHUDController.shared.show(
                                message: OmniL10n.locf("已完成 %@ 个文件重命名", "\(result.renamedCount)"),
                                symbol: "checkmark.circle.fill",
                                accent: .green
                            )
                        } else if !result.errors.isEmpty {
                            ToastHUDController.shared.show(
                                message: result.errors.first ?? appState.t("重命名失败", "Rename failed"),
                                symbol: "exclamationmark.triangle",
                                accent: .red
                            )
                        }
                    }
                    .disabled(changedCount == 0 || hasCollisions)
                }
                .padding(14)

                Divider().opacity(0.45)

                if previewItems.isEmpty {
                    OmniEmptyState(
                        icon: "pencil.and.list.clipboard",
                        title: appState.t("拖入文件到此开始批量重命名", "Drop Files Here to Batch Rename"),
                        subtitle: appState.t("支持正则查找替换、递增序号、前缀后缀、命名风格转换，以及安全的防冲突执行与一键撤销", "Regex find & replace, counters, case conversion, conflict checks, and one-click undo")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(previewItems) { item in
                                HStack(spacing: 10) {
                                    Text(item.originalName)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(item.isChanged ? Color.accentColor : Color.secondary.opacity(0.4))

                                    HStack(spacing: 6) {
                                        Text(item.newName)
                                            .font(.system(size: 12, weight: item.isChanged ? .semibold : .regular, design: .monospaced))
                                            .foregroundStyle(item.hasCollision || item.errorMessage != nil ? Color.red : (item.isChanged ? Color.green : Color.primary))
                                            .lineLimit(1)
                                        if let err = item.errorMessage {
                                            OmniBadge(text: err, color: .red)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(OmniPalette.subtleSurface(colorScheme))
                                )
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            if !fileURLs.contains(url) {
                                fileURLs.append(url)
                            }
                        }
                    }
                }
                return true
            }
        }
    }
}
