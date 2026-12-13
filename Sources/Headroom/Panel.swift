import SwiftUI
import Usage

extension Agent {
    // sRGB stops sampled from the product artwork.
    var fill: LinearGradient {
        let stops: [Int] = switch self {
        case .codex: [0x4046F7, 0x6479F8, 0xA8A3FA]
        case .claude: [0xD97757, 0xD97757]
        case .gemini: [0x389BFD, 0x44A4F3, 0x71C19D, 0xD2B75D, 0xFB654C]
        }
        let colors = stops.map { rgb in
            Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

struct Panel: View {
    @ObservedObject var model: Dashboard
    @ObservedObject private var updates = Updates.shared
    var maxHeight: CGFloat = 720
    var dismiss: () -> Void = {}
    let openSettings: () -> Void
    @State private var expanded = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HeadroomIcon(size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Headroom").font(.system(size: 19, weight: .bold, design: .rounded))
                    Text("Know how much AI you have left.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.refresh() } label: {
                    if model.loading.isEmpty { Image(systemName: "arrow.clockwise").frame(width: 26, height: 26) }
                    else { ProgressView().controlSize(.small).frame(width: 26, height: 26) }
                }
                .buttonStyle(.borderless).disabled(!model.loading.isEmpty)
                .keyboardShortcut("r").help("새로고침 (⌘R)").accessibilityLabel("새로고침")
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17))
                        .symbolRenderingMode(.hierarchical).frame(width: 24, height: 26)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction).help("닫기 (Esc)").accessibilityLabel("닫기")
            }
            .padding(.horizontal, 17).padding(.vertical, 14)
            .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .vertical) {
                cards.fixedSize(horizontal: false, vertical: true)
                ScrollView { cards }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 8) {
                Button { openSettings() } label: {
                    Label("설정", systemImage: "gearshape")
                }
                .keyboardShortcut(",").help("설정 (⌘,)")
                Spacer()
                if let version = updates.availableVersion {
                    Button {
                        dismiss()
                        updates.check()
                    } label: {
                        Label("v\(version) 업데이트", systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(Color.accentColor).lineLimit(1)
                    }
                } else if !model.visibleAgents.isEmpty {
                    Text("5분마다 자동 조회").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Divider().frame(height: 12)
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power").frame(width: 18, height: 18)
                }
                .keyboardShortcut("q").help("Headroom 종료 (⌘Q)").accessibilityLabel("Headroom 종료")
            }
            .font(.system(size: 12, weight: .medium)).buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 374).frame(maxHeight: maxHeight)
        .background(scheme == .dark ? Color(white: 0.125) : Color(red: 0.946, green: 0.956, blue: 0.965))
    }

    private var cards: some View {
        VStack(spacing: 9) {
            if model.visibleAgents.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash").font(.title2).foregroundStyle(.secondary)
                    Text("표시 중인 에이전트가 없습니다.").font(.headline)
                    Button("설정에서 선택…", action: openSettings).controlSize(.small)
                }.frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            if model.needsLocation {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("OpenCodex 위치를 확인하세요.").font(.callout)
                    Spacer()
                    Button("설정 열기") { openSettings() }.controlSize(.small)
                }.padding(12).background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            }
            ForEach(model.visibleAgents, id: \.self) { agent in
                card(agent)
            }
        }.padding(.horizontal, 12)
    }

    private func card(_ agent: Agent) -> some View {
        let current = model.limits(agent)
        let limits = rowsForDisplay(current)
        let direct = model.source(agent) == .direct
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                let size: CGFloat = agent == .claude ? 29 : 36
                Image(nsImage: agent.artwork(dark: scheme == .dark)).renderingMode(.original).resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: agent == .claude ? 7 : 0))
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.rawValue).font(.system(size: 14, weight: .semibold))
                    if let reading = model.readings[agent] {
                        let source = model.pools[agent] == nil ? (agent == .claude ? "상태 표시줄" : "CLI") : "OpenCodex"
                        Text(source + " · " + timestamp(reading.date))
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            .help(reading.date.formatted() + " 조회")
                    }
                }
                Spacer()
                if let value = model.primary(agent) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let wait = value.waitTime(at: model.now) {
                            Label(wait, systemImage: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.red)
                                .accessibilityLabel(wait + " 후 초기화")
                        } else {
                            Text(value.display(model.displayMode)).font(.system(size: 23, weight: .bold, design: .rounded)).monospacedDigit()
                                .foregroundStyle((value.remaining ?? 100) <= 10 ? Color.red : .primary)
                            if value.period == .week { weeklyIcon }
                            Text((value.period == .fiveHours ? "5시간 " : "") + value.suffix(model.displayMode))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }.help(value.label + " 기준")
                } else if model.loading.contains(agent) {
                    Text("조회 중…").foregroundStyle(.secondary).font(.caption)
                } else if (model.pools[agent]?.count ?? 0) > 1 && model.account(agent) == nil {
                    Text("—").foregroundStyle(.secondary)
                } else if direct && agent == .claude && !model.linked {
                    Button("연결 설정…") { openSettings() }.controlSize(.small)
                } else if direct && agent == .gemini && !model.enabled {
                    Button("조회 시작") { model.enabled = true; model.query(.gemini) }.controlSize(.small)
                } else if !direct && model.needsLocation {
                    Text("조회 대기").font(.caption).foregroundStyle(.secondary)
                } else if !direct || agent != .claude {
                    Button("다시 시도") { model.query(agent) }.controlSize(.small)
                }
            }
            if let accounts = model.pools[agent], accounts.count > 1 {
                accountPicker(agent, accounts)
            }
            if !limits.isEmpty {
                rows(expanded ? limits : Array(limits.prefix(4)), agent)
            }
            if limits.count > 4 {
                Button(expanded ? "접기" : "한도 \(limits.count)개 모두 보기") { expanded.toggle() }
                    .buttonStyle(.link).font(.caption)
            }
            if let error = model.errors[agent] {
                if direct || !model.needsLocation || !limits.isEmpty {
                    Text((limits.isEmpty ? "" : "* 이전 값 · ") + error).foregroundStyle(.secondary).font(.caption)
                }
            } else if limits.isEmpty && !model.loading.contains(agent) {
                Text(hint(agent)).foregroundStyle(.secondary).font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .dark ? Color(white: 0.18) : .white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.055)))
    }

    private func accountLimits(_ account: QuotaAccount, _ agent: Agent) -> [Limit] {
        Reading(account.limits, date: model.readings[agent]?.date ?? model.now).active(at: model.now)
    }

    private func accountTitle(_ account: QuotaAccount, _ agent: Agent) -> String {
        var tags = [String]()
        if let time = account.recentUse { tags.append("최근 사용 " + timestamp(time)) }
        if account.active { tags.append("OpenCodex 선택") }
        if model.decreased[agent]?.contains(account.id) == true { tags.append("잔여량 감소") }
        if account.paused { tags.append("일시 정지") }
        return tags.isEmpty ? account.name : account.name + "  (" + tags.joined(separator: " · ") + ")"
    }

    private func displayTitle(_ account: QuotaAccount?, _ agent: Agent) -> String {
        guard let account else { return "표시할 계정 선택" }
        if model.pinned[agent] != nil { return "표시 고정 · " + account.name }
        if account.recentUse != nil { return "최근 사용 · " + account.name }
        return "OpenCodex 선택 · " + account.name
    }

    @ViewBuilder
    private func accountPicker(_ agent: Agent, _ accounts: [QuotaAccount]) -> some View {
        let selected = model.account(agent)
        let follow = agent == .codex ? "자동 표시 · 최근 사용 우선" : "OpenCodex 선택 따라가기"
        Menu {
            Button {
                model.pick(nil, for: agent)
            } label: {
                if model.pinned[agent] == nil { Label(follow, systemImage: "checkmark") }
                else { Text(follow) }
            }
            Divider()
            ForEach(accounts) { account in
                let summary = accountLimits(account, agent).map { limit in
                    let label = limit.label.replacingOccurrences(of: "주간", with: "🗓")
                    let amount = limit.waitTime(at: model.now).map { "↻ " + $0 } ?? limit.detail(model.displayMode)
                    return label + " " + amount
                }.joined(separator: "  ")
                let status = account.needsReauth ? "재인증 필요" : summary
                let name = accountTitle(account, agent) + "   " + status
                Button { model.pick(account.id, for: agent) } label: {
                    if model.pinned[agent] == account.id { Label(name, systemImage: "checkmark") }
                    else { Text(name) }
                }
            }
        } label: {
            Label(displayTitle(selected, agent), systemImage: model.pinned[agent] == nil ? "person.2" : "pin")
                .lineLimit(1).truncationMode(.middle)
        }.menuStyle(.borderlessButton).menuIndicator(.visible).controlSize(.small)
            .frame(maxWidth: .infinity).padding(.horizontal, 8).padding(.vertical, 5)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
            .help("Headroom에 표시할 계정만 바뀝니다. OpenCodex 선택과 기존 대화에서 사용하는 계정은 다를 수 있습니다.")

        if let selected, let other = accounts.first(where: {
            $0.id != selected.id && ($0.active || $0.recentUse != nil || accounts.count == 2)
        }) {
            let value = Limit.primary(in: accountLimits(other, agent))
            HStack(spacing: 5) {
                if model.decreased[agent]?.contains(other.id) == true {
                    Image(systemName: "arrow.down.right").help("직전 조회보다 잔여량이 줄었습니다.")
                }
                Text(displayTitleForOther(other)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if let value {
                    if value.period == .week { weeklyIcon }
                    else { Text(value.label).lineLimit(1) }
                    if let wait = value.waitTime(at: model.now) {
                        Label(wait, systemImage: "clock.arrow.circlepath")
                    } else { Text(value.detail(model.displayMode)).monospacedDigit() }
                } else { Text(other.needsReauth ? "재인증 필요" : "—") }
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
            .help(accountTitle(other, agent))
        }
    }

    private func displayTitleForOther(_ account: QuotaAccount) -> String {
        if account.recentUse != nil { return "최근 사용 · " + account.name }
        return account.active ? "OpenCodex 선택 · " + account.name : account.name
    }

    private func rowsForDisplay(_ limits: [Limit]) -> [Limit] {
        guard limits.contains(where: { $0.period != nil }) else { return limits }
        var result = [Limit]()
        var groups = Set<String>()
        for limit in limits {
            guard limit.period != nil else { result.append(limit); continue }
            let prefix = limit.label.components(separatedBy: " · ").dropLast().joined(separator: " · ")
            guard groups.insert(prefix).inserted else { continue }
            for period in [Limit.Period.fiveHours, .week] {
                let matches = limits.filter {
                    $0.period == period && $0.label.components(separatedBy: " · ").dropLast().joined(separator: " · ") == prefix
                }
                if matches.isEmpty {
                    let label = prefix.isEmpty ? period.rawValue : prefix + " · " + period.rawValue
                    result.append(Limit(label, remaining: nil, reset: nil))
                } else { result += matches }
            }
        }
        return result
    }

    private func timestamp(_ date: Date) -> String {
        let today = Calendar.current.isDate(date, inSameDayAs: model.now)
        let fields = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", fields.hour ?? 0, fields.minute ?? 0)
        return today ? time : "\(fields.month ?? 0)/\(fields.day ?? 0) " + time
    }

    private func hint(_ agent: Agent) -> String {
        if let account = model.account(agent) {
            return account.needsReauth ? "OpenCodex에서 이 계정을 다시 인증하세요." : "OpenCodex에서 현재 한도를 제공하지 않습니다."
        }
        if (model.pools[agent]?.count ?? 0) > 1 {
            return "사용 중인 계정을 확인할 수 없습니다. 표시할 계정을 선택하세요."
        }
        return switch agent {
        case .claude: model.linked ? "Claude Code에서 다음 응답을 받으면 표시됩니다." : "상태 표시줄을 연결하면 사용량이 표시됩니다."
        case .gemini where !model.enabled: "터미널에서 agy에 로그인한 뒤 조회하세요."
        default: "한도 초기화 후 새 정보를 기다리고 있습니다."
        }
    }

    private func rows(_ limits: [Limit], _ agent: Agent) -> some View {
        VStack(spacing: 10) {
            ForEach(limits.indices, id: \.self) { index in
                let limit = limits[index]
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        if limit.period == .week {
                            if limit.label != "주간" {
                                Text(String(limit.label.dropLast(" · 주간".count))).lineLimit(1)
                            }
                            weeklyIcon
                        } else {
                            Text(limit.label).fontWeight(.medium).lineLimit(1).help(limit.label)
                        }
                        if limits.count > 1 {
                            Text(limit.detail(model.displayMode)).monospacedDigit().fontWeight(.semibold)
                                .foregroundStyle((limit.remaining ?? 100) <= 10 ? Color.red : .primary)
                        }
                        Spacer(minLength: 1)
                        if limit.remaining == nil && limit.count == nil {
                            Text("현재 값 없음").foregroundStyle(.secondary)
                        } else if let reset = limit.reset {
                            if limit.waitTime(at: model.now) != nil {
                                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.red)
                            }
                            Text(Limit.timeUntil(reset, from: model.now) + " 후 초기화").foregroundStyle(.secondary).fixedSize()
                                .help(reset.formatted(date: .long, time: .shortened))
                        }
                    }.font(.system(size: 11))
                    if let value = limit.percentage(model.displayMode) {
                        Capsule().fill(.primary.opacity(0.08)).frame(height: 6)
                            .overlay(alignment: .leading) {
                                GeometryReader { geo in
                                    Capsule().fill(agent.fill)
                                        .frame(width: geo.size.width * value / 100)
                                }
                            }
                    }
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private var weeklyIcon: some View {
        Image(systemName: "calendar").accessibilityLabel("주간 한도").help("주간 한도")
    }
}
