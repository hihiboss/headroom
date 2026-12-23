import SwiftUI
import Usage

struct HeadroomIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: Mark.menu).renderingMode(.original).resizable().scaledToFit()
            .frame(width: size, height: size)
    }
}

@MainActor
enum SettingsWindow {
    private final class Window: NSWindow {
        override func close() {
            super.close()
            contentViewController = nil
        }
    }

    private static var window: NSWindow?

    static func show(_ model: Dashboard) {
        if window?.contentViewController == nil {
            let controller = NSHostingController(rootView: SettingsPanel(model: model,
                maxHeight: (NSScreen.main?.visibleFrame.height ?? 760) - 48))
            controller.sizingOptions = [.preferredContentSize]
            if let window {
                window.contentViewController = controller
            } else {
                let panel = Window(contentViewController: controller)
                panel.styleMask = [.titled, .closable, .miniaturizable]
                panel.title = "Headroom 설정"
                panel.isReleasedWhenClosed = false
                panel.collectionBehavior = .moveToActiveSpace
                panel.center()
                window = panel
            }
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsPanel: View {
    @ObservedObject var model: Dashboard
    var maxHeight: CGFloat = 720
    @ObservedObject private var updates = Updates.shared
    @State private var invalidSelection = false
    @State private var confirm = false
    @State private var confirmBackupDeletion = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView { settings }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 468)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                HeadroomIcon(size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Headroom").font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("Know how much AI you have left.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text("v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4.0"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("OpenCodex").font(.headline)
                        Spacer()
                        if model.command == nil {
                            Label("위치 확인 필요", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        } else {
                            Label("실행 파일 확인됨", systemImage: "checkmark.circle.fill").foregroundStyle(.teal)
                        }
                    }
                    if let url = model.command ?? model.customLocation {
                        Text(url.path).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                            .textSelection(.enabled).help(url.path)
                    } else {
                        Text("OpenCodex.app을 선택하면 앱에 내장된 ocx를 사용합니다.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("위치 선택…", action: selectLocation)
                        if model.customLocation != nil {
                            Button("자동으로 찾기") { model.setLocation(nil) }
                        }
                        Spacer()
                        Button { model.refresh() } label: {
                            Label(model.loading.isEmpty ? "다시 확인" : "조회 중…", systemImage: "arrow.clockwise")
                        }
                    }.disabled(!model.loading.isEmpty)
                }.padding(9)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("에이전트 표시 및 사용량 출처").font(.headline)
                GroupBox {
                    VStack(spacing: 0) {
                        ForEach(Agent.allCases, id: \.self) { agent in
                            if agent != .codex { Divider() }
                            sourceRow(agent)
                        }
                    }.padding(.horizontal, 9)
                }
                Text("표시를 끄면 메뉴 막대와 팝업에서 숨기고 자동 조회를 멈춥니다.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Claude Code 설정 백업 보관 기간")
                    Spacer()
                    Picker("보관 기간", selection: $model.backupDays) {
                        ForEach(Dashboard.retentionOptions, id: \.self) { Text("\($0)일").tag($0) }
                    }.labelsHidden().frame(width: 82)
                    Button("백업 삭제…") { confirmBackupDeletion = true }
                }
                if let notice = model.backupNotice {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                }
            }
            GroupBox {
                VStack(spacing: 10) {
                    HStack {
                        Text("한도 표시").font(.headline)
                        Spacer()
                        Picker("한도 표시", selection: $model.displayMode) {
                            Text("사용량").tag(Limit.DisplayMode.used)
                            Text("남은 사용량").tag(Limit.DisplayMode.remaining)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 162)
                    }
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("메뉴 막대").font(.headline)
                            Text("5시간 한도를 우선 표시합니다.").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("표시 대상", selection: $model.selected) {
                            Text("전체").tag(nil as Agent?)
                            ForEach(model.visibleAgents, id: \.self) { agent in Text(agent.rawValue).tag(Optional(agent)) }
                        }.labelsHidden().frame(width: 162)
                    }
                }.padding(9)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("앱 업데이트").font(.headline)
                        if let date = updates.lastCheck {
                            Text("최근 확인 " + date.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary).font(.caption).lineLimit(1)
                        }
                        Spacer()
                        if updates.problem == nil {
                            Button("지금 확인…") { updates.check() }
                                .disabled(!updates.canCheck && updates.availableVersion == nil)
                        }
                    }
                    if let issue = updates.problem {
                        Text(issue).font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 20) {
                            Toggle("자동으로 확인", isOn: Binding(
                                get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) }))
                            Toggle("자동 다운로드 및 설치", isOn: Binding(
                                get: { updates.automaticChecks && updates.automaticInstall }, set: { updates.setAutomaticInstall($0) }))
                            .disabled(!updates.automaticChecks)
                        }.toggleStyle(.checkbox)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(9)
            }
        }
        .padding(20).frame(width: 468)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("Claude Code 설정 백업을 모두 삭제할까요?", isPresented: $confirmBackupDeletion) {
            Button("취소", role: .cancel) {}
            Button("모두 삭제", role: .destructive) { model.cleanBackups(all: true) }
        } message: {
            Text("Headroom이 저장한 설정 백업은 복구할 수 없습니다. 현재 설정과 사용량 기록은 유지합니다.")
        }
        .alert("OpenCodex 실행 파일을 사용할 수 없습니다.", isPresented: $invalidSelection) {
            Button("확인") {}
        } message: {
            Text("OpenCodex.app 또는 ocx, opencodex 파일을 선택하세요. 파일과 경로의 소유자 및 쓰기 권한을 확인하세요.")
        }
        .alert(model.linked ? "Claude Code 연결을 해제할까요?" : "Claude Code 상태 표시줄을 연결할까요?", isPresented: $confirm) {
            Button("취소", role: .cancel) {}
            Button(model.linked ? "연결 해제" : "연결") { model.toggleLink() }
        } message: {
            let action = model.linked ? "기존 상태 표시줄 명령을 복원하고 사용량 기록을 삭제합니다." : "기존 상태 표시줄 명령 앞에 Headroom을 추가합니다. 사용량 기록에는 한도와 시각만 저장합니다. 연결 후 Claude Code를 다시 시작하세요."
            Text("변경 전에 ~/.claude/settings.json 전체를 백업합니다. 백업 보관 기간은 \(model.backupDays)일입니다.\n\n\(action)")
        }
        .alert("상태 표시줄 설정을 변경할 수 없습니다.", isPresented: $model.linkFailed) {
            Button("확인") {}
        } message: { Text("~/.claude/settings.json 형식과 쓰기 권한을 확인하세요. 심볼릭 링크는 지원하지 않습니다.") }
    }

    private func selectLocation() {
        let picker = NSOpenPanel()
        picker.title = "OpenCodex 위치 선택"
        picker.message = "OpenCodex.app 또는 ocx, opencodex 실행 파일을 선택하세요."
        picker.prompt = "선택"
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.resolvesAliases = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        guard OpenCodexLocation.command(at: url) != nil else { invalidSelection = true; return }
        model.setLocation(url)
    }

    private func sourceRow(_ agent: Agent) -> some View {
        HStack(spacing: 9) {
            let size: CGFloat = agent == .claude ? 26 : 32
            Image(nsImage: agent.artwork(dark: scheme == .dark)).resizable().scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: agent == .claude ? 6 : 0))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(agent.rawValue).fontWeight(.medium)
                Text(status(agent)).font(.caption).foregroundStyle(.secondary)
                if !model.hidden.contains(agent) && agent == .claude && (model.linked || model.source(agent) == .direct) {
                    Button(model.linked ? "상태 표시줄 연결 해제…" : "상태 표시줄 연결…") { confirm = true }
                        .buttonStyle(.link).font(.caption)
                }
                if !model.hidden.contains(agent) && agent == .gemini && (model.enabled || model.source(agent) == .direct) {
                    Button(model.enabled ? "agy 조회 중지" : "agy 조회 시작") {
                        model.enabled.toggle()
                        if model.enabled { model.query(.gemini) }
                        else if model.pools[agent] == nil {
                            model.readings[agent] = nil
                            model.errors[agent] = nil
                        }
                    }.buttonStyle(.link).font(.caption)
                }
            }
            Spacer()
            Picker(agent.rawValue, selection: Binding(
                get: { model.source(agent) },
                set: { model.changeSource(agent, to: $0) }
            )) {
                Text("자동").tag(Source.automatic)
                Text("OpenCodex만").tag(Source.openCodex)
                Text(agent == .claude ? "상태 표시줄" : "기본 CLI").tag(Source.direct)
            }.labelsHidden().frame(width: 132)
                .disabled(model.hidden.contains(agent) || model.loading.contains(agent))
            Toggle("\(agent.rawValue) 표시", isOn: Binding(
                get: { !model.hidden.contains(agent) },
                set: { model.setVisible($0, for: agent) }
            ))
            .toggleStyle(.switch).controlSize(.small).labelsHidden().help("\(agent.rawValue) 사용량 표시")
        }.padding(.vertical, 9)
    }

    private func status(_ agent: Agent) -> String {
        if model.hidden.contains(agent) { return "표시 꺼짐" }
        if model.loading.contains(agent) { return "조회 중…" }
        if model.source(agent) != .direct && model.command == nil && model.readings[agent] == nil {
            return "OpenCodex 위치 확인 필요"
        }
        if let error = model.errors[agent] { return error }
        if let accounts = model.pools[agent] {
            if model.account(agent)?.needsReauth == true { return "OpenCodex · 재인증 필요" }
            return "OpenCodex · 계정 \(accounts.count)개" + (model.limits(agent).isEmpty ? " · 한도 대기" : "")
        }
        if model.readings[agent] != nil { return agent == .claude ? "상태 표시줄" : "기본 CLI" }
        return "사용량 대기 중"
    }
}
