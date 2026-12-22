import SwiftUI
import UIKit

// MARK: 刷片时模拟平台界面（11-23 老板：四周都有按钮，要能一键切成抖音、小红书看片子哪里被挡住）
// 位置照老板 iPhone 18 Pro 的抖音推荐页、小红书视频页截图量的（402×874pt）。

enum FeedSkin: String, CaseIterable {
    case review, douyin, xhs
    var name: String { ["review": "原生", "douyin": "抖音", "xhs": "小红书"][rawValue]! }
    var next: FeedSkin { self == .review ? .douyin : (self == .douyin ? .xhs : .review) }
    /// 底栏高度（视频区不含它）
    func bar(_ bottomInset: CGFloat) -> CGFloat {
        switch self {
        case .review: return 0
        case .douyin: return 51 + bottomInset   // 截图：视频到 789，屏高 874
        case .xhs: return 40 + bottomInset      // 截图：视频到 800
        }
    }
}

@MainActor
enum Screen {
    static var insets: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow?.safeAreaInsets
            ?? UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
    }
}

/// 细进度条，能拖
struct ScrubLine: View {
    var clip: ClipPlayer
    var color: Color = .white
    var body: some View {
        GeometryReader { g in
            let d = max(clip.duration, 0.1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: clip.scrubbing ? 5 : 2)
                Capsule().fill(color.opacity(0.9)).frame(width: g.size.width * min(1, clip.time / d), height: clip.scrubbing ? 5 : 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)   // 按下去不跳，拖多少挪多少
                .onChanged { x in clip.beginScrub(); clip.scrub(x.translation.width, width: g.size.width) }
                .onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { clip.endScrub() } })
        }
        .frame(height: 20)
    }
}

// MARK: 抖音推荐页

struct DouyinChrome: View {
    var title: String
    var clip: ClipPlayer
    var videoBottom: CGFloat
    var onComment: () -> Void
    var onShare: () -> Void = {}

    private let tabs = ["播", "精选", "团购", "商城", "同城", "关注", "推荐"]

    var body: some View {
        let top = Screen.insets.top
        ZStack(alignment: .topLeading) {
            // 顶部频道栏（截图量的：菜单中心 x27，频道从 x52 排到 x341，搜索中心 x374）
            HStack(spacing: 0) {
                Image(systemName: "line.3.horizontal").font(.system(size: 21, weight: .regular)).frame(width: 30)
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    ForEach(tabs, id: \.self) { t in
                        Text(t).font(.system(size: 16, weight: t == "推荐" ? .bold : .medium))
                            .foregroundStyle(.white.opacity(t == "推荐" ? 1 : 0.72))
                            .overlay(alignment: .topTrailing) { if t == "关注" { Circle().fill(Color(red: 1, green: 0.17, blue: 0.33)).frame(width: 7, height: 7).offset(x: 5, y: -2) } }
                            .overlay(alignment: .bottom) { if t == "推荐" { Capsule().fill(.white).frame(width: 24, height: 2.5).offset(y: 9) } }
                    }
                }
                .lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .medium)).frame(width: 30)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(width: Screen.width, height: 44)
            .offset(y: top)
            .shadow(color: .black.opacity(0.25), radius: 3)

            // 右边一列：头像、赞、评论、收藏、分享、唱片
            rightColumn.position(x: Screen.width - 30, y: videoBottom - 249)

