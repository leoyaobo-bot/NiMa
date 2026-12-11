import SwiftUI

struct HappyHorseSettings: View {
    @Environment(\.colorScheme) private var colorScheme
    let manager: PluginManager
    let update: ClientUpdater
    private typealias LocalState = SwiftUI.State
    @Binding var quickStart: Bool
    @Binding var marketTab: Int
    @LocalState private var idea = L10n.text("@NiuMaStore 开会投屏时，我希望电脑一直亮着。帮我在 NiMa 菜单里做个「防止休眠」开关：打开就保持亮屏，关掉就恢复原来的设置。先让我看看开关的样子。")
    let presentUpdate: () -> Void
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                sidebarButton("应用管理", symbol: "square.grid.2x2", quick: false)
                sidebarButton("快速接入", symbol: "terminal", quick: true)
                Spacer()
                versionLabel
            }
            .padding(14).frame(width: 178)
            .background(sidebarColor(light: 0xF1F2F4, dark: 0x313336))
            Group {
                if quickStart {
                    QuickStartPage(idea: $idea)
                } else {
                    PluginManagementView(manager: manager, tab: $marketTab, allowInstallation: {
                        if update.blocksInstallation || update.busy || update.phase == .needsRestart { presentUpdate(); return false }
                        return true
                    })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 740, minHeight: 400)

    }

    private var versionLabel: some View {
        Text(L10n.text("版本 %@", version)).font(.caption).foregroundStyle(.secondary).fixedSize()
    }

    private func sidebarColor(light: UInt32, dark: UInt32) -> Color {
        let rgb = colorScheme == .dark ? dark : light
        return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    private func sidebarButton(_ key: String, symbol: String, quick: Bool) -> some View {
        let selected = quickStart == quick
        return Button { quickStart = quick } label: {
            Label {
                Text(L10n.text(key)).fontWeight(selected ? .semibold : .regular)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(selected ? sidebarColor(light: 0x3061A2, dark: 0x9AC2FB) : Color.primary)
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(selected ? sidebarColor(light: 0xE0E7F0, dark: 0x414F60) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(manager.installing)
        .accessibilityAddTraits(quickStart == quick ? .isSelected : [])
    }
}

struct QuickStartPage: View {
    @Binding var idea: String
    var pasteboard: NSPasteboard = .general
    private typealias LocalState = SwiftUI.State
    @LocalState private var copied: Step?
    @LocalState private var showsInstallPrompt = false
    @LocalState private var showsSubmission = false
    @FocusState private var editingIdea: Bool

    private enum Step { case install, idea, submit }
    private var installPrompt: String {
        let location = RepositorySource.preferred == .domestic
            ? "https://cnb.cool/MR.Y/NiMaStore (skill/niuma-app)"
            : "https://github.com/leoyaobo-bot/NiMaStore/tree/main/skill/niuma-app"
        return L10n.text("请帮我安装 NiMaStore 开发技能：%@", location)
    }
    private let submissionPrompt = L10n.text("@NiuMaStore 这个版本我已经试用过了。请用我的 GitHub 账号，把这个应用投稿到 NiMaStore，并把投稿链接发给我。")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L10n.text("用 AI 做一个自己的 NiMa 工具"))
                        .font(.system(size: 21, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    hint("给常用的 AI 编程助手装上 NiMaStore 技能，然后告诉它你想做什么。AI 会先做个原型给你看，等你满意，再打包成能装进 NiMa 的应用。")
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        heading(1, "给 AI 装上 NiMaStore 技能")
                        Spacer()
                        copyButton(installPrompt, step: .install, label: "复制安装指令")
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        hint("只需装一次。把指令粘贴到你的 AI 编程助手里发送。已经装过？直接看下一步。")
                        DisclosureGroup(isExpanded: $showsInstallPrompt) {
                            promptBox(installPrompt)
                        } label: {
                            Text(L10n.text("查看完整安装指令"))
                                .font(.callout)
                                .foregroundStyle(Color.accentColor)
                        }
                    }.padding(.leading, 32)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        heading(2, "你想让电脑帮你做什么？")
                        Spacer()
                        copyButton(idea, step: .idea, label: "复制当前工具需求")
                            .disabled(idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        hint("可以直接试试这个例子，也可以改成自己的想法。")
                        TextEditor(text: $idea)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .focused($editingIdea)
                            .padding(7)
                            .frame(height: 92)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(alignment: .topLeading) {
                                if idea.isEmpty {
                                    Text(L10n.text("写下你想用的小工具…"))
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 12).padding(.top, 8)
                                        .allowsHitTesting(false).accessibilityHidden(true)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(editingIdea ? Color.accentColor : Color(nsColor: .separatorColor),
                                                  lineWidth: editingIdea ? 2 : 1)
                                    .allowsHitTesting(false)
                            }
                            .accessibilityLabel(L10n.text("给 AI 的需求"))
                            .onChange(of: idea) { if copied == .idea { copied = nil } }
                    }.padding(.leading, 32)
                }

                VStack(alignment: .leading, spacing: 9) {
                    Divider()
                    Button {
                        showsSubmission.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: showsSubmission ? "chevron.down" : "chevron.right")
                                .font(.caption).frame(width: 12)
                                .foregroundStyle(.secondary).accessibilityHidden(true)
                            Text(L10n.text("上架")).font(.headline)
                            Text(L10n.text("可选")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(L10n.text(showsSubmission ? "已展开" : "已收起"))
                    if showsSubmission {
                        VStack(alignment: .leading, spacing: 7) {
                            hint("自己用到这里就可以了。如果也想给别人用，可以请 AI 帮你投稿。审核通过后，其他人就能在 NiMa 应用市场找到并安装你的工具。")
                            HStack {
                                Text(L10n.text("投稿指令")).font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                copyButton(submissionPrompt, step: .submit, label: "复制投稿指令")
                            }
                            promptBox(submissionPrompt)
                        }.padding(.leading, 32)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: copied) {
            guard copied != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = nil
        }
    }

    private func hint(_ key: String) -> some View {
        Text(L10n.text(key))
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func promptBox(_ text: String) -> some View {
        Text(verbatim: text)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private func heading(_ number: Int, _ key: String) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: String(number))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            Text(L10n.text(key)).font(.headline)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func copyButton(_ text: String, step: Step, label: String) -> some View {
        Button {
            pasteboard.clearContents()
            copied = pasteboard.setString(text, forType: .string) ? step : nil
        } label: {
            Label(L10n.text(copied == step ? "已复制" : (step == .idea ? "复制给 AI" : label)),
                  systemImage: copied == step ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel(L10n.text(copied == step ? "已复制" : label))
    }
}

struct ClientUpdateSheet: View {
    let update: ClientUpdater
    let canRestart: () -> Bool
    let beforeQuit: () -> Void
    let close: () -> Void

    private var title: String {
        switch update.phase {
        case .idle, .checking: return L10n.text("正在检查更新…")
        case .unavailable: return L10n.text("暂时无法检查更新")
        case .downloading: return L10n.text("正在下载并校验安装包…")
        case .installing: return L10n.text("正在安装更新…")
        case .restarting: return L10n.text("正在重新打开快乐马…")
        case .needsRestart: return L10n.text("新版已安装")
        case .failed: return L10n.text("更新未完成")
        case .ready:
            switch update.status {
            case .required: return L10n.text("快乐马需要更新")
            case .recommended: return L10n.text("更新快乐马")
            case .current: return L10n.text("已是最新版本")
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if update.phase == .checking || update.busy {
                    ProgressView().controlSize(.small)
                }
                Text(title).font(.headline)
            }
            if update.phase == .unavailable {
                Text(L10n.text("无法获取或验证更新清单，请稍后重试。"))
            } else if update.phase == .needsRestart {
                Text(L10n.text("尚未确认新版启动。请退出当前版本，再从原位置打开快乐马。"))
            } else if update.phase == .failed {
                Text(update.failureMessage)
            } else if update.phase == .ready, update.blocksInstallation {
                Text(L10n.text("更新后可继续安装应用，已安装的工具仍可使用。"))
            }
            HStack {
                Spacer()
                Button(L10n.text("关闭"), action: close)
                    .keyboardShortcut(.cancelAction).disabled(update.busy)
                if update.phase == .needsRestart {
                    Button(L10n.text("退出当前版本")) { update.quitAfterUpdate(beforeQuit: beforeQuit) }
                        .keyboardShortcut(.defaultAction)
                } else if update.phase == .unavailable {
                    Button(L10n.text("重试")) { Task { await update.check() } }
                } else if (update.phase == .ready || update.phase == .failed) && update.status != .current {
                    Button(L10n.text("更新")) { Task { await update.install(canRestart: canRestart, beforeQuit: beforeQuit) } }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width:420).fixedSize(horizontal:false,vertical:true)

    }
}
