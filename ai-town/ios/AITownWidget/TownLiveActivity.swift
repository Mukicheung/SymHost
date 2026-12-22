import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - 2027 旗舰仪器级灵动岛与锁屏实时活动色系（深邃宝石语义 + 黑曜光学半透锁屏底）

private enum IslandTone {
    static let ink = Color(red: 0.957, green: 0.957, blue: 0.965)        // #F4F4F6
    static let body = Color(red: 0.845, green: 0.845, blue: 0.875)       // #D7D7DF
    static let sub = Color(red: 0.596, green: 0.596, blue: 0.635)        // #9898A2
    static let cobaltBase = Color(red: 0.102, green: 0.482, blue: 1.000) // #1A7BFF
    static let cobaltInk = Color(red: 0.455, green: 0.722, blue: 1.000)  // #74B8FF
    static let amberBase = Color(red: 1.000, green: 0.584, blue: 0.000)  // #FF9500
    static let amberInk = Color(red: 1.000, green: 0.714, blue: 0.282)   // #FFB648
    static let indigoBase = Color(red: 0.557, green: 0.322, blue: 1.000) // #8E52FF
    static let indigoInk = Color(red: 0.733, green: 0.596, blue: 1.000)  // #BB98FF
    static let doneBase = Color(red: 0.188, green: 0.820, blue: 0.345)   // #30D158（单点完成勾标与状态字）
    static let badBase = Color(red: 1.000, green: 0.231, blue: 0.188)    // #FF3B30
    static let badInk = Color(red: 1.000, green: 0.420, blue: 0.388)     // #FF6B63
    static let trayBg = Color.white.opacity(0.075)
    static let pillBg = Color.white.opacity(0.12)
    static let track = Color.white.opacity(0.13)
    static let lockTint = Color(red: 0.055, green: 0.063, blue: 0.084).opacity(0.84)
}

private extension TownJobAttributes.ContentState {
    var failed: Bool { done && ["没做成", "超时", "已停止", "失败"].contains(note) }

    func baseColor(jobID: String) -> Color {
        if failed { return IslandTone.badBase }
        if done { return IslandTone.doneBase }
        if isVoice { return IslandTone.ink }
        if waitingConfirm { return IslandTone.amberBase }
        if jobID.hasPrefix("sv:") { return IslandTone.indigoBase }
        return IslandTone.cobaltBase
    }

    func inkColor(jobID: String) -> Color {
        if failed { return IslandTone.badInk }
        if done { return IslandTone.doneBase }
        if isVoice { return IslandTone.ink }
        if waitingConfirm { return IslandTone.amberInk }
        if jobID.hasPrefix("sv:") { return IslandTone.indigoInk }
        return IslandTone.cobaltInk
    }

    var effectiveProgress: Double {
        if isVoice { return min(max(progress ?? 0.04, 0.03), 1.0) }
        if done { return 1.0 }
        if let p = progress, p > 0 { return min(max(p, 0.08), 0.98) }
        if let s = parsedSteps, s.total > 0 {
            return min(max(Double(s.done) / Double(s.total), 0.12), 0.96)
        }
        return 0.18
    }

    var parsedSteps: (done: Int, total: Int)? {
        let parts = stepBadge.split(separator: "/")
        guard parts.count == 2,
              let d = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let t = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              t >= 2, t <= 12 else { return nil }
        return (min(max(d, 0), t), t)
    }

    var displaySummary: String {
        if done {
            if !resultSummary.isEmpty { return resultSummary }
            if !note.isEmpty && note != "已交付" { return note }
            return "已完成本轮推理与执行，点击查看详情"
        }
        if isVoice {
            return note.isEmpty ? "正在朗读对话回复…" : note
        }
        return note.isEmpty ? "正在后台推进推理与工具调用…" : note
    }
}

// MARK: - 双轨光学环形进度仪（紧凑态 / 极简态 / 展开态 / 锁屏统一视觉锚点）

private struct IslandRingMark: View {
    var jobID: String
    var state: TownJobAttributes.ContentState
    var isStale: Bool = false
    var size: CGFloat = 18

