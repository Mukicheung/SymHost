import SwiftUI
import UIKit

enum BubbleTheme: String, CaseIterable, Identifiable {
    case sapphire = "sapphire" // 默认：档位 1 · 皇家深海宝蓝
    case abyssal = "abyssal"   // 可选：档位 2 · 幽邃暗夜普鲁士蓝

    static let storageKey = "aitown.bubbleTheme"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sapphire: return "皇家深海宝蓝"
        case .abyssal: return "幽邃暗夜普鲁士蓝"
        }
    }

    var subtitle: String {
        switch self {
        case .sapphire: return "默认 · 清透深宝蓝视口光场"
        case .abyssal: return "沉静 · 丝绒暗夜普鲁士蓝光场"
        }
    }

    static var current: BubbleTheme {
        #if DEBUG
        if let envVal = ProcessInfo.processInfo.environment["AT_BLUE_VARIANT"],
           let parsed = BubbleTheme(rawValue: envVal) {
            return parsed
        }
        #endif
        if let raw = UserDefaults.standard.string(forKey: storageKey),
           let parsed = BubbleTheme(rawValue: raw) {
            return parsed
        }
        return .sapphire
    }

    func freshUIColor(dark: Bool) -> UIColor {
        switch self {
        case .sapphire:
            return dark
                ? UIColor(red: 0.122, green: 0.369, blue: 0.769, alpha: 1) // #1F5EC4
                : UIColor(red: 0.075, green: 0.314, blue: 0.722, alpha: 1) // #1350B8
        case .abyssal:
            return dark
                ? UIColor(red: 0.110, green: 0.314, blue: 0.639, alpha: 1) // #1C50A3
                : UIColor(red: 0.078, green: 0.275, blue: 0.588, alpha: 1) // #144696
        }
    }

    func viewportStops(for scheme: ColorScheme) -> [Color] {
        if scheme == .light {
            switch self {
            case .sapphire:
                return [
                    Color(red: 0.133, green: 0.396, blue: 0.808), // #2265CE
                    Color(red: 0.075, green: 0.302, blue: 0.698), // #134DB2
                    Color(red: 0.043, green: 0.208, blue: 0.518), // #0B3584
                ]
            case .abyssal:
                return [
                    Color(red: 0.125, green: 0.353, blue: 0.725), // #205AB9
                    Color(red: 0.078, green: 0.259, blue: 0.576), // #144293
                    Color(red: 0.047, green: 0.173, blue: 0.416), // #0C2C6A
                ]
            }
        }

        switch self {
        case .sapphire:
            // 档位 1（默认）：皇家深海宝蓝（顶 #1F5EC4 -> 中 #134191 -> 底 #0B285E）
            return [
                Color(red: 0.122, green: 0.369, blue: 0.769),
                Color(red: 0.075, green: 0.255, blue: 0.569),
                Color(red: 0.043, green: 0.157, blue: 0.369),
            ]
        case .abyssal:
            // 档位 2（设置可选）：幽邃暗夜普鲁士蓝（顶 #1C50A3 -> 中 #123676 -> 底 #0A2049）
            return [
                Color(red: 0.110, green: 0.314, blue: 0.639),
                Color(red: 0.071, green: 0.212, blue: 0.463),
                Color(red: 0.039, green: 0.125, blue: 0.286),
            ]
        }
    }
}
enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "system"
    case dark = "dark"
    case light = "light"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "深色"
        case .light: return "浅色"
        }
    }

    var colorScheme: ColorScheme? {
        #if DEBUG
        if let forced = ProcessInfo.processInfo.environment["AT_APPEARANCE"] {
            if forced == "light" { return .light }
            if forced == "dark" { return .dark }
        }
        #endif
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension Tone {
    var color: Color {
        switch self {
        case .wait: return T.amber
        case .bad: return T.coral
        case .work: return T.accent
        case .calm: return T.sub
        case .off: return T.faint
        }
    }
}

enum T {
    /// 纯正苹果系统分组列表底色：深色为纯净 OLED #000000，浅色为 #F2F2F7
    static let bg = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark ? .black : .systemGroupedBackground
    })

    /// 对话流专属画布底色：深色 #000000，浅色纯白 #FFFFFF（与原生 Apple Messages 完全一致，凸显 #E9E9EB 灰气泡与液态玻璃）
    static let chatBg = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark ? .black : .white
    })

    /// 顶栏返回胶囊内的未读计数底色与字色
    static let navBadgeBg = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark ? .white : UIColor(white: 0.08, alpha: 0.10)
    })
    static let navBadgeInk = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark ? .black : UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    })

    /// 零描边悬浮卡片色：深色 #1C1C1E，浅色 #FFFFFF
    static let card = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1) : .white
    })

    /// 次级填充色
    static let elevated = Color(UIColor.tertiarySystemFill)
    static let tabBg = Color.clear
    static let hairline = Color(UIColor.separator).opacity(0.32)

    /// 单色克制交互强调色（深色纯白银、浅色深炭墨，彻底杜绝蓝绿紫橙混战）
    static let accent = Color(UIColor.label)

    /// 发件主强调色（默认档位 1 · 皇家深海宝蓝，可在设置中实时切换档位 2 · 幽邃暗夜普鲁士蓝）
    static var fresh: Color {
        let active = BubbleTheme.current
        return Color(UIColor { tc in
            active.freshUIColor(dark: tc.userInterfaceStyle == .dark)
        })
    }

    static func outgoingViewportStops(for scheme: ColorScheme, theme: BubbleTheme = .current) -> [Color] {
        theme.viewportStops(for: scheme)
    }

    /// 次要状态中性银灰（取代刺眼橙黄）
    static let amber = Color(UIColor.secondaryLabel)

    /// 低饱和冰川灰蓝（仅用于收件气泡内超链接下划线）
    static let ocean = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.45, green: 0.68, blue: 0.95, alpha: 1)
            : UIColor(red: 0.04, green: 0.40, blue: 0.80, alpha: 1)
    })

    /// 低饱和警示红（仅用于停止生成与删除操作）
    static let coral = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.92, green: 0.36, blue: 0.35, alpha: 1)
            : UIColor(red: 0.86, green: 0.24, blue: 0.23, alpha: 1)
    })

    /// 克制苹果原生语义完成绿（仅用于「已完成」明确状态标识，非主色调）
    static let doneGreen = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.188, green: 0.820, blue: 0.345, alpha: 1) // #30D158 (黑底对比度 > 9:1)
            : UIColor(red: 0.125, green: 0.502, blue: 0.220, alpha: 1) // #208038 (白底对比度 > 5:1)
    })

    /// 高可读运行态前景蓝（严禁拿暗底色 T.fresh #1F5EC4 在黑底上写字；深色用高明度亮冰蓝 #70B5FF 对比度 8.6:1，浅色用深宝蓝 #0E4FB5 对比度 7.8:1）
    static let runningInk = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.439, green: 0.710, blue: 1.000, alpha: 1) // #70B5FF
            : UIColor(red: 0.055, green: 0.310, blue: 0.710, alpha: 1) // #0E4FB5
    })

    /// 正在运行会话的实时动作摘要字色（深色亮银白 11.5:1，浅色深炭灰 11:1，不做大面积彩色字污染）
    static let activeBodyInk = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(white: 0.86, alpha: 1)
            : UIColor(white: 0.20, alpha: 1)
    })

    /// 发件气泡主色与收件暗岩灰气泡（实测深色 #232326 / 浅色 #E9E9EB）
    static var userBubble: Color { fresh }
    static let incomingBubble = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.137, blue: 0.149, alpha: 1) // #232326
            : UIColor(red: 0.914, green: 0.914, blue: 0.922, alpha: 1) // #E9E9EB
    })

    static let fill = Color(.tertiarySystemFill)
    static let line = Color(.separator)
    static let ink = Color.primary
    static let inkInverse = Color(UIColor.systemBackground)
    static let sub = Color.secondary
    static let faint = Color(.tertiaryLabel)
    static let radius: CGFloat = 18
    static let pad: CGFloat = 16

    static var series: [Color] {
        [
            Color.primary,
            fresh,
            Color(.systemGray),
            Color(.systemGray2),
            Color(.systemGray3),
        ]
    }

    /// 原生 iOS 26 全屏视口坐标锁定发件气泡背景（监听 AppStorage 实时响应设置页双档蓝色切换，支持顶部微弱丝绒内高光）
    struct OutgoingViewportBubbleFill<S: InsettableShape>: View {
        let shape: S
        @Environment(\.colorScheme) private var colorScheme
        @AppStorage(BubbleTheme.storageKey) private var storedThemeRaw: String = BubbleTheme.sapphire.rawValue

        private var activeTheme: BubbleTheme {
            #if DEBUG
            if let envVal = ProcessInfo.processInfo.environment["AT_BLUE_VARIANT"],
               let parsed = BubbleTheme(rawValue: envVal) {
                return parsed
            }
            #endif
            return BubbleTheme(rawValue: storedThemeRaw) ?? .sapphire
        }

        private var activeScreenHeight: CGFloat {
            for scene in UIApplication.shared.connectedScenes {
                if let ws = scene as? UIWindowScene {
                    return max(600, ws.screen.bounds.height)
                }
            }
            return 874
        }

        var body: some View {
            GeometryReader { geo in
                let globalMinY = geo.frame(in: .global).minY
                let vpTop: CGFloat = 84
                let vpSpan: CGFloat = max(320, activeScreenHeight - 156)
                let h = max(1, geo.size.height)
                let startY = (vpTop - globalMinY) / h
                let endY = (vpTop + vpSpan - globalMinY) / h

                shape
                    .fill(
                        LinearGradient(
                            colors: activeTheme.viewportStops(for: colorScheme),
                            startPoint: UnitPoint(x: 0.5, y: startY),
                            endPoint: UnitPoint(x: 0.5, y: endY)
                        )
                    )
                    .overlay {
                        if colorScheme == .dark {
                            shape
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.14),
                                            Color.white.opacity(0.04),
                                            Color.clear,
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.65
                                )
                        }
                    }
            }
        }
    }

    /// 原厂 iOS 26 信息同款低饱和烟熏石板钛灰渐变头像（彻底告别五颜六色彩虹圆圈）
    static func avatarGradient(for _: String) -> LinearGradient {
        let top = Color(UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.322, green: 0.314, blue: 0.376, alpha: 1) // #525060
                : UIColor(red: 0.588, green: 0.596, blue: 0.643, alpha: 1) // #9698A4
        })
        let bottom = Color(UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.220, green: 0.212, blue: 0.271, alpha: 1) // #383645
                : UIColor(red: 0.455, green: 0.463, blue: 0.514, alpha: 1) // #747683
        })
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    static func avatarMonogram(for title: String) -> String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for ch in clean {
            if ch.isLetter || ch.isNumber || ("\u{4E00}"..."\u{9FA5}").contains(ch) {
                return String(ch).uppercased()
            }
        }
        return "AI"
    }
}