            // 左下：作者、文案、相关搜索
            VStack(alignment: .leading, spacing: 6) {
                Text("@AITownCreator").font(.system(size: 17, weight: .bold))
                Text(title).font(.system(size: 15)).lineLimit(2).frame(maxWidth: Screen.width - 110, alignment: .leading)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.3), radius: 3)
            .padding(.leading, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(y: videoBottom - 132)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                Text("相关搜索").font(.system(size: 14, weight: .semibold))
                Text("·").font(.system(size: 14))
                Text(title).font(.system(size: 14)).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(width: Screen.width, height: 30)
            .background(.white.opacity(0.1))
            .offset(y: videoBottom - 33)

            ScrubLine(clip: clip).padding(.horizontal, 10).frame(width: Screen.width).offset(y: videoBottom - 11)

            // 底部标签栏
            HStack(spacing: 0) {
                HStack(spacing: 3) { Text("首页").font(.system(size: 18, weight: .semibold)); Image(systemName: "arrow.left.arrow.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(90)) }
                    .frame(maxWidth: .infinity)
                Circle().fill(Color(.systemGray3)).frame(width: 27, height: 27)
                    .overlay(Image(systemName: "person.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.8)))
                    .overlay(alignment: .topTrailing) { badge("8").offset(x: 10, y: -6) }
                    .frame(maxWidth: .infinity)
                RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(.white, lineWidth: 2.2).frame(width: 36, height: 27)
                    .overlay(Image(systemName: "plus").font(.system(size: 15, weight: .bold)))
                    .frame(maxWidth: .infinity)
                Text("消息").font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                    .overlay(alignment: .topTrailing) { badge("2").offset(x: 12, y: -8) }
                    .frame(maxWidth: .infinity)
                Text("我").font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(0.62)).frame(maxWidth: .infinity)
            }
            .foregroundStyle(.white)
            .frame(width: Screen.width, height: 51)
            .background(Color.black)
            .offset(y: videoBottom)
        }
        .frame(width: Screen.width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var rightColumn: some View {
        VStack(spacing: 0) {
            Circle().fill(Color(.systemGray2)).frame(width: 46, height: 46)
                .overlay(Image(systemName: "person.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.85)))
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .overlay(alignment: .bottom) {
                    Circle().fill(Color(red: 1, green: 0.17, blue: 0.33)).frame(width: 22, height: 22)
                        .overlay(Image(systemName: "plus").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)).offset(y: 11)
                }
                .padding(.bottom, 32)
            icon("heart.fill", "1.2万", size: 32)
            Button(action: onComment) { icon("ellipsis.bubble.fill", "评论", size: 30) }.buttonStyle(.plain).accessibilityIdentifier("dy-comment")
            icon("star.fill", "3402", size: 30)
            Button(action: onShare) { icon("arrowshape.turn.up.right.fill", "分享", size: 30) }.buttonStyle(.plain).accessibilityIdentifier("dy-share")
            Circle().fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)).frame(width: 46, height: 46)
                .overlay(Circle().fill(Color(.systemGray3)).frame(width: 26, height: 26))
                .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.3), radius: 3)
    }

    private func icon(_ s: String, _ n: String, size: CGFloat) -> some View {
        VStack(spacing: 3) {
            Image(systemName: s).font(.system(size: size))
            Text(n).font(.system(size: 13, weight: .semibold))
        }
        .frame(width: 60, height: 70)
    }

    private func badge(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(minWidth: 17, minHeight: 17).background(Color(red: 1, green: 0.17, blue: 0.33), in: Capsule())
    }
}

// MARK: 小红书视频页（老板自己作品的样子）

struct XHSChrome: View {
    var title: String
    var clip: ClipPlayer
    var videoBottom: CGFloat
    var onComment: () -> Void
    var onShare: () -> Void = {}

    var body: some View {
        let top = Screen.insets.top
        ZStack(alignment: .topLeading) {
            HStack {
                Image(systemName: "chevron.left").font(.system(size: 24, weight: .regular))
                Spacer()
                Button(action: onShare) { Image(systemName: "arrowshape.turn.up.right").font(.system(size: 22, weight: .regular)) }.buttonStyle(.plain).accessibilityIdentifier("xhs-share")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(width: Screen.width, height: 44)
            .offset(y: top + 7)
            .shadow(color: .black.opacity(0.25), radius: 3)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "number").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black)
                        .frame(width: 17, height: 17).background(.white, in: Circle())
                    Text("大家都在发").font(.system(size: 15, weight: .medium))
                    Rectangle().fill(.white.opacity(0.3)).frame(width: 0.5, height: 13)
                    Text("vibecoding").font(.system(size: 15)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 0.5))
                HStack(spacing: 10) {
                    Circle().fill(Color(.systemGray2)).frame(width: 35, height: 35)
                        .overlay(Image(systemName: "person.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.85)))
                    Text("AI Town").font(.system(size: 17, weight: .semibold))
                }
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 16)).lineLimit(1)
                    Text("展开").font(.system(size: 16)).foregroundStyle(.white.opacity(0.85)).fixedSize()
                    Spacer(minLength: 6)
                    Label("36 浏览", systemImage: "eye").font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).fixedSize()
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.3), radius: 3)
            .padding(.horizontal, 16)
            .frame(width: Screen.width, alignment: .leading)
            .offset(y: videoBottom - 128)

            ScrubLine(clip: clip).padding(.horizontal, 16).frame(width: Screen.width).offset(y: videoBottom - 15)

            // 底栏
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("公开可见", systemImage: "lock.open").font(.system(size: 15))
                    HStack(spacing: 2) { Text("编辑和权限设置"); Image(systemName: "chevron.right").font(.system(size: 11)) }
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                HStack(spacing: 16) {   // 截图：赞 x210、收藏 x280、评论 x341–389
                    HStack(spacing: 5) { Image(systemName: "heart").font(.system(size: 23)); Text("1").font(.system(size: 15)) }
                    HStack(spacing: 5) { Image(systemName: "star").font(.system(size: 23)); Text("1").font(.system(size: 15)) }
                    Button(action: onComment) {
                        HStack(spacing: 5) { Image(systemName: "ellipsis.bubble").font(.system(size: 23)); Text("评论").font(.system(size: 15)).fixedSize() }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("xhs-comment")
                }
                .fixedSize()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(width: Screen.width, height: 44)
            .padding(.top, 4)
            .background(Color.black)
            .offset(y: videoBottom)
        }
        .frame(width: Screen.width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension Screen {
    static var width: CGFloat { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds.width ?? 402 }
}
