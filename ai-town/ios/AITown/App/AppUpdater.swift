import Observation
import SwiftUI
import UIKit

struct AppUpdateRelease: Equatable {
    var shortVersion: String
    var build: Int
    var versionLabel: String
    var subtitle: String
    var sizeMB: Double
    var updatedAt: String
    var manifestUrl: String
    var itmsUrl: String
    var force: Bool
    var notes: [String]

    init?(_ j: JSON) {
        let manifest = j["manifestUrl"].str.trimmingCharacters(in: .whitespacesAndNewlines)
        let itms = j["itmsUrl"].str.trimmingCharacters(in: .whitespacesAndNewlines)
        let sv = j["shortVersion"].str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sv.isEmpty, (!itms.isEmpty || !manifest.isEmpty) else { return nil }
        shortVersion = sv
        build = j["build"].int
        versionLabel = j["versionLabel"].str.isEmpty ? sv : j["versionLabel"].str
        subtitle = j["subtitle"].str
        sizeMB = j["sizeMB"].num
        updatedAt = j["updatedAt"].str
        manifestUrl = manifest
        if !itms.isEmpty {
            itmsUrl = itms
        } else {
            let enc = manifest.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? manifest
            itmsUrl = "itms-services://?action=download-manifest&url=\(enc)"
        }
        force = j["force"].bool
        notes = j["notes"].array.map(\.str).filter { !$0.isEmpty }
    }
}