    var body: some View {
        let base = state.baseColor(jobID: jobID)
        let bright = state.inkColor(jobID: jobID)

        ZStack {
            if state.done {
                Image(systemName: state.failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(bright)
            } else {
                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: max(1.8, size * 0.115))
                Circle()
                    .trim(from: 0, to: state.effectiveProgress)
                    .stroke(
                        bright,
                        style: StrokeStyle(lineWidth: max(1.9, size * 0.12), lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Image(systemName: centerSymbol)
                    .font(.system(size: size * 0.43, weight: .bold))
                    .foregroundStyle(state.isVoice && state.isPaused ? IslandTone.sub : bright)
            }
        }
        .frame(width: size, height: size)
        .opacity(isStale && !state.done ? 0.82 : 1.0)
        .background(
            Circle().fill(base.opacity(0.01))
        )
    }

    private var centerSymbol: String {
        if state.isVoice {
            return state.isPaused ? "pause.fill" : "waveform"
        }
        if state.waitingConfirm {
            return "hand.raised.fill"
        }
        if jobID.hasPrefix("sv:") {
            return "film.fill"
        }
        return "sparkles"
    }
}

// MARK: - 右上角仪表读数（去刺眼实心色块，改为通透宝石胶囊 + 等宽跑表 / 定格耗时）

private struct IslandTelemetryTrailing: View {
    var jobID: String
    var state: TownJobAttributes.ContentState
    var isStale: Bool

    var body: some View {
        let base = state.baseColor(jobID: jobID)
        let bright = state.inkColor(jobID: jobID)

        if state.isVoice {
            HStack(spacing: 5) {
                Text(state.rateLabel.isEmpty ? "1x" : state.rateLabel)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(IslandTone.ink)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(IslandTone.pillBg, in: Capsule())
                Text(state.isPaused ? "已暂停" : (state.stepBadge.isEmpty ? "朗读中" : state.stepBadge))
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(state.isPaused ? IslandTone.sub : IslandTone.ink)
                    .contentTransition(.numericText())
            }
        } else if state.done {
            HStack(spacing: 4) {
                Text(state.failed ? state.note : (state.durationText.isEmpty ? "已交付" : "完成 · \(state.durationText)"))
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(bright)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(base.opacity(0.20), in: Capsule())
            }
        } else {
            HStack(spacing: 5) {
                if !state.stageTag.isEmpty {
                    Text(state.stageTag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(bright)
                        .lineLimit(1)
                }
                if !state.stepBadge.isEmpty {
                    Text(state.stepBadge)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(bright)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(base.opacity(0.24), in: Capsule())
                        .contentTransition(.numericText())
                }
                if !isStale {
                    Text(timerInterval: state.started...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(IslandTone.sub)
                }
            }
        }
    }
}

// MARK: - 锁屏实时活动横幅（黑曜半透玻璃 + 左宝石光晕锚点 + 分段步骤轨 + 原位闭环按钮）

private struct LockScreenLiveView: View {
    var attrs: TownJobAttributes
    var state: TownJobAttributes.ContentState
    var isStale: Bool

    private var speakURL: URL? {
        guard attrs.jobID.hasPrefix("agy:") else { return nil }
        let sep = attrs.deepLink.contains("?") ? "&" : "?"
        return URL(string: "\(attrs.deepLink)\(sep)speak=1")
    }

    var body: some View {
        let base = state.baseColor(jobID: attrs.jobID)
        let bright = state.inkColor(jobID: attrs.jobID)
        let steps = state.parsedSteps

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 11) {
                ZStack {
                    Circle()
                        .fill(base.opacity(0.18))
                        .frame(width: 36, height: 36)
                    IslandRingMark(jobID: attrs.jobID, state: state, isStale: isStale, size: 21)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(state.isVoice ? "语音播报" : "\(attrs.worker) · \(attrs.kind)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(IslandTone.sub)
                        if !state.isVoice && !state.done && state.parallelCount > 1 {
                            Text("共 \(state.parallelCount) 项并行")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(bright)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(base.opacity(0.22), in: Capsule())
                        }
                    }
                    Text(attrs.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(IslandTone.ink)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.system(size: 12))
                        .foregroundStyle(state.done ? IslandTone.body : IslandTone.sub)
                        .lineLimit(state.done || state.isVoice ? 2 : 1)
                }

                Spacer(minLength: 6)

                if state.isVoice {
                    HStack(spacing: 6) {
                        Button(intent: ToggleTownSpeechIntent()) {
                            Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 30, height: 30)
                                .background(IslandTone.ink, in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: SkipTownSpeechIntent()) {
                            Image(systemName: "goforward.15")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(IslandTone.pillBg, in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: CycleSpeechRateIntent()) {
                            Text(state.rateLabel.isEmpty ? "1x" : state.rateLabel)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6.5)
                                .frame(height: 28)
                                .background(IslandTone.pillBg, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button(intent: StopTownSpeechIntent()) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(IslandTone.sub)
                                .frame(width: 26, height: 26)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                } else if state.done {
                    VStack(alignment: .trailing, spacing: 5) {
                        if !state.durationText.isEmpty {
                            Text(state.durationText)
                                .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(bright)
                        }
                        HStack(spacing: 5) {
                            if let sURL = speakURL {
                                Link(destination: sURL) {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(IslandTone.ink)
                                        .frame(width: 26, height: 26)
                                        .background(IslandTone.pillBg, in: Circle())
                                }
                            }
                            Button(intent: AcknowledgeLiveJobIntent(jobID: attrs.jobID)) {
                                Text("已阅")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(bright)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(base.opacity(0.22), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    VStack(alignment: .trailing, spacing: 3) {
                        if !state.stepBadge.isEmpty {
                            Text(state.stepBadge)
                                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(bright)
                                .contentTransition(.numericText())
                        } else if !state.stageTag.isEmpty {
                            Text(state.stageTag)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(bright)
                        }
                        if isStale {
                            Button(intent: RefreshTownWidgetIntent()) {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "arrow.clockwise")
                                    Text("同步")
                                }
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(bright)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(base.opacity(0.22), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(timerInterval: state.started...Date.distantFuture, countsDown: false)
                                .monospacedDigit()
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(IslandTone.sub)
                        }
                    }
                }
            }

            SegmentedStepTrack(
                done: state.done ? (steps?.total ?? 1) : (steps?.done ?? 0),
                total: state.isVoice ? 0 : (steps?.total ?? 0),
                continuousProgress: state.effectiveProgress,
                activeFill: base,
                currentGlow: bright,
                trackFill: IslandTone.track,
                isRunning: !state.done && !state.isPaused,
                height: 5
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var subtitleText: String {
        if isStale && !state.done && !state.isVoice {
            return state.note.isEmpty ? "桌面端正在后台推进，点击右侧同步" : state.note
        }
        return state.displaySummary
    }
}

// MARK: - 灵动岛四态主配置（紧凑态 / 极简态 / 仪器托盘展开态 / 锁屏实况）

struct TownLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TownJobAttributes.self) { ctx in
            LockScreenLiveView(attrs: ctx.attributes, state: ctx.state, isStale: ctx.isStale)
                .activityBackgroundTint(IslandTone.lockTint)
                .widgetURL(URL(string: ctx.attributes.deepLink))
        } dynamicIsland: { ctx in
            let s = ctx.state
            let stale = ctx.isStale
            let jobID = ctx.attributes.jobID
            let base = s.baseColor(jobID: jobID)
            let bright = s.inkColor(jobID: jobID)
            let steps = s.parsedSteps

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5.5) {
                        IslandRingMark(jobID: jobID, state: s, isStale: stale, size: 17)
                        Text(s.isVoice ? "语音播报" : "\(ctx.attributes.worker) · \(ctx.attributes.kind)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(IslandTone.sub)
                            .lineLimit(1)
                        if !s.isVoice && !s.done && s.parallelCount > 1 {
                            Text("+\(s.parallelCount - 1) 并行")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(bright)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(base.opacity(0.22), in: Capsule())
                        }
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    IslandTelemetryTrailing(jobID: jobID, state: s, isStale: stale)
                        .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.attributes.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(IslandTone.ink)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8.5) {
                        if s.isVoice {
                            Text(s.displaySummary)
                                .font(.system(size: 12))
                                .foregroundStyle(IslandTone.body)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            SegmentedStepTrack(
                                done: 0,
                                total: 0,
                                continuousProgress: s.effectiveProgress,
                                activeFill: IslandTone.ink.opacity(0.85),
                                currentGlow: IslandTone.ink,
                                trackFill: IslandTone.track,
                                isRunning: !s.isPaused,
                                height: 4.5
                            )

                            HStack(spacing: 7) {
                                Button(intent: ToggleTownSpeechIntent()) {
                                    HStack(spacing: 4) {
                                        Image(systemName: s.isPaused ? "play.fill" : "pause.fill")
                                        Text(s.isPaused ? "继续" : "暂停")
                                    }
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 11.5)
                                    .padding(.vertical, 5.5)
                                    .background(IslandTone.ink, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button(intent: SkipTownSpeechIntent()) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "goforward.15")
                                        Text("+15s")
                                    }
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9.5)
                                    .padding(.vertical, 5.5)
                                    .background(IslandTone.pillBg, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button(intent: CycleSpeechRateIntent()) {
                                    Text(s.rateLabel.isEmpty ? "1x" : s.rateLabel)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5.5)
                                        .background(IslandTone.pillBg, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Spacer(minLength: 2)

                                if let url = URL(string: ctx.attributes.deepLink) {
                                    Link(destination: url) {
                                        Text("对话")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(IslandTone.sub)
                                    }
                                }

                                Button(intent: StopTownSpeechIntent()) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(IslandTone.sub)
                                        .frame(width: 24, height: 24)
                                        .background(Color.white.opacity(0.10), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        } else if s.done {
                            // 完成态黄金 5 分钟窗口：两行真实回复结论 + 看回复 / 听播报 / 已阅收岛 三键闭环
                            Text(s.displaySummary)
                                .font(.system(size: 12))
                                .foregroundStyle(IslandTone.body)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: 7) {
                                if let url = URL(string: ctx.attributes.deepLink) {
                                    Link(destination: url) {
                                        HStack(spacing: 3.5) {
                                            Text("看回复")
                                            Image(systemName: "arrow.up.right")
                                                .font(.system(size: 9.5, weight: .bold))
                                        }
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(bright)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(base.opacity(0.24), in: Capsule())
                                    }
                                }

                                if jobID.hasPrefix("agy:") {
                                    let sep = ctx.attributes.deepLink.contains("?") ? "&" : "?"
                                    if let speakURL = URL(string: "\(ctx.attributes.deepLink)\(sep)speak=1") {
                                        Link(destination: speakURL) {
                                            HStack(spacing: 3.5) {
                                                Image(systemName: "speaker.wave.2.fill")
                                                    .font(.system(size: 10))
                                                Text("听播报")
                                            }
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(IslandTone.ink)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(IslandTone.pillBg, in: Capsule())
                                        }
                                    }
                                }

                                Spacer(minLength: 4)

                                Button(intent: AcknowledgeLiveJobIntent(jobID: jobID)) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9.5, weight: .bold))
                                        Text("已阅")
                                    }
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(IslandTone.sub)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.09), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            // 运行态仪器托盘：实时工具动作 + 进对话/去拍板 + 离散光学步骤轨道
                            HStack(spacing: 8) {
                                Text(s.displaySummary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(IslandTone.body)
                                    .lineLimit(1)
                                Spacer(minLength: 4)

                                if stale {
                                    Button(intent: RefreshTownWidgetIntent()) {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(bright)
                                            .frame(width: 24, height: 24)
                                            .background(base.opacity(0.20), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }

                                if let url = URL(string: ctx.attributes.deepLink) {
                                    Link(destination: url) {
                                        HStack(spacing: 3) {
                                            Text(s.waitingConfirm ? "去拍板" : "进对话")
                                            Image(systemName: "arrow.up.right")
                                                .font(.system(size: 9, weight: .bold))
                                        }
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(bright)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4.5)
                                        .background(base.opacity(0.24), in: Capsule())
                                    }
                                }
                            }

                            SegmentedStepTrack(
                                done: steps?.done ?? 0,
                                total: steps?.total ?? 0,
                                continuousProgress: s.effectiveProgress,
                                activeFill: base,
                                currentGlow: bright,
                                trackFill: IslandTone.track,
                                isRunning: true,
                                height: 5
                            )
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(IslandTone.trayBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 2)
                }
            } compactLeading: {
                HStack(spacing: 3.5) {
                    IslandRingMark(jobID: jobID, state: s, isStale: stale, size: 17)
                    if !s.isVoice && !s.done && s.parallelCount > 1 {
                        Text("×\(s.parallelCount)")
                            .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(bright)
                    }
                }
            } compactTrailing: {
                if s.isVoice {
                    Text(s.isPaused ? "暂停" : (s.stepBadge.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces) ?? "朗读"))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(s.isPaused ? IslandTone.sub : IslandTone.ink)
                        .contentTransition(.numericText())
                } else if s.done {
                    Text(s.failed ? "异常" : (s.durationText.isEmpty ? "已交付" : s.durationText))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(bright)
                } else if s.waitingConfirm {
                    Text("等确认")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(bright)
                } else if !s.stepBadge.isEmpty {
                    HStack(spacing: 3.5) {
                        Circle().fill(bright).frame(width: 4.5, height: 4.5)
                        Text(s.stepBadge)
                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(bright)
                            .contentTransition(.numericText())
                    }
                } else if stale {
                    Text(s.stageTag.isEmpty ? "运行中" : String(s.stageTag.prefix(3)))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(bright)
                } else {
                    Text(timerInterval: s.started...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .frame(maxWidth: 42)
                        .foregroundStyle(bright)
                }
            } minimal: {
                IslandRingMark(jobID: jobID, state: s, isStale: stale, size: 17)
            }
            .widgetURL(URL(string: ctx.attributes.deepLink))
            .keylineTint(base.opacity(0.36))
        }
    }
}
