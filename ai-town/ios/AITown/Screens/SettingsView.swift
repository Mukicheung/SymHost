import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("aitown.appearance") private var appearanceRaw: String = AppAppearance.system.rawValue
    @AppStorage(BubbleTheme.storageKey) private var bubbleThemeRaw: String = BubbleTheme.sapphire.rawValue
    @AppStorage(AgyTtsVoicePreset.storageKey) private var ttsVoiceRaw: String = "default-female"
    @AppStorage(AgyTtsVoicePreset.rateKey) private var ttsRateRaw: Double = 1.0
    @AppStorage(AgyTtsVoicePreset.autoPlayKey) private var ttsAutoPlay: Bool = false
    @AppStorage("lanServer") private var lanServerURL: String = ""
    @AppStorage(FFAPI.customBaseKey) private var reviewBaseURL: String = ""
    @AppStorage(AppUpdater.manifestURLKey) private var otaManifestURL: String = ""
    @Bindable private var speechPlayer = AgySpeechPlayer.shared
    @Bindable private var updater = AppUpdater.shared
    @State private var me: JSON = .null
    @State private var notify = false
    @State private var notifyLoaded = false
    @State private var confirmLogout = false
    @State private var share: ShareCard?

    private var activeBubbleTheme: BubbleTheme {
        BubbleTheme(rawValue: bubbleThemeRaw) ?? .sapphire
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppMark(size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("AI 小镇").font(.headline)
                        Text(store.demo ? "演示模式" : "已登录 · " + (me["device"].string ?? UIDevice.current.name))
                            .font(.subheadline).foregroundStyle(T.sub)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("外观主题") {
                MatteSegmentedBar(
                    items: AppAppearance.allCases,
                    selection: Binding(
                        get: { AppAppearance(rawValue: appearanceRaw) ?? .system },
                        set: { appearanceRaw = $0.rawValue }
                    )
                ) { $0.label }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(BubbleTheme.allCases) { item in
                    let selected = activeBubbleTheme == item
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            bubbleThemeRaw = item.rawValue
                        }
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: item.viewportStops(for: colorScheme),
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.08), lineWidth: 0.65)
                                }
                                .frame(width: 28, height: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body)
                                    .foregroundStyle(T.ink)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(T.sub)
                            }

                            Spacer()

                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(T.ink)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bubble-theme-\(item.rawValue)")
                }

                HStack {
                    Spacer(minLength: 48)
                    Text("明早 09:25 准时推送日报")
                        .font(.system(size: 15.5))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background {
                            let previewShape = UnevenRoundedRectangle(
                                topLeadingRadius: 19,
                                bottomLeadingRadius: 19,
                                bottomTrailingRadius: 5,
                                topTrailingRadius: 19,
                                style: .continuous
                            )
                            previewShape
                                .fill(
                                    LinearGradient(
                                        colors: activeBubbleTheme.viewportStops(for: colorScheme),
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay {
                                    if colorScheme == .dark {
                                        previewShape.strokeBorder(
                                            LinearGradient(
                                                colors: [Color.white.opacity(0.14), Color.clear],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 0.65
                                        )
                                    }
                                }
                        }
                }
                .padding(.vertical, 4)
            } header: {
                Text("消息气泡配色")
            }
            Section {
                Toggle("新回复自动语音播放", isOn: $ttsAutoPlay)
                    .tint(T.fresh)
                    .accessibilityIdentifier("settings-tts-autoplay")

                VStack(alignment: .leading, spacing: 8) {
                    Text("默认语速")
                        .font(.subheadline)
                        .foregroundStyle(T.sub)
                    MatteSegmentedBar(
                        items: AgyTtsRateOption.allCases,
                        selection: Binding(
                            get: { AgyTtsRateOption.nearest(ttsRateRaw) },
                            set: { opt in
                                ttsRateRaw = opt.rawValue
                                speechPlayer.setRate(opt.rawValue)
                            }
                        )
                    ) { $0.label }
                }
                .padding(.vertical, 4)

                ForEach(AgyTtsVoicePreset.builtin) { voice in
                    let isSelected = ttsVoiceRaw == voice.id
                    let previewId = "settings_preview_\(voice.id)"
                    let isPreviewing = speechPlayer.activeMessageId == previewId && speechPlayer.isPlayingOrLoading
                    HStack(spacing: 12) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            ttsVoiceRaw = voice.id
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "waveform.circle.fill" : "waveform")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isSelected ? T.ink : T.sub)
                                    .frame(width: 28, height: 28)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(voice.title)
                                            .font(.body)
                                            .foregroundStyle(T.ink)
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(T.ink)
                                        }
                                    }
                                    Text(voice.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(T.sub)
                                }
                                Spacer(minLength: 6)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tts-voice-\(voice.id)")

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            ttsVoiceRaw = voice.id
                            speechPlayer.toggle(
                                messageId: previewId,
                                text: "你好，我是\(voice.title)，以后的长文本回复都可以直接点一下听我播报。",
                                title: "音色试听 · \(voice.title)",
                                convId: nil,
                                store: store,
                                voiceOverride: voice
                            )
                        } label: {
                            HStack(spacing: 4) {
                                if isPreviewing {
                                    Image(systemName: "pause.fill")
                                        .font(.system(size: 9.5, weight: .bold))
                                    Text("停止")
                                        .font(.caption.weight(.semibold))
                                } else {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 9.5, weight: .bold))
                                    Text("试听")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .foregroundStyle(T.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tts-preview-\(voice.id)")
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("语音播报")
            } footer: {
                Text("本地语音合成引擎（支持 macOS 原生语音与可选 TTS 网关），自动略过代码块与冗长文件路径，支持锁屏与车载蓝牙后台连播。")
            }
            Section {
                KVRow(k: "现在走", v: store.routeName)
                    .accessibilityIdentifier("settings-route")
                if !store.demo {
                    KVRow(k: "主网关地址", v: URL(string: store.serverAddress)?.host ?? store.serverAddress)
                    HStack {
                        Text("局域网地址")
                        Spacer()
                        TextField("可选（如 192.168.1.20:8886）", text: $lanServerURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(T.sub)
                    }
                    HStack {
                        Text("审片台地址")
                        Spacer()
                        TextField("可选（默认跟随当前网关）", text: $reviewBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(T.sub)
                    }
                    if let exp = me["expires_at"].date { KVRow(k: "登录有效到", v: Fmt.md(exp)) }
                }
            } header: { Text("连接") } footer: {
                Text("局域网地址可达时优先走本地直连，出门自动走主网关。登录凭证仅保存在本机钥匙串中。")
            }
            Section {
                Toggle("活干完通知我", isOn: $notify)
                    .tint(T.fresh)
                    .onChange(of: notify) { _, on in
                        // 只在他自己拨开关时问系统权限，进页面读初值不算
                        guard notifyLoaded else { notifyLoaded = true; return }
                        if on && ProcessInfo.processInfo.environment["AT_NO_NOTIFY_PROMPT"] != "1" { Notifier.ask() }
                        Notifier.enabled = on
                    }
                    .accessibilityIdentifier("settings-notify")
            } header: { Text("通知") } footer: {
                Text("只通知从这台手机派出去的活：做完、出错、等你点头。")
            }
            Section("分享") {
                Button { share = .daily } label: { Label("今天的日报图", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("settings-share-daily")
            }
            Section {
                if store.demo {
                    Button("退出演示，去登录") { Task { await store.logout() } }
                        .accessibilityIdentifier("settings-exit-demo")
                } else {
                    Button("退出登录", role: .destructive) { confirmLogout = true }
                        .accessibilityIdentifier("settings-logout")
                }
            }
            Section {
                KVRow(k: "当前版本", v: version)
                HStack {
                    Text("OTA 更新源")
                    Spacer()
                    TextField("可选（留空则关闭自更新）", text: $otaManifestURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(T.sub)
                        .accessibilityIdentifier("settings-ota-url")
                }
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await updater.checkManually(store: store) }
                } label: {
                    HStack(spacing: 8) {
                        Text("检查更新")
                            .foregroundStyle(T.ink)
                        Spacer()
                        if updater.checking {
                            ProgressView().controlSize(.small)
                        } else if updater.hasUpdate, let rel = updater.latest {
                            Text("新版本 v\(rel.shortVersion)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(BubbleTheme.current.viewportStops(for: .dark)[0], in: Capsule())
                        } else if let toast = updater.statusToast {
                            Text(toast)
                                .font(.caption)
                                .foregroundStyle(T.sub)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(T.faint)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(updater.checking || store.demo)
                .accessibilityIdentifier("settings-check-update")
            } header: {
                Text("版本与更新")
            } footer: {
                Text("配置自定义 OTA Manifest URL 后可自动检测并一键无线覆盖更新；留空时静默关闭自更新检查。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $share) { SharePreview(card: $0) }
        .confirmationDialog("退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { Task { await store.logout() } }
        } message: { Text("这台手机的登录凭证会作废，下次要重新输密码。") }
        .task {
            if Notifier.enabled { notify = true } else { notifyLoaded = true }
            if !store.demo, let j = try? await store.backend.get(API.me) { me = j }
        }
    }

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v)（\(b)）"
    }
}

struct KVRow: View {
    var k: String
    var v: String
    var body: some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(T.sub).multilineTextAlignment(.trailing)
        }
    }
}