@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater()

    var latest: AppUpdateRelease?
    var hasUpdate = false
    var showModal = false
    var checking = false
    var statusToast: String?
    var triggeredInstall = false

    static let manifestURLKey = "aitown.ota.manifestURL"

    static var configuredManifestURL: String {
        let env = (ProcessInfo.processInfo.environment["AITOWN_OTA_URL"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !env.isEmpty { return env }
        return (UserDefaults.standard.string(forKey: manifestURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var lastAutoCheckAt: Date = .distantPast
    private let snoozeBuildKey = "aitown.ota.snoozeBuild"
    private let snoozeAtKey = "aitown.ota.snoozeAt"

    var currentShortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
    }

    func checkIfNeeded(store: Store, minInterval: TimeInterval = 300) async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["AT_PREVIEW_UPDATE"] == "1" {
            injectPreviewRelease()
            return
        }
        #endif
        guard store.loggedIn, !store.demo else { return }
        // 未配置自定义 OTA Manifest URL 时静默关闭自更新检查，不发起任何网络请求
        guard !Self.configuredManifestURL.isEmpty else { return }
        guard Date().timeIntervalSince(lastAutoCheckAt) >= minInterval else { return }
        lastAutoCheckAt = Date()
        await performCheck(store: store, manual: false)
    }

    func checkManually(store: Store) async {
        await performCheck(store: store, manual: true)
    }

    private func performCheck(store: Store, manual: Bool) async {
        let targetURL = Self.configuredManifestURL
        guard !targetURL.isEmpty else {
            if manual {
                flash("未配置 OTA 更新地址，已静默关闭自更新")
            }
            return
        }
        guard !checking else { return }
        checking = true
        defer { checking = false }

        do {
            let j: JSON
            if targetURL.hasPrefix("https://") || targetURL.hasPrefix("http://") {
                if targetURL.lowercased().hasSuffix(".plist") {
                    let enc = targetURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? targetURL
                    j = .obj([
                        "shortVersion": .str(currentShortVersion),
                        "manifestUrl": .str(targetURL),
                        "itmsUrl": .str("itms-services://?action=download-manifest&url=\(enc)")
                    ])
                } else if let u = URL(string: targetURL) {
                    let (data, _) = try await URLSession.shared.data(from: u)
                    j = JSON.parse(data)
                } else {
                    throw BackendError.other("OTA 地址格式无效")
                }
            } else {
                j = try await store.backend.get(targetURL)
            }
            guard let rel = AppUpdateRelease(j) else {
                if manual { flash("当前已是最新版本 v\(currentShortVersion)") }
                return
            }
            latest = rel
            let newer = isNewer(remoteVersion: rel.shortVersion, remoteBuild: rel.build)
            hasUpdate = newer
            if newer {
                if manual || rel.force || !isSnoozed(rel) {
                    triggeredInstall = false
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        showModal = true
                    }
                }
            } else if manual {
                flash("当前已是最新版本 v\(currentShortVersion)")
            }
        } catch {
            if manual {
                flash("检查更新失败：\(error.localizedDescription)")
            }
        }
    }

    func dismissForLater() {
        if let rel = latest, !rel.force {
            UserDefaults.standard.set(rel.build > 0 ? "\(rel.build)" : rel.shortVersion, forKey: snoozeBuildKey)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: snoozeAtKey)
        }
        withAnimation(.easeOut(duration: 0.2)) {
            showModal = false
        }
    }

    func startInstall() {
        guard let rel = latest, let u = URL(string: rel.itmsUrl) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        triggeredInstall = true
        UIApplication.shared.open(u)
    }

    private func isSnoozed(_ rel: AppUpdateRelease) -> Bool {
        let tag = rel.build > 0 ? "\(rel.build)" : rel.shortVersion
        guard UserDefaults.standard.string(forKey: snoozeBuildKey) == tag else { return false }
        let ts = UserDefaults.standard.double(forKey: snoozeAtKey)
        return Date().timeIntervalSince1970 - ts < 12 * 3600
    }

    private func isNewer(remoteVersion: String, remoteBuild: Int) -> Bool {
        if remoteBuild > 0 && currentBuild > 0 && remoteBuild != currentBuild {
            return remoteBuild > currentBuild
        }
        let rParts = remoteVersion.split(separator: ".").compactMap { Int($0) }
        let lParts = currentShortVersion.split(separator: ".").compactMap { Int($0) }
        let n = max(rParts.count, lParts.count)
        for i in 0..<n {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private func flash(_ msg: String) {
        statusToast = msg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.statusToast == msg { self.statusToast = nil }
        }
    }

    private func injectPreviewRelease() {
        let mock = JSON.obj([
            "shortVersion": .str("3.25"),
            "build": .num(202612221),
            "versionLabel": .str("3.25 应用内更新与横屏审片版"),
            "subtitle": .str("应用内自定义 OTA 更新与原生横屏成片审片"),
            "sizeMB": .num(4.6),
            "updatedAt": .str("2026-12-22 12:00"),
            "manifestUrl": .str("https://example.invalid/ota/manifest.plist"),
            "notes": .arr([
                .str("支持配置自定义 OTA Manifest 地址一键无线覆盖更新"),
                .str("支持原生横屏成片审片播放器、帧级时间码批注与参考附件"),
                .str("内置本地多机算力看板与实时 Token 消耗汇总")
            ])
        ])
        if let rel = AppUpdateRelease(mock) {
            latest = rel
            hasUpdate = true
            triggeredInstall = false
            showModal = true
        }
    }
}

struct InAppUpdateOverlay: View {
    @Bindable var updater = AppUpdater.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if updater.showModal, let rel = updater.latest {
            ZStack {
                Color.black.opacity(colorScheme == .dark ? 0.66 : 0.42)
                    .ignoresSafeArea()
                    .onTapGesture {
                        if !rel.force { updater.dismissForLater() }
                    }

                card(rel)
                    .padding(.horizontal, 26)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
            .zIndex(1200)
            .accessibilityIdentifier("inapp-update-modal")
        }
    }

    private func card(_ rel: AppUpdateRelease) -> some View {
        let stops = BubbleTheme.current.viewportStops(for: .dark)
        let cardShape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                AppMark(size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("发现新版本")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                        Text("v\(rel.shortVersion)")
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(stops[0].opacity(0.45), in: Capsule())
                    }
                    let metaParts = [
                        rel.sizeMB > 0 ? String(format: "%.1f MB", rel.sizeMB) : nil,
                        rel.updatedAt.isEmpty ? nil : rel.updatedAt
                    ].compactMap { $0 }
                    if !metaParts.isEmpty {
                        Text(metaParts.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                Spacer(minLength: 0)
            }

            if !rel.subtitle.isEmpty {
                Text(rel.subtitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
            }

            if !rel.notes.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(rel.notes.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 9) {
                                Circle()
                                    .fill(stops[0])
                                    .frame(width: 5.5, height: 5.5)
                                    .padding(.top, 6.5)
                                Text(line)
                                    .font(.system(size: 14))
                                    .lineSpacing(3)
                                    .foregroundStyle(Color.white.opacity(0.82))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .frame(maxHeight: 190)
            }

            if updater.triggeredInstall {
                Text("已调起 iOS 系统安装弹窗，点击系统提示的「安装」后返回桌面即可自动完成覆盖更新。")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button {
                    updater.startInstall()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text(updater.triggeredInstall ? "重新调起安装" : "立即更新")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background {
                        Capsule()
                            .fill(LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 0.75
                                    )
                            }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("inapp-update-install")

                if !rel.force {
                    Button {
                        updater.dismissForLater()
                    } label: {
                        Text("稍后再说")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.56))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("inapp-update-later")
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 360)
        .background {
            cardShape
                .fill(Color(red: 0.086, green: 0.090, blue: 0.106))
                .overlay(alignment: .top) {
                    RadialGradient(
                        colors: [stops[0].opacity(0.26), .clear],
                        center: .top,
                        startRadius: 4,
                        endRadius: 210
                    )
                    .clipShape(cardShape)
                }
                .overlay {
                    cardShape
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                }
                .shadow(color: .black.opacity(0.55), radius: 32, y: 16)
        }
    }
}