extension Font {
    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = T.pad
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// 卡片里一组行，行间有细分隔线
struct CardList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

struct Divider2: View {
    var inset: CGFloat = T.pad
    var body: some View {
        Rectangle().fill(T.line).frame(height: 0.5).padding(.leading, inset)
    }
}

struct SectionTitle: View {
    var title: String
    var tone: Tone? = nil
    var count: Int? = nil
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.title3.weight(.semibold))
            if let count {
                Text("\(count)").font(.num(17, .semibold)).foregroundStyle(tone?.color ?? T.sub)
            }
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline).foregroundStyle(T.sub)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }
}

struct Dot: View {
    var tone: Tone
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(tone.color).frame(width: size, height: size)
    }
}

/// 细进度条。普通时是灰黑色，到了阈值才变红
struct Meter: View {
    var value: Double
    var bad: Double = 101
    var tone: Tone? = nil
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(T.fill)
                if value > 0 {
                    Capsule().fill(fillColor).frame(width: max(height, g.size.width * min(1, max(0, value / 100))))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
    var fillColor: Color {
        if let tone { return tone.color }
        return value >= bad ? T.coral : T.accent
    }
}

struct Tag: View {
    var text: String
    var tone: Tone = .calm
    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .foregroundStyle(tone == .calm || tone == .off ? T.sub : tone.color)
            .background((tone == .calm || tone == .off ? Color(.tertiarySystemFill) : tone.color.opacity(0.13)), in: Capsule())
    }
}

/// 一行：图标/点 + 标题 + 副标题 + 右侧值 + 箭头
struct Row<Leading: View>: View {
    var title: String
    var subtitle: String = ""
    var value: String = ""
    var chevron: Bool = true
    var lines: Int = 1
    @ViewBuilder var leading: Leading

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(T.ink).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(T.sub).lineLimit(lines)
                }
            }
            Spacer(minLength: 8)
            if !value.isEmpty {
                Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(T.sub).lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(T.faint)
            }
        }
        .padding(.horizontal, T.pad)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

extension Row where Leading == EmptyView {
    init(title: String, subtitle: String = "", value: String = "", chevron: Bool = true, lines: Int = 1) {
        self.init(title: title, subtitle: subtitle, value: value, chevron: chevron, lines: lines) { EmptyView() }
    }
}

struct SymbolBox: View {
    var name: String
    var tone: Tone? = nil
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tone?.color ?? T.ink)
            .frame(width: 30, height: 30)
            .background((tone?.color.opacity(0.13)) ?? Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct EmptyState: View {
    var symbol: String
    var title: String
    var detail: String = ""
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 30, weight: .regular)).foregroundStyle(T.faint)
            Text(title).font(.headline)
            if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(T.sub).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

/// 大数字 + 单位 + 说明
struct BigNumber: View {
    var value: String
    var unit: String = ""
    var caption: String = ""
    var size: CGFloat = 34
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.num(size)).foregroundStyle(T.ink)
                if !unit.isEmpty { Text(unit).font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(T.sub) }
            }
            if !caption.isEmpty { Text(caption).font(.footnote).foregroundStyle(T.sub) }
        }
    }
}

struct Page<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(.horizontal, K.side)
                .padding(.bottom, 28)
        }
        .background(T.bg.ignoresSafeArea())
    }
}

/// 段落文字卡（诊断、说明）
struct TextBlock: View {
    var title: String
    var text: String
    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(T.sub)
                Text(text).font(.body).foregroundStyle(T.ink).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct KV: View {
    var k: String
    var v: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).foregroundStyle(T.sub)
            Spacer(minLength: 16)
            Text(v).multilineTextAlignment(.trailing).foregroundStyle(T.ink)
        }
        .font(.subheadline)
        .padding(.horizontal, T.pad)
        .padding(.vertical, 11)
    }
}

// MARK: - 全局零液态玻璃平直哑光二级顶栏 + 全屏跟手侧滑返回 + 平直分段切换条

struct GlobalPopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        VC()
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    private final class VC: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let nav = navigationController else { return }
            nav.interactivePopGestureRecognizer?.delegate = nil
            nav.interactivePopGestureRecognizer?.isEnabled = true
            if #available(iOS 26.0, *) {
                nav.interactiveContentPopGestureRecognizer?.isEnabled = true
            }
        }
    }
}

struct MatteSubHeader<Trailing: View>: View {
    var title: String
    var isSheet: Bool = false
    var onClose: (() -> Void)? = nil
    @ViewBuilder var trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if let onClose { onClose() } else { dismiss() }
                } label: {
                    if isSheet {
                        Image(systemName: "xmark")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(T.sub)
                            .frame(width: 28, height: 28)
                            .background(T.elevated, in: Circle())
                    } else {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(T.ink)
                            .frame(width: 34, height: 34, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(isSheet ? "sheet-close" : "nav-back")

                Spacer(minLength: 4)

                Text(title)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(T.ink)
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    trailing
                }
                .frame(minWidth: 34, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(T.bg)

            Rectangle()
                .fill(T.hairline)
                .frame(height: 0.5)

            if !isSheet {
                GlobalPopGestureEnabler()
                    .frame(width: 0, height: 0)
            }
        }
    }
}

extension MatteSubHeader where Trailing == EmptyView {
    init(title: String, isSheet: Bool = false, onClose: (() -> Void)? = nil) {
        self.init(title: title, isSheet: isSheet, onClose: onClose) { EmptyView() }
    }
}

struct MatteSegmentedBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    var label: (Item) -> String

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(items, id: \.self) { item in
                Text(label(item)).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }
}
