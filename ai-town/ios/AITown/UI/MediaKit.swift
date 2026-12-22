import AVFoundation
import AVKit
import ImageIO
import MediaPlayer
import Observation
import PhotosUI
import SwiftUI
import UIKit

// MARK: - 鉴权与本地缓存图片卡片（支持单图与同组多图横滑相册、双指 6x 缩放、一键存相册）

struct AuthImageCard: View {
    @Environment(Store.self) private var store
    var path: String
    var maxHeight: CGFloat = 340
    var galleryPaths: [String] = []
    var galleryIndex: Int = 0

    @State private var img: UIImage?
    @State private var failed = false
    @State private var showFull = false

    private var resolvedAPIPath: String {
        Self.normalizePath(path, width: 1280)
    }

    static func normalizePath(_ raw: String, width: Int = 1280) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("/api/local-img") {
            if width > 0, var comps = URLComponents(string: s) {
                var items = (comps.queryItems ?? []).filter { $0.name != "w" }
                items.append(URLQueryItem(name: "w", value: "\(width)"))
                comps.queryItems = items
                if let updated = comps.string { return updated }
            }
            return s
        }
        if s.hasPrefix("/paint/f/") || s.hasPrefix("/api/dispatch/runs/") || s.hasPrefix("/sv/") {
            return s
        }
        var clean = s
        if clean.hasPrefix("file://") {
            clean = String(clean.dropFirst(7)).removingPercentEncoding ?? String(clean.dropFirst(7))
        }
        if clean.hasPrefix("/Users/") || clean.hasPrefix("/Volumes/") || clean.hasPrefix("/tmp/") || clean.hasPrefix("/private/tmp/") {
            return API.localImg(clean, width: width)
        }
        return s
    }

    static func loadUIImage(path raw: String, width: Int = 1280, store: Store) async -> UIImage? {
        let resolved = normalizePath(raw, width: width)
        if let mem = LocalCache.memoryImage(for: resolved) {
            return mem
        }
        if let cached = await LocalCache.loadImageAsync(for: resolved) {
            return cached
        }
        #if targetEnvironment(simulator)
        if let comps = URLComponents(string: resolved),
           let pVal = comps.queryItems?.first(where: { $0.name == "p" })?.value,
           FileManager.default.fileExists(atPath: pVal) {
            let maxPx = max(240, width)
            if let decoded = await Task.detached(priority: .userInitiated, operation: { () -> UIImage? in
                let fileURL = URL(fileURLWithPath: pVal) as CFURL
                if width > 0 && width <= 640,
                   let src = CGImageSourceCreateWithURL(fileURL, nil) {
                    let opts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: maxPx,
                    ]
                    if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                        return UIImage(cgImage: cg)
                    }
                }
                guard let rawImg = UIImage(contentsOfFile: pVal) else { return nil }
                return rawImg.preparingForDisplay() ?? rawImg
            }).value {
                LocalCache.storeMemoryImage(decoded, for: resolved)
                return decoded
            }
        }
        #endif
        let u = await store.backend.fileURL(resolved)
        var req = URLRequest(url: u, timeoutInterval: 12)
        if let tok = store.backend.token { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200 {
            if let decoded = await Task.detached(priority: .userInitiated, operation: { () -> UIImage? in
                guard let rawImg = UIImage(data: data) else { return nil }
                return rawImg.preparingForDisplay() ?? rawImg
            }).value {
                LocalCache.saveImageData(data, for: resolved)
                LocalCache.storeMemoryImage(decoded, for: resolved)
                return decoded
            }
        }
        return nil
    }

    var body: some View {
        let memHit = img ?? LocalCache.memoryImage(for: resolvedAPIPath)
        Group {
            if let displayImg = memHit {
                Button { showFull = true } label: {
                    Image(uiImage: displayImg)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: maxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat-image-card")
                .fullScreenCover(isPresented: $showFull) {
                    if galleryPaths.count > 1 {
                        ImageGalleryLightbox(paths: galleryPaths, initialIndex: galleryIndex, fallbackImage: displayImg)
                            .environment(store)
                    } else {
                        ImageLightbox(image: displayImg)
                    }
                }
            } else if failed {
                HStack(spacing: 8) {
                    Image(systemName: "photo").foregroundStyle(T.faint)
                    Text((path as NSString).lastPathComponent).font(.footnote).foregroundStyle(T.sub).lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(T.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("加载图片…").font(.footnote).foregroundStyle(T.sub)
                }
                .frame(maxWidth: .infinity).padding(18)
                .background(T.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .task(id: resolvedAPIPath) {
            if let loaded = await Self.loadUIImage(path: path, store: store) {
                img = loaded
            } else {
                failed = true
            }
        }
    }
}

// MARK: - 系统相册级纯 UIKit 单图/多图看图器（放大态硬件锁死翻页防冲突、双指 1x-6x 缩放、双击定点放大、1x 跟手下滑关闭）

private final class ZoomablePhotoPageView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let scrollView = UIScrollView()
    let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var dismissPan: UIPanGestureRecognizer!
    private var doubleTap: UITapGestureRecognizer!

    var onZoomActiveChanged: ((Bool) -> Void)?
    var onDismiss: (() -> Void)?
    var onVerticalDragProgress: ((CGFloat) -> Void)?

    private var currentImage: UIImage?
    private var lastLayoutSize: CGSize = .zero
    private(set) var isZoomedIn: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true

        scrollView.backgroundColor = .clear
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 6.0
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.decelerationRate = .fast
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self
        addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        addSubview(spinner)

        doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        dismissPan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
        dismissPan.delegate = self
        addGestureRecognizer(dismissPan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(image: UIImage?) {
        if currentImage === image {
            if image == nil && !spinner.isAnimating { spinner.startAnimating() }
            return
        }
        let hadImage = (currentImage != nil)
        currentImage = image
        imageView.image = image
        if image != nil {
            spinner.stopAnimating()
            if !hadImage || scrollView.zoomScale <= 1.015 {
                lastLayoutSize = .zero
                setNeedsLayout()
                layoutIfNeeded()
            }
        } else {
            spinner.startAnimating()
        }
    }

    func resetZoomIfNeeded(animated: Bool = false) {
        guard scrollView.zoomScale > 1.001 else {
            updateZoomState(false)
            return
        }
        scrollView.setZoomScale(1.0, animated: animated)
        if !animated {
            applyBaseImageFrame()
            updateZoomState(false)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        guard bounds.width > 0, bounds.height > 0 else { return }
        if bounds.size != lastLayoutSize && scrollView.zoomScale <= 1.015 {
            lastLayoutSize = bounds.size
            applyBaseImageFrame()
        } else {
            centerImageView()
        }
    }

    private func applyBaseImageFrame() {
        guard let img = currentImage, bounds.width > 0, bounds.height > 0 else { return }
        scrollView.zoomScale = 1.0
        let imgW = max(img.size.width, 1)
        let imgH = max(img.size.height, 1)
        let ratio = min(bounds.width / imgW, bounds.height / imgH)
        let fitW = imgW * ratio
        let fitH = imgH * ratio
        imageView.transform = .identity
        imageView.frame = CGRect(x: 0, y: 0, width: fitW, height: fitH)
        scrollView.contentSize = CGSize(width: fitW, height: fitH)
        centerImageView()
    }

    private func centerImageView() {
        let bSize = scrollView.bounds.size
        var f = imageView.frame
        f.origin.x = f.size.width < bSize.width ? (bSize.width - f.size.width) * 0.5 : 0
        f.origin.y = f.size.height < bSize.height ? (bSize.height - f.size.height) * 0.5 : 0
        imageView.frame = f
    }

    private func updateZoomState(_ zoomed: Bool) {
        if isZoomedIn != zoomed {
            isZoomedIn = zoomed
            onZoomActiveChanged?(zoomed)
        }
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        currentImage != nil ? imageView : nil
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        // 双指一触屏开始缩放即刻锁死外层横向翻页，杜绝边捏边滑触发切页
        updateZoomState(true)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImageView()
        updateZoomState(scrollView.zoomScale > 1.015 || scrollView.isZooming)
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if scale <= 1.015 {
            if scale != 1.0 {
                scrollView.setZoomScale(1.0, animated: true)
            }
            centerImageView()
            updateZoomState(false)
        } else {
            centerImageView()
            updateZoomState(true)
        }
    }

    // MARK: 双击定点放大 / 缩回 1x

    @objc private func handleDoubleTap(_ gr: UITapGestureRecognizer) {
        guard currentImage != nil else { return }
        if scrollView.zoomScale > 1.02 {
            scrollView.setZoomScale(1.0, animated: true)
            updateZoomState(false)
        } else {
            updateZoomState(true)
            let pt = gr.location(in: imageView)
            let targetScale: CGFloat = 2.8
            let w = scrollView.bounds.width / targetScale
            let h = scrollView.bounds.height / targetScale
            let rect = CGRect(x: pt.x - w * 0.5, y: pt.y - h * 0.5, width: w, height: h)
            scrollView.zoom(to: rect, animated: true)
        }
    }

    // MARK: 仅在 1.0x 未放大态下生效的跟手下滑关闭手势（与放大平移、横向翻页 100% 严格正交互斥）

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === dismissPan {
            guard currentImage != nil,
                  !isZoomedIn,
                  scrollView.zoomScale <= 1.015,
                  !scrollView.isZooming else {
                return false
            }
            let v = dismissPan.velocity(in: self)
            // 仅当明确单指向下滑动时才识别关闭手势，横向滑动留给外层翻页器
            return v.y > 35 && abs(v.y) > abs(v.x) * 1.35
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // 严禁无条件返回 true！阻止内层拖拽手势与外层翻页手势同时激活
        return false
    }

    @objc private func handleDismissPan(_ gr: UIPanGestureRecognizer) {
        let delta = gr.translation(in: self)
        let vy = gr.velocity(in: self).y
        switch gr.state {
        case .changed:
            let dy = max(0, delta.y)
            let progress = min(1.0, dy / 240.0)
            let scale = 1.0 - progress * 0.16
            scrollView.transform = CGAffineTransform(translationX: delta.x * 0.35, y: dy).scaledBy(x: scale, y: scale)
            onVerticalDragProgress?(progress)
        case .ended, .cancelled:
            if gr.state == .ended && (delta.y > 86 || vy > 720) {
                onDismiss?()
            } else {
                UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4) {
                    self.scrollView.transform = .identity
                }
                onVerticalDragProgress?(0)
            }
        default:
            break
        }
    }
}

/// 纯 UIKit 多图分页容器（外层 UIScrollView 分页 + 20pt 页间距 + 当前页放大时硬件级锁定 isScrollEnabled = false）
private final class NativePhotoPagerContainerView: UIView, UIScrollViewDelegate {
    private let pagingScrollView = UIScrollView()
    private var pages: [ZoomablePhotoPageView] = []
    private let pageSpacing: CGFloat = 20
    private var lastBoundsSize: CGSize = .zero
    private(set) var currentIndex: Int = 0

    var onIndexChanged: ((Int) -> Void)?
    var onDismiss: (() -> Void)?
    var onBackgroundDimChanged: ((CGFloat) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true

        pagingScrollView.isPagingEnabled = true
        pagingScrollView.showsHorizontalScrollIndicator = false
        pagingScrollView.showsVerticalScrollIndicator = false
        pagingScrollView.bounces = true
        pagingScrollView.alwaysBounceVertical = false
        pagingScrollView.contentInsetAdjustmentBehavior = .never
        pagingScrollView.backgroundColor = .clear
        pagingScrollView.delegate = self
        addSubview(pagingScrollView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var activeZoomScale: CGFloat {
        guard currentIndex >= 0, currentIndex < pages.count else { return 1.0 }
        return pages[currentIndex].scrollView.zoomScale
    }

    func setupPages(count: Int, initialIndex: Int) {
        guard count > 0 else { return }
        if pages.count != count {
            pages.forEach { $0.removeFromSuperview() }
            pages.removeAll()
            for idx in 0..<count {
                let page = ZoomablePhotoPageView()
                page.accessibilityIdentifier = "gallery-page-\(idx)"
                page.onZoomActiveChanged = { [weak self, weak page] zoomed in
                    guard let self, let page else { return }
                    if self.pages.firstIndex(where: { $0 === page }) == self.currentIndex {
                        // 核心锁：当前页一旦放大 (>1.015x)，立即彻底锁死外层翻页滚动，拖动绝不触发切页
                        self.pagingScrollView.isScrollEnabled = !zoomed && (self.pages.count > 1)
                    }
                }
                page.onDismiss = { [weak self] in
                    self?.onDismiss?()
                }
                page.onVerticalDragProgress = { [weak self] prog in
                    self?.onBackgroundDimChanged?(1.0 - prog * 0.45)
                }
                pagingScrollView.addSubview(page)
                pages.append(page)
            }
            currentIndex = max(0, min(initialIndex, count - 1))
            pagingScrollView.isScrollEnabled = count > 1
            lastBoundsSize = .zero
            setNeedsLayout()
        }
    }

    func updateImages(_ images: [Int: UIImage], fallbackImages: [Int: UIImage], fallbackIndex: Int, fallbackImage: UIImage?) {
        for (idx, page) in pages.enumerated() {
            let img = images[idx] ?? fallbackImages[idx] ?? (idx == fallbackIndex ? fallbackImage : nil)
            page.configure(image: img)
        }
    }

    func setCurrentIndex(_ newIndex: Int, animated: Bool) {
        let clamped = max(0, min(newIndex, max(0, pages.count - 1)))
        guard clamped != currentIndex else { return }
        let prev = currentIndex
        currentIndex = clamped
        if prev >= 0 && prev < pages.count {
            pages[prev].resetZoomIfNeeded(animated: false)
        }
        let pageStride = bounds.width + pageSpacing
        if pageStride > 0 {
            pagingScrollView.setContentOffset(CGPoint(x: CGFloat(clamped) * pageStride, y: 0), animated: animated)
        }
        syncPagingLockForCurrentPage()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, !pages.isEmpty else { return }
        let pageW = bounds.width
        let pageH = bounds.height
        let stride = pageW + pageSpacing

        if bounds.size != lastBoundsSize {
            lastBoundsSize = bounds.size
            pagingScrollView.frame = CGRect(x: 0, y: 0, width: stride, height: pageH)
            pagingScrollView.contentSize = CGSize(width: stride * CGFloat(pages.count), height: pageH)
            for (idx, page) in pages.enumerated() {
                page.frame = CGRect(x: CGFloat(idx) * stride, y: 0, width: pageW, height: pageH)
            }
            pagingScrollView.contentOffset = CGPoint(x: CGFloat(currentIndex) * stride, y: 0)
            syncPagingLockForCurrentPage()
        }
    }

    private func syncPagingLockForCurrentPage() {
        guard currentIndex >= 0, currentIndex < pages.count else { return }
        let zoomed = pages[currentIndex].isZoomedIn || pages[currentIndex].scrollView.zoomScale > 1.015
        pagingScrollView.isScrollEnabled = !zoomed && (pages.count > 1)
    }

    // MARK: UIScrollViewDelegate (外层横向翻页)

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let stride = bounds.width + pageSpacing
        guard stride > 0, !pages.isEmpty else { return }
        let rawPage = Int((scrollView.contentOffset.x / stride).rounded())
        let nextIdx = max(0, min(rawPage, pages.count - 1))
        if nextIdx != currentIndex {
            let oldIdx = currentIndex
            currentIndex = nextIdx
            if oldIdx >= 0 && oldIdx < pages.count {
                pages[oldIdx].resetZoomIfNeeded(animated: false)
            }
            syncPagingLockForCurrentPage()
            onIndexChanged?(nextIdx)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        syncPagingLockForCurrentPage()
    }
}

private struct NativePhotoGalleryPager: UIViewRepresentable {
    let count: Int
    @Binding var currentIndex: Int
    let loadedImages: [Int: UIImage]
    var fallbackImages: [Int: UIImage] = [:]
    let fallbackIndex: Int
    let fallbackImage: UIImage?
    var onDismiss: () -> Void
    var onBgAlphaChanged: ((CGFloat) -> Void)? = nil

    func makeUIView(context: Context) -> NativePhotoPagerContainerView {
        let view = NativePhotoPagerContainerView()
        view.accessibilityIdentifier = "native-photo-pager"
        view.setupPages(count: max(1, count), initialIndex: currentIndex)
        view.updateImages(loadedImages, fallbackImages: fallbackImages, fallbackIndex: fallbackIndex, fallbackImage: fallbackImage)
        view.onIndexChanged = { idx in
            if currentIndex != idx {
                currentIndex = idx
            }
        }
        view.onDismiss = onDismiss
        view.onBackgroundDimChanged = onBgAlphaChanged
        return view
    }

    func updateUIView(_ uiView: NativePhotoPagerContainerView, context: Context) {
        uiView.onDismiss = onDismiss
        uiView.onBackgroundDimChanged = onBgAlphaChanged
        uiView.setupPages(count: max(1, count), initialIndex: currentIndex)
        uiView.updateImages(loadedImages, fallbackImages: fallbackImages, fallbackIndex: fallbackIndex, fallbackImage: fallbackImage)
        if uiView.currentIndex != currentIndex {
            uiView.setCurrentIndex(currentIndex, animated: true)
        }
    }
}

struct ImagePathLightboxSheet: View {
    var path: String
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var img: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let img {
                ImageLightbox(image: img)
            } else if failed {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("无法加载该图片")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("关闭") { dismiss() }
                        .buttonStyle(.glass)
                }
            } else {
                ProgressView().tint(.white)
            }
        }
        .preferredColorScheme(.dark)
        .task(id: path) {
            if let loaded = await AuthImageCard.loadUIImage(path: path, store: store) {
                img = loaded
            } else {
                failed = true
            }
        }
    }
}

struct ImageLightbox: View {
    var image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var savedToast: String?
    @State private var singleIdx: Int = 0
    @State private var bgOpacity: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color.black.opacity(bgOpacity).ignoresSafeArea()

            NativePhotoGalleryPager(
                count: 1,
                currentIndex: $singleIdx,
                loadedImages: [0: image],
                fallbackIndex: 0,
                fallbackImage: image,
                onDismiss: { dismiss() },
                onBgAlphaChanged: { bgOpacity = $0 }
            )
            .ignoresSafeArea()

            VStack {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("lightbox-close")

                        Spacer()

                        Button {
                            UIPasteboard.general.image = image
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation { savedToast = "图片已复制到剪贴板" }
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("复制图片")

                        ShareLink(item: Image(uiImage: image), preview: SwiftUI.SharePreview("图片", image: Image(uiImage: image))) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }

                        Button {
                            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation { savedToast = "已存入系统相册" }
                        } label: {
                            Label("存相册", systemImage: "arrow.down.to.line")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .glassEffect(.regular, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.press)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 12)
                Spacer()
                if let savedToast {
                    Text(savedToast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 32)
                        .task(id: savedToast) {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            withAnimation { self.savedToast = nil }
                        }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct ImageGalleryLightbox: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let paths: [String]
    let initialIndex: Int
    let fallbackImage: UIImage?
    var fallbackImages: [Int: UIImage] = [:]
    var onIndexSync: ((Int) -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var loaded: [Int: UIImage] = [:]
    @State private var savedToast: String?
    @State private var bgOpacity: CGFloat = 1.0

    init(
        paths: [String],
        initialIndex: Int,
        fallbackImage: UIImage? = nil,
        fallbackImages: [Int: UIImage] = [:],
        onIndexSync: ((Int) -> Void)? = nil
    ) {
        self.paths = paths
        let clamped = max(0, min(initialIndex, max(0, paths.count - 1)))
        self.initialIndex = clamped
        self.fallbackImage = fallbackImage
        self.fallbackImages = fallbackImages
        self.onIndexSync = onIndexSync
        _currentIndex = State(initialValue: clamped)
    }

    private var activeImage: UIImage? {
        loaded[currentIndex] ?? fallbackImages[currentIndex] ?? (currentIndex == initialIndex ? fallbackImage : nil)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(bgOpacity).ignoresSafeArea()

            NativePhotoGalleryPager(
                count: paths.count,
                currentIndex: $currentIndex,
                loadedImages: loaded,
                fallbackImages: fallbackImages,
                fallbackIndex: initialIndex,
                fallbackImage: fallbackImage,
                onDismiss: { dismiss() },
                onBgAlphaChanged: { bgOpacity = $0 }
            )
            .ignoresSafeArea()

            VStack {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("lightbox-close")

                        Spacer()

                        if paths.count > 1 {
                            Text("\(currentIndex + 1) / \(paths.count)")
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 13)
                                .frame(height: 34)
                                .glassEffect(.regular, in: Capsule())
                                .accessibilityIdentifier("gallery-page-indicator")

                            Spacer()
                        }

                        if let ui = activeImage {
                            Button {
                                UIPasteboard.general.image = ui
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation { savedToast = "图片已复制到剪贴板" }
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .glassEffect(.regular, in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("复制图片")

                            ShareLink(item: Image(uiImage: ui), preview: SwiftUI.SharePreview("图片", image: Image(uiImage: ui))) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .glassEffect(.regular, in: Circle())
                                    .contentShape(Circle())
                            }

                            Button {
                                UIImageWriteToSavedPhotosAlbum(ui, nil, nil, nil)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation { savedToast = "已存入系统相册" }
                            } label: {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .glassEffect(.regular, in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("存入相册")
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 12)
                Spacer()
                if let savedToast {
                    Text(savedToast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 32)
                        .task(id: savedToast) {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            withAnimation { self.savedToast = nil }
                        }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: currentIndex) { _, newIdx in
            onIndexSync?(newIdx)
        }
        .task(id: paths) {
            await withTaskGroup(of: (Int, UIImage?).self) { group in
                for (idx, p) in paths.enumerated() where loaded[idx] == nil {
                    group.addTask {
                        let ui = await AuthImageCard.loadUIImage(path: p, width: 1800, store: store)
                        return (idx, ui)
                    }
                }
                for await (idx, ui) in group {
                    if let ui { loaded[idx] = ui }
                }
            }
        }
    }
}

// MARK: - 紧凑图片缩略图网格 + iOS 26 原生跟手缩放过渡动效（不点仅占小缩略块，点击从原图位置丝滑放大至全屏）

struct AgyCompactImageGrid: View {
    @Environment(Store.self) private var store
    let paths: [String]
    var alignment: HorizontalAlignment = .leading

    @Namespace private var zoomNS
    @State private var thumbs: [Int: UIImage] = [:]
    @State private var failedSet: Set<Int> = []
    @State private var zoomSourceIndex: Int = 0
    @State private var activeSession: GallerySession?

    private struct GallerySession: Identifiable {
        let id = UUID()
        let initialIndex: Int
    }

    private var visibleCount: Int {
        min(paths.count, 9)
    }

    private func singleThumbSize(for image: UIImage?) -> CGSize {
        guard let image, image.size.height > 1 else {
            return CGSize(width: 132, height: 112)
        }
        let ratio = image.size.width / image.size.height
        if ratio < 0.82 {
            // 竖屏截图：小巧竖卡片，彻底消灭旧版 340pt 满屏大黑边
            return CGSize(width: 110, height: 154)
        } else if ratio > 1.24 {
            // 横屏成图：紧凑 16:10 小缩略图
            return CGSize(width: 174, height: 112)
        } else {
            return CGSize(width: 132, height: 132)
        }
    }

    var body: some View {
        if !paths.isEmpty {
            VStack(alignment: alignment, spacing: 5) {
                gridBody
            }
            .fullScreenCover(item: $activeSession) { session in
                ImageGalleryLightbox(
                    paths: paths,
                    initialIndex: session.initialIndex,
                    fallbackImage: thumbs[session.initialIndex],
                    fallbackImages: thumbs,
                    onIndexSync: { newIdx in
                        zoomSourceIndex = min(newIdx, max(0, visibleCount - 1))
                    }
                )
                .environment(store)
                .navigationTransition(.zoom(sourceID: zoomSourceIndex, in: zoomNS))
            }
            .task(id: paths) {
                // 先同步命中内存缓存，避免列表复绘闪烁
                for idx in 0..<visibleCount where thumbs[idx] == nil {
                    let key = AuthImageCard.normalizePath(paths[idx], width: 480)
                    if let mem = LocalCache.memoryImage(for: key) {
                        thumbs[idx] = mem
                    }
                }
                await withTaskGroup(of: (Int, UIImage?).self) { group in
                    for idx in 0..<visibleCount where thumbs[idx] == nil {
                        let p = paths[idx]
                        group.addTask {
                            let ui = await AuthImageCard.loadUIImage(path: p, width: 480, store: store)
                            return (idx, ui)
                        }
                    }
                    for await (idx, ui) in group {
                        if let ui {
                            thumbs[idx] = ui
                        } else {
                            failedSet.insert(idx)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var gridBody: some View {
        switch visibleCount {
        case 1:
            let sz = singleThumbSize(for: thumbs[0])
            thumbCell(index: 0, width: sz.width, height: sz.height, cornerRadius: 14)
        case 2:
            HStack(spacing: 5) {
                thumbCell(index: 0, width: 104, height: 104, cornerRadius: 12)
                thumbCell(index: 1, width: 104, height: 104, cornerRadius: 12)
            }
        case 3:
            HStack(spacing: 4.5) {
                ForEach(0..<3, id: \.self) { idx in
                    thumbCell(index: idx, width: 84, height: 84, cornerRadius: 11)
                }
            }
        case 4:
            VStack(alignment: alignment, spacing: 4.5) {
                HStack(spacing: 4.5) {
                    thumbCell(index: 0, width: 94, height: 94, cornerRadius: 11)
                    thumbCell(index: 1, width: 94, height: 94, cornerRadius: 11)
                }
                HStack(spacing: 4.5) {
                    thumbCell(index: 2, width: 94, height: 94, cornerRadius: 11)
                    thumbCell(index: 3, width: 94, height: 94, cornerRadius: 11)
                }
            }
        default:
            let rows = Int(ceil(Double(visibleCount) / 3.0))
            VStack(alignment: alignment, spacing: 4.5) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 4.5) {
                        ForEach(0..<3, id: \.self) { c in
                            let idx = r * 3 + c
                            if idx < visibleCount {
                                thumbCell(index: idx, width: 84, height: 84, cornerRadius: 10.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func thumbCell(index: Int, width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> some View {
        let memImg = thumbs[index] ?? LocalCache.memoryImage(for: AuthImageCard.normalizePath(paths[index], width: 480))
        let overflowCount = (index == 8 && paths.count > 9) ? (paths.count - 9) : 0

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            zoomSourceIndex = index
            activeSession = GallerySession(initialIndex: index)
        } label: {
            ZStack {
                if let ui = memImg {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .clipped()
                } else if failedSet.contains(index) {
                    VStack(spacing: 4) {
                        Image(systemName: "photo")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(T.faint)
                        Text((paths[index] as NSString).lastPathComponent)
                            .font(.system(size: 10))
                            .foregroundStyle(T.sub)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                    }
                    .frame(width: width, height: height)
                    .background(T.card)
                } else {
                    ZStack {
                        T.card
                        ProgressView().controlSize(.small)
                    }
                    .frame(width: width, height: height)
                }

                if overflowCount > 0 {
                    Color.black.opacity(0.52)
                    Text("+\(overflowCount)")
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.press)
        .matchedTransitionSource(id: index, in: zoomNS)
        .accessibilityIdentifier("chat-image-card")
    }
}

// MARK: - 对话原生视频转发卡片 + 一键即播 AVPlayer 全屏播放器（支持流式秒开、画中画、一键转发微信/系统分享与存入相册）

struct AgyVideoItem: Identifiable, Hashable, Sendable {
    var id: String { path.isEmpty ? url : path }
    var alt: String
    var path: String
    var url: String
    var thumbUrl: String
    var duration: Double
    var width: Int
    var height: Int

    var displayTitle: String {
        let trimmed = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return (path as NSString).lastPathComponent
    }

    init(alt: String = "", path: String, url: String = "", thumbUrl: String = "", duration: Double = 0, width: Int = 0, height: Int = 0) {
        self.alt = alt
        self.path = path
        self.url = url.isEmpty ? API.localVideo(path) : url
        self.thumbUrl = thumbUrl.isEmpty ? API.localVideoThumb(path) : thumbUrl
        self.duration = duration
        self.width = width
        self.height = height
    }

    init(j: JSON) {
        let p = j["path"].str
        alt = j["alt"].str
        path = p
        url = j["url"].str.isEmpty ? API.localVideo(p) : j["url"].str
        thumbUrl = j["thumbUrl"].str.isEmpty ? API.localVideoThumb(p) : j["thumbUrl"].str
        duration = j["duration"].double ?? 0
        width = j["width"].int
        height = j["height"].int
    }

    static func formatDuration(_ sec: Double) -> String {
        guard sec > 0.2, sec.isFinite else { return "视频" }
        let total = max(1, Int(sec.rounded()))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}

@MainActor
enum AgyVideoFileHelper {
    struct ThumbMetaResult: Sendable {
        var image: UIImage?
        var duration: Double
        var width: Int
        var height: Int
    }

    static func loadThumbAndMeta(for video: AgyVideoItem, store: Store) async -> ThumbMetaResult {
        let thumbPath = video.thumbUrl.isEmpty ? API.localVideoThumb(video.path) : video.thumbUrl
        if let mem = LocalCache.memoryImage(for: thumbPath) {
            return ThumbMetaResult(image: mem, duration: video.duration, width: video.width, height: video.height)
        }
        let u = await store.backend.fileURL(thumbPath)
        var req = URLRequest(url: u, timeoutInterval: 15)
        if let tok = store.backend.token {
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse,
           http.statusCode == 200 {
            let hDur = Double(http.value(forHTTPHeaderField: "x-video-duration") ?? "") ?? video.duration
            let hW = Int(http.value(forHTTPHeaderField: "x-video-width") ?? "") ?? video.width
            let hH = Int(http.value(forHTTPHeaderField: "x-video-height") ?? "") ?? video.height
            let decoded = await Task.detached(priority: .userInitiated, operation: { () -> UIImage? in
                guard let raw = UIImage(data: data) else { return nil }
                return raw.preparingForDisplay() ?? raw
            }).value
            if let decoded {
                LocalCache.saveImageData(data, for: thumbPath)
                LocalCache.storeMemoryImage(decoded, for: thumbPath)
            }
            return ThumbMetaResult(image: decoded, duration: hDur, width: hW, height: hH)
        }
        if let cached = await LocalCache.loadImageAsync(for: thumbPath) {
            return ThumbMetaResult(image: cached, duration: video.duration, width: video.width, height: video.height)
        }
        return ThumbMetaResult(image: nil, duration: video.duration, width: video.width, height: video.height)
    }

    static func downloadToTempFile(path: String, store: Store) async throws -> URL {
        let rawName = (path as NSString).lastPathComponent
        let baseName = rawName.isEmpty ? "video.mp4" : rawName
        let safeExt = (baseName as NSString).pathExtension.lowercased()
        let finalName: String
        if safeExt == "mp4" || safeExt == "mov" || safeExt == "m4v" {
            finalName = baseName
        } else {
            finalName = ((baseName as NSString).deletingPathExtension) + ".mp4"
        }
        let hashPrefix = String(abs(path.hashValue)).suffix(6)
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("aitown_\(hashPrefix)_\(finalName)")
        if FileManager.default.fileExists(atPath: dst.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: dst.path),
           (attrs[.size] as? Int ?? 0) > 512 {
            return dst
        }
        let apiPath = API.localVideo(path, token: store.backend.token, mobile: !store.backend.isLAN)
        let remoteURL = await store.backend.fileURL(apiPath)
        var req = URLRequest(url: remoteURL, timeoutInterval: 120)
        if let tok = store.backend.token {
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        let (tmpDownloaded, resp) = try await URLSession.shared.download(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 || code == 206 else {
            throw BackendError.http(code, "视频下载失败")
        }
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.moveItem(at: tmpDownloaded, to: dst)
        return dst
    }

    @MainActor
    static func presentSystemShareSheet(for fileURL: URL) {
        let av = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene.windows.first?.rootViewController else {
            return
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        if let pop = av.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: 60, width: 1, height: 1)
        }
        top.present(av, animated: true)
    }
}

struct AgyCompactVideoGrid: View {
    @Environment(Store.self) private var store
    let videos: [AgyVideoItem]
    var alignment: HorizontalAlignment = .leading

    @Namespace private var videoZoomNS
    @State private var posters: [String: UIImage] = [:]
    @State private var durations: [String: Double] = [:]
    @State private var dimensions: [String: CGSize] = [:]
    @State private var activeVideo: AgyVideoItem?
    @State private var sharingBusyId: String?
    @State private var cardToast: String?

    private func singleCardSize(for video: AgyVideoItem) -> CGSize {
        let dim = dimensions[video.id] ?? CGSize(width: video.width, height: video.height)
        if dim.height > 0 && dim.width > 0 && dim.height > dim.width * 1.1 {
            return CGSize(width: 122, height: 168)
        }
        return CGSize(width: 192, height: 116)
    }

    var body: some View {
        if !videos.isEmpty {
            VStack(alignment: alignment, spacing: 6) {
                if videos.count == 1, let v = videos.first {
                    let sz = singleCardSize(for: v)
                    videoCardCell(v, width: sz.width, height: sz.height)
                } else {
                    let rows = Int(ceil(Double(videos.count) / 2.0))
                    VStack(alignment: alignment, spacing: 5.5) {
                        ForEach(0..<rows, id: \.self) { r in
                            HStack(spacing: 5.5) {
                                ForEach(0..<2, id: \.self) { c in
                                    let idx = r * 2 + c
                                    if idx < videos.count {
                                        videoCardCell(videos[idx], width: 142, height: 92)
                                    }
                                }
                            }
                        }
                    }
                }

                if let cardToast {
                    Text(cardToast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(T.sub)
                        .task(id: cardToast) {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            withAnimation { self.cardToast = nil }
                        }
                }
            }
            .fullScreenCover(item: $activeVideo) { v in
                NativeVideoPlayerSheet(video: v)
                    .environment(store)
                    .navigationTransition(.zoom(sourceID: v.id, in: videoZoomNS))
            }
            .task(id: videos) {
                await withTaskGroup(of: (String, AgyVideoFileHelper.ThumbMetaResult).self) { group in
                    for v in videos where posters[v.id] == nil {
                        group.addTask {
                            let res = await AgyVideoFileHelper.loadThumbAndMeta(for: v, store: store)
                            return (v.id, res)
                        }
                    }
                    for await (vid, res) in group {
                        if let img = res.image { posters[vid] = img }
                        if res.duration > 0 { durations[vid] = res.duration }
                        if res.width > 0 && res.height > 0 {
                            dimensions[vid] = CGSize(width: res.width, height: res.height)
                        }
                    }
                }
            }
        }
    }

    private func videoCardCell(_ v: AgyVideoItem, width: CGFloat, height: CGFloat) -> some View {
        let thumbKey = v.thumbUrl.isEmpty ? API.localVideoThumb(v.path) : v.thumbUrl
        let poster = posters[v.id] ?? LocalCache.memoryImage(for: thumbKey)
        let dur = durations[v.id] ?? v.duration

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            activeVideo = v
        } label: {
            ZStack {
                if let poster {
                    Image(uiImage: poster)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [Color(white: 0.16), Color(white: 0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: width, height: height)
                }

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.68)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                // 中央播放圆钮（点击直接开播）
                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.52))
                        .frame(width: 38, height: 38)
                        .overlay(
                            Circle().stroke(Color.white.opacity(0.32), lineWidth: 0.8)
                        )
                    if sharingBusyId == v.id {
                        ProgressView().tint(.white).controlSize(.small)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: 1.2)
                    }
                }

                // 底部文件名 + 时长角标
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Text(v.displayTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(AgyVideoItem.formatDuration(dur))
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.press)
        .matchedTransitionSource(id: v.id, in: videoZoomNS)
        .accessibilityIdentifier("chat-video-card")
        .contextMenu {
            Button {
                activeVideo = v
            } label: {
                Label("播放视频", systemImage: "play.fill")
            }
            Button {
                Task { await forwardOrSave(v, saveToPhotos: false) }
            } label: {
                Label("转发视频", systemImage: "square.and.arrow.up")
            }
            Button {
                Task { await forwardOrSave(v, saveToPhotos: true) }
            } label: {
                Label("存入系统相册", systemImage: "arrow.down.to.line")
            }
        }
    }

    @MainActor
    private func forwardOrSave(_ v: AgyVideoItem, saveToPhotos: Bool) async {
        sharingBusyId = v.id
        defer { sharingBusyId = nil }
        do {
            let localURL = try await AgyVideoFileHelper.downloadToTempFile(path: v.path, store: store)
            if saveToPhotos {
                UISaveVideoAtPathToSavedPhotosAlbum(localURL.path, nil, nil, nil)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation { cardToast = "视频已存入系统相册" }
            } else {
                AgyVideoFileHelper.presentSystemShareSheet(for: localURL)
            }
        } catch {
            withAnimation { cardToast = "拉取视频文件失败" }
        }
    }
}

private struct NativeAVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = true
        vc.videoGravity = .resizeAspect
        vc.allowsPictureInPicturePlayback = true
        vc.view.backgroundColor = .black
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}

struct NativeVideoPlayerSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let video: AgyVideoItem

    @State private var player: AVPlayer?
    @State private var loading = true
    @State private var busyAction: String?
    @State private var toastText: String?

    init(video: AgyVideoItem) {
        self.video = video
    }

    init(path: String) {
        self.video = AgyVideoItem(path: path)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶部独立操作栏（与下方 AVPlayerViewController 原生进度/静音/画中画控件严格分区零重叠）
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            player?.pause()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("video-player-close")

                        Text(video.displayTitle)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)

                        Button {
                            Task { await exportVideo(saveToPhotos: false) }
                        } label: {
                            HStack(spacing: 5) {
                                if busyAction == "share" {
                                    ProgressView().tint(.white).controlSize(.mini)
                                } else {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                }
                                Text("转发")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .glassEffect(.regular, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.press)
                        .disabled(busyAction != nil)
                        .accessibilityIdentifier("video-player-share")

                        Button {
                            Task { await exportVideo(saveToPhotos: true) }
                        } label: {
                            Group {
                                if busyAction == "save" {
                                    ProgressView().tint(.white).controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.down.to.line")
                                        .font(.body.weight(.semibold))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .glassEffect(.regular, in: Circle())
                            .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .disabled(busyAction != nil)
                        .accessibilityIdentifier("video-player-save")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                ZStack {
                    if let player {
                        NativeAVPlayerControllerView(player: player)
                            .accessibilityIdentifier("native-video-player")
                    } else if loading {
                        ProgressView("正在缓冲视频…")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let toastText {
                VStack {
                    Spacer()
                    Text(toastText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 76)
                        .task(id: toastText) {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            withAnimation { self.toastText = nil }
                        }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: video.path) {
            await startStreamingPlayback()
        }
        .onDisappear {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        }
    }

    @MainActor
    private func startStreamingPlayback() async {
        loading = true
        if AgySpeechPlayer.shared.isPlayingOrLoading {
            AgySpeechPlayer.shared.pause()
        }
        // 严禁传 .allowBluetoothA2DP/.allowAirPlay 以免真机 OSStatus -50，.playback 默认原生支持蓝牙与隔空播放
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)

        let apiPath = API.localVideo(video.path, token: store.backend.token, mobile: !store.backend.isLAN)
        let streamURL = await store.backend.fileURL(apiPath)
        var assetOpts: [String: Any] = [:]
        if let tok = store.backend.token, !tok.isEmpty {
            assetOpts["AVURLAssetHTTPHeaderFieldsKey"] = ["Authorization": "Bearer \(tok)"]
        }
        let asset = AVURLAsset(url: streamURL, options: assetOpts)
        let item = AVPlayerItem(asset: asset)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = avPlayer
        self.loading = false
        avPlayer.play()
    }

    @MainActor
    private func exportVideo(saveToPhotos: Bool) async {
        busyAction = saveToPhotos ? "save" : "share"
        defer { busyAction = nil }
        do {
            let localURL = try await AgyVideoFileHelper.downloadToTempFile(path: video.path, store: store)
            if saveToPhotos {
                UISaveVideoAtPathToSavedPhotosAlbum(localURL.path, nil, nil, nil)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation { toastText = "已存入系统相册" }
            } else {
                AgyVideoFileHelper.presentSystemShareSheet(for: localURL)
            }
        } catch {
            withAnimation { toastText = "下载视频失败，请检查网络" }
        }
    }
}

// MARK: - Google Antigravity 官方流式语音输入控制器（实时声波律动 + 取消 + 录音直发）

@MainActor
@Observable
final class VoiceInputController: NSObject {
    var recording = false
    var transcribing = false
    var seconds: Int = 0
    var bars: [CGFloat] = Array(repeating: 0.18, count: 14)
    var errorText: String?

    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var timerTask: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?

    func toggle(store: Store, convId: String? = nil, preText: String = "", onText: @escaping (String) -> Void) {
        if recording {
            stopAndTranscribe(store: store, convId: convId, preText: preText, onText: onText)
        } else {
            start()
        }
    }

    func start() {
        guard !recording, !transcribing else { return }
        AgySpeechPlayer.shared.pause()
        errorText = nil
        Task {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = await AVAudioApplication.requestRecordPermission()
            } else {
                granted = await withCheckedContinuation { cont in
                    AVAudioSession.sharedInstance().requestRecordPermission { cont.resume(returning: $0) }
                }
            }
            guard granted else {
                errorText = "需要麦克风权限才能语音输入"
                return
            }
            do {
                let sess = AVAudioSession.sharedInstance()
                try sess.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
                try sess.setActive(true)
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("agy_voice_\(Int(Date().timeIntervalSince1970 * 1000)).m4a")
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                ]
                let rec = try AVAudioRecorder(url: dst, settings: settings)
                rec.isMeteringEnabled = true
                rec.prepareToRecord()
                rec.record()
                recorder = rec
                fileURL = dst
                seconds = 0
                bars = Array(repeating: 0.18, count: 14)
                recording = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()

                timerTask?.cancel()
                timerTask = Task {
                    while !Task.isCancelled && recording {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        if recording { seconds += 1 }
                    }
                }

                meterTask?.cancel()
                meterTask = Task {
                    while !Task.isCancelled && recording {
                        try? await Task.sleep(nanoseconds: 75_000_000)
                        guard recording, let rec = self.recorder else { break }
                        rec.updateMeters()
                        let db = rec.averagePower(forChannel: 0) // -160 .. 0
                        let normalized = max(0.14, min(1.0, CGFloat((db + 52) / 46)))
                        var next = self.bars
                        if !next.isEmpty { next.removeFirst() }
                        next.append(normalized)
                        self.bars = next
                    }
                }
            } catch {
                errorText = "录音启动失败：\(error.localizedDescription)"
            }
        }
    }

    func cancel() {
        timerTask?.cancel()
        meterTask?.cancel()
        recorder?.stop()
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if let u = fileURL { try? FileManager.default.removeItem(at: u) }
        fileURL = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func stopAndTranscribe(store: Store, convId: String? = nil, preText: String = "", onText: @escaping (String) -> Void) {
        timerTask?.cancel()
        meterTask?.cancel()
        recorder?.stop()
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let url = fileURL else { return }
        fileURL = nil
        transcribing = true
        Task {
            defer {
                transcribing = false
                try? FileManager.default.removeItem(at: url)
            }
            do {
                let text = try await store.transcribeAudio(url, convId: convId, preText: preText)
                if !text.isEmpty { onText(text) }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

// MARK: - 文本消息语音播报引擎（VoiceHub 零成本合成 · 首句秒开预取 · 锁屏灵动岛播控 · 单色液态玻璃 UI）

struct AgyTtsVoicePreset: Identifiable, Hashable, Sendable {
    var id: String
    var engine: String
    var title: String
    var subtitle: String

    static let storageKey = "aitown.tts.voice"
    static let rateKey = "aitown.tts.rate"
    static let autoPlayKey = "aitown.tts.autoPlay"

    static let builtin: [AgyTtsVoicePreset] = [
        .init(id: "default-female", engine: "system", title: "自然女声", subtitle: "默认 · 清爽自然女声"),
        .init(id: "default-male", engine: "system", title: "沉稳男声", subtitle: "沉稳清晰 · 适合长篇技术汇报"),
        .init(id: "narrator", engine: "system", title: "播报音色", subtitle: "温和均衡 · 适合文档与日志朗读"),
        .init(id: "serena", engine: "qwen", title: "Serena 女声", subtitle: "可选 TTS 网关 · 中英混读女声"),
        .init(id: "eric", engine: "qwen", title: "Eric 男声", subtitle: "可选 TTS 网关 · 干练利落男声"),
    ]

    static func current() -> AgyTtsVoicePreset {
        let saved = UserDefaults.standard.string(forKey: storageKey) ?? "default-female"
        return builtin.first(where: { $0.id == saved }) ?? builtin[0]
    }
}

enum AgyTtsRateOption: Double, CaseIterable, Identifiable {
    case r100 = 1.0
    case r125 = 1.25
    case r150 = 1.5
    case r200 = 2.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .r100: return "1×"
        case .r125: return "1.25×"
        case .r150: return "1.5×"
        case .r200: return "2×"
        }
    }

    static func nearest(_ raw: Double) -> AgyTtsRateOption {
        allCases.min(by: { abs($0.rawValue - raw) < abs($1.rawValue - raw) }) ?? .r100
    }

    var next: AgyTtsRateOption {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .r100 }
        return all[(idx + 1) % all.count]
    }
}

@MainActor
@Observable
final class AgySpeechPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = AgySpeechPlayer()

    enum Status: Equatable {
        case idle
        case loading
        case playing
        case paused
        case failed(String)
    }

    struct Segment: Identifiable, Equatable, Sendable {
        var index: Int
        var text: String
        var key: String
        var url: String
        var cached: Bool = false
        var id: Int { index }
    }

    var status: Status = .idle
    var activeMessageId: String?
    var activeConvId: String?
    var activeTitle: String = ""
    var segments: [Segment] = []
    var currentIndex: Int = 0
    var segmentProgress: Double = 0
    var segmentElapsed: TimeInterval = 0
    var segmentDuration: TimeInterval = 0
    var rate: Double = {
        let v = UserDefaults.standard.double(forKey: AgyTtsVoicePreset.rateKey)
        return v > 0.5 ? v : 1.0
    }()

    private var generation: Int = 0
    private var audioPlayer: AVAudioPlayer?
    private var progressTask: Task<Void, Never>?
    private var inflightAudio: [String: Task<URL, Error>] = [:]
    private weak var activeStore: Store?
    private var remoteCommandsConfigured = false
    private var lastAutoPlayedMessageId: String?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: TownShared.toggleSpeechNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activeMessageId != nil else { return }
                if self.status == .playing || self.status == .loading {
                    self.pause()
                } else if self.status == .paused {
                    self.resume()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: TownShared.skipSpeechNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.skipForward(seconds: 15)
            }
        }
        NotificationCenter.default.addObserver(forName: TownShared.stopSpeechNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.stop()
            }
        }
        NotificationCenter.default.addObserver(forName: TownShared.cycleSpeechRateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.cycleRate()
            }
        }
    }

    var isActive: Bool {
        activeMessageId != nil && status != .idle
    }

    var isPlayingOrLoading: Bool {
        status == .playing || status == .loading
    }

    var rateLabel: String {
        AgyTtsRateOption.nearest(rate).label
    }

    var currentSegmentText: String {
        guard currentIndex >= 0, currentIndex < segments.count else { return activeTitle }
        return segments[currentIndex].text
    }

    /// 按各段字数权重融合的整条消息平滑总进度（0.0 ~ 1.0）
    var overallProgress: Double {
        guard !segments.isEmpty else { return 0 }
        let weights = segments.map { Double(max(4, $0.text.count)) }
        let totalW = max(1, weights.reduce(0, +))
        let doneW = weights.prefix(min(currentIndex, weights.count)).reduce(0, +)
        let curW = currentIndex < weights.count ? weights[currentIndex] * min(1, max(0, segmentProgress)) : 0
        return min(1.0, max(0.0, (doneW + curW) / totalW))
    }

    static func estimateSeconds(for rawText: String) -> Int {
        let stripped = rawText
            .replacingOccurrences(of: "```[\\s\\S]*?```", with: "代码", options: .regularExpression)
            .replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^\\)]+\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "https?://\\S+", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return 3 }
        return max(3, min(600, Int(ceil(Double(stripped.count) / 6.4))))
    }

    static func formatSeconds(_ secs: Int) -> String {
        if secs < 60 { return "\(secs)\"" }
        let m = secs / 60
        let s = secs % 60
        return s == 0 ? "\(m)'" : String(format: "%d'%02d\"", m, s)
    }

    static func formatClock(_ secs: Double) -> String {
        let total = max(0, Int(secs.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// 当前整条消息的时间读数（例如 0:12 / 1:42）
    var timeProgressLabel: String {
        if segments.count == 1 && segmentDuration > 0.2 {
            return "\(Self.formatClock(segmentElapsed)) / \(Self.formatClock(segmentDuration))"
        }
        let estTotal = max(Double(Self.estimateSeconds(for: segments.map(\.text).joined())), segmentDuration)
        let cur = estTotal * overallProgress
        return "\(Self.formatClock(cur)) / \(Self.formatClock(estTotal))"
    }

    private var localCacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("aitown_tts_v1", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func toggle(messageId: String, text: String, title: String, convId: String?, store: Store, voiceOverride: AgyTtsVoicePreset? = nil, prewarmedUrl: String = "") {
        if activeMessageId == messageId {
            switch status {
            case .playing, .loading:
                pause()
                return
            case .paused:
                resume()
                return
            case .failed, .idle:
                break
            }
        }
        startPlayback(messageId: messageId, text: text, title: title, convId: convId, store: store, voiceOverride: voiceOverride, prewarmedUrl: prewarmedUrl)
    }

    func autoPlayIfNeeded(messageId: String, text: String, title: String, convId: String?, store: Store) {
        guard UserDefaults.standard.bool(forKey: AgyTtsVoicePreset.autoPlayKey) else { return }
        guard !messageId.isEmpty, lastAutoPlayedMessageId != messageId else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lastAutoPlayedMessageId = messageId
        startPlayback(messageId: messageId, text: trimmed, title: title, convId: convId, store: store)
    }

    func startPlayback(messageId: String, text: String, title: String, convId: String?, store: Store, voiceOverride: AgyTtsVoicePreset? = nil, prewarmedUrl: String = "") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        setupRemoteCommandsIfNeeded()
        generation &+= 1
        let gen = generation

        progressTask?.cancel()
        audioPlayer?.stop()
        audioPlayer = nil

        let chosenRate = UserDefaults.standard.double(forKey: AgyTtsVoicePreset.rateKey)
        if chosenRate > 0.5 { rate = chosenRate }

        activeStore = store
        activeMessageId = messageId
        activeConvId = convId
        activeTitle = title.isEmpty ? "语音播报" : title
        segments = []
        currentIndex = 0
        segmentProgress = 0
        segmentElapsed = 0
        segmentDuration = 0
        status = .loading

        let preset = voiceOverride ?? AgyTtsVoicePreset.current()

        // 服务端已在消息发出时后台预合成完毕且当前为默认音色：0 RTT 直接拉现成单文件开播！
        if voiceOverride == nil && preset.id == "default-female" && !prewarmedUrl.isEmpty {
            let keyName = ((prewarmedUrl as NSString).lastPathComponent as NSString).deletingPathExtension
            let directSeg = Segment(index: 0, text: trimmed, key: keyName.isEmpty ? "full_\(messageId)" : keyName, url: prewarmedUrl, cached: true)
            self.segments = [directSeg]
            Task {
                await self.playSegment(at: 0, gen: gen, preset: preset, store: store)
            }
            return
        }

        Task {
            do {
                let res = try await store.backend.post(API.ttsPrepare, [
                    "text": trimmed,
                    "voice": preset.id,
                    "engine": preset.engine,
                ])
                guard gen == self.generation else { return }
                let segArr = res["segments"].array
                let parsed: [Segment] = segArr.enumerated().map { idx, j in
                    Segment(
                        index: j["index"].exists ? j["index"].int : idx,
                        text: j["text"].str,
                        key: j["key"].str.isEmpty ? "seg_\(gen)_\(idx)" : j["key"].str,
                        url: j["url"].str,
                        cached: j["cached"].bool
                    )
                }.filter { !$0.text.isEmpty }

                guard !parsed.isEmpty else {
                    self.status = .failed("没有可朗读的文字")
                    return
                }
                self.segments = parsed
                await self.playSegment(at: 0, gen: gen, preset: preset, store: store)
            } catch {
                guard gen == self.generation else { return }
                self.status = .failed("网络繁忙，点左侧重试")
            }
        }
    }

    func pause() {
        guard activeMessageId != nil else { return }
        if status == .playing || status == .loading {
            generation &+= 1 // 取消正在等待开播的阻塞回调
            audioPlayer?.pause()
            progressTask?.cancel()
            status = .paused
            updateNowPlayingInfo()
            syncLiveIsland(force: true)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func resume() {
        guard activeMessageId != nil else { return }
        if let player = audioPlayer, status == .paused {
            activateSpokenAudioSession()
            player.enableRate = true
            player.rate = Float(rate)
            if player.play() {
                status = .playing
                startProgressLoop()
                updateNowPlayingInfo()
                syncLiveIsland(force: true)
                return
            }
        }
        guard let store = activeStore, !segments.isEmpty else { return }
        generation &+= 1
        let gen = generation
        status = .loading
        let preset = AgyTtsVoicePreset.current()
        Task {
            await playSegment(at: min(currentIndex, segments.count - 1), gen: gen, preset: preset, store: store)
        }
    }

    func stop() {
        generation &+= 1
        progressTask?.cancel()
        progressTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        activeMessageId = nil
        activeConvId = nil
        activeTitle = ""
        segments = []
        currentIndex = 0
        segmentProgress = 0
        segmentElapsed = 0
        segmentDuration = 0
        status = .idle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        LiveBridge.endVoiceActivity()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func cycleRate() {
        let next = AgyTtsRateOption.nearest(rate).next
        setRate(next.rawValue)
    }

    func setRate(_ newRate: Double) {
        rate = newRate
        UserDefaults.standard.set(newRate, forKey: AgyTtsVoicePreset.rateKey)
        if let player = audioPlayer {
            player.enableRate = true
            player.rate = Float(newRate)
        }
        updateNowPlayingInfo()
        syncLiveIsland(force: true)
    }

    func stepSegment(_ delta: Int) {
        guard let store = activeStore, !segments.isEmpty else { return }
        let target = max(0, min(segments.count - 1, currentIndex + delta))
        guard target != currentIndex || delta < 0 else { return }
        generation &+= 1
        let gen = generation
        audioPlayer?.stop()
        audioPlayer = nil
        progressTask?.cancel()
        let preset = AgyTtsVoicePreset.current()
        Task {
            await playSegment(at: target, gen: gen, preset: preset, store: store)
        }
    }

    func seek(toOverallFraction fraction: Double) {
        guard let store = activeStore, !segments.isEmpty else { return }
        let clamped = min(0.999, max(0.0, fraction))
        let weights = segments.map { Double(max(4, $0.text.count)) }
        let totalW = max(1, weights.reduce(0, +))
        let targetW = totalW * clamped

        var acc: Double = 0
        var targetIdx = 0
        var localFrac: Double = 0
        for (idx, w) in weights.enumerated() {
            if acc + w >= targetW || idx == weights.count - 1 {
                targetIdx = idx
                localFrac = w > 0 ? max(0, min(1, (targetW - acc) / w)) : 0
                break
            }
            acc += w
        }

        if targetIdx == currentIndex, let player = audioPlayer, player.duration > 0 {
            player.currentTime = player.duration * localFrac
            segmentElapsed = player.currentTime
            segmentProgress = localFrac
            updateNowPlayingInfo()
            if status == .paused {
                resume()
            }
            return
        }

        generation &+= 1
        let gen = generation
        audioPlayer?.stop()
        audioPlayer = nil
        progressTask?.cancel()
        let preset = AgyTtsVoicePreset.current()
        Task {
            await playSegment(at: targetIdx, initialFraction: localFrac, gen: gen, preset: preset, store: store)
        }
    }

    // MARK: 内部合成预取与连续播放

    /// 真机注意：.playback 类别天然默认支持蓝牙 A2DP 与 AirPlay，严禁传 [.allowBluetoothA2DP, .allowAirPlay]（真机会抛 OSStatus -50 参数错误）
    private func activateSpokenAudioSession() {
        let sess = AVAudioSession.sharedInstance()
        do {
            try sess.setCategory(.playback, mode: .spokenAudio, options: [])
        } catch {
            try? sess.setCategory(.playback)
        }
        try? sess.setActive(true)
    }

    private func loadOrFetchSegmentFile(seg: Segment, preset: AgyTtsVoicePreset, priority: Bool, store: Store) async throws -> URL {
        let m4aDst = localCacheDir.appendingPathComponent("\(seg.key).m4a")
        let wavDst = localCacheDir.appendingPathComponent("\(seg.key).wav")
        for existingFile in [m4aDst, wavDst] {
            if FileManager.default.fileExists(atPath: existingFile.path),
               let attrs = try? FileManager.default.attributesOfItem(atPath: existingFile.path),
               (attrs[.size] as? Int ?? 0) > 256 {
                return existingFile
            }
        }
        if let existing = inflightAudio[seg.key] {
            return try await existing.value
        }

        let task = Task<URL, Error> {
            let data: Data
            if seg.cached && !seg.url.isEmpty {
                if let direct = try? await store.backend.fetchAudio(seg.url, body: nil) {
                    data = direct
                } else {
                    data = try await store.backend.fetchAudio(API.ttsSpeak, body: [
                        "text": seg.text,
                        "voice": preset.id,
                        "engine": preset.engine,
                        "priority": priority,
                        "full": seg.key.hasPrefix("full_"),
                    ])
                }
            } else {
                data = try await store.backend.fetchAudio(API.ttsSpeak, body: [
                    "text": seg.text,
                    "voice": preset.id,
                    "engine": preset.engine,
                    "priority": priority,
                ])
            }
            let isWav = data.count > 12 && String(decoding: data.prefix(4), as: UTF8.self) == "RIFF"
            let finalURL = isWav ? wavDst : m4aDst
            try data.write(to: finalURL, options: .atomic)
            return finalURL
        }
        inflightAudio[seg.key] = task
        defer { inflightAudio.removeValue(forKey: seg.key) }
        return try await task.value
    }

    private func prefetchAhead(from index: Int, gen: Int, preset: AgyTtsVoicePreset, store: Store) {
        let end = min(segments.count, index + 4)
        guard index + 1 < end else { return }
        let upcoming = Array(segments[(index + 1)..<end])
        Task(priority: .utility) {
            for seg in upcoming {
                guard gen == self.generation else { break }
                _ = try? await self.loadOrFetchSegmentFile(seg: seg, preset: preset, priority: false, store: store)
            }
        }
    }

    private func playSegment(at index: Int, initialFraction: Double = 0, gen: Int, preset: AgyTtsVoicePreset, store: Store) async {
        guard gen == generation else { return }
        if index >= segments.count {
            finishNaturally()
            return
        }

        currentIndex = index
        segmentProgress = initialFraction
        segmentElapsed = 0
        segmentDuration = 0
        status = .loading

        let seg = segments[index]
        do {
            let fileURL = try await loadOrFetchSegmentFile(seg: seg, preset: preset, priority: true, store: store)
            guard gen == generation else { return }

            activateSpokenAudioSession()
            let player: AVAudioPlayer
            do {
                player = try AVAudioPlayer(contentsOf: fileURL)
            } catch {
                try? FileManager.default.removeItem(at: fileURL)
                status = .failed("音频解码失败，点左侧重试")
                return
            }
            player.delegate = self
            player.enableRate = true
            player.rate = Float(rate)
            player.prepareToPlay()
            if initialFraction > 0 && player.duration > 0 {
                player.currentTime = player.duration * initialFraction
            }
            guard player.play() else {
                status = .failed("音频播放未就绪，点左侧重试")
                return
            }

            audioPlayer = player
            segmentDuration = max(0.1, player.duration)
            segmentElapsed = player.currentTime
            segmentProgress = min(1, max(0, player.currentTime / segmentDuration))
            status = .playing
            startProgressLoop()
            updateNowPlayingInfo()
            syncLiveIsland(force: true)

            prefetchAhead(from: index, gen: gen, preset: preset, store: store)
        } catch {
            guard gen == generation else { return }
            status = .failed("语音加载失败，点左侧重试")
        }
    }

    private func finishNaturally() {
        progressTask?.cancel()
        progressTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        activeMessageId = nil
        activeConvId = nil
        activeTitle = ""
        segments = []
        currentIndex = 0
        segmentProgress = 0
        status = .idle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        LiveBridge.endVoiceActivity()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startProgressLoop() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 70_000_000)
                guard let self, self.status == .playing, let p = self.audioPlayer else { continue }
                let dur = max(0.1, p.duration)
                self.segmentDuration = dur
                self.segmentElapsed = p.currentTime
                self.segmentProgress = min(1.0, max(0.0, p.currentTime / dur))
                self.syncLiveIsland(force: false)
            }
        }
    }

    func skipForward(seconds: Double = 15) {
        guard activeMessageId != nil else { return }
        if let p = audioPlayer, p.duration > 0 {
            let nextT = p.currentTime + seconds
            if nextT < p.duration - 0.3 {
                p.currentTime = nextT
                segmentElapsed = nextT
                segmentProgress = min(1.0, max(0.0, nextT / p.duration))
                updateNowPlayingInfo()
                syncLiveIsland(force: true)
                if status == .paused { resume() }
                return
            }
        }
        if currentIndex + 1 < segments.count {
            stepSegment(1)
        }
    }

    private func syncLiveIsland(force: Bool) {
        guard activeMessageId != nil, status != .idle else {
            LiveBridge.endVoiceActivity()
            return
        }
        LiveBridge.syncVoiceActivity(
            title: activeTitle,
            convId: activeConvId,
            snippet: currentSegmentText,
            progress: overallProgress,
            timeLabel: timeProgressLabel,
            isPaused: status == .paused,
            rateLabel: rateLabel,
            force: force
        )
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.audioPlayer === player else { return }
            let gen = self.generation
            let nextIdx = self.currentIndex + 1
            if nextIdx < self.segments.count, let store = self.activeStore {
                await self.playSegment(at: nextIdx, gen: gen, preset: AgyTtsVoicePreset.current(), store: store)
            } else {
                self.finishNaturally()
            }
        }
    }

    // MARK: 系统锁屏 / 控制中心 / 灵动岛 / 耳机线控

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.status == .playing || self.status == .loading { self.pause() } else { self.resume() }
            }
            return .success
        }
        cc.nextTrackCommand.isEnabled = true
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stepSegment(1) }
            return .success
        }
        cc.previousTrackCommand.isEnabled = true
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stepSegment(-1) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard activeMessageId != nil else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: activeTitle.isEmpty ? "AI 小镇语音播报" : activeTitle,
            MPMediaItemPropertyArtist: segments.count > 1 ? "第 \(currentIndex + 1)/\(segments.count) 段 · \(currentSegmentText)" : currentSegmentText,
            MPNowPlayingInfoPropertyPlaybackRate: status == .playing ? rate : 0.0,
        ]
        if segmentDuration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = segmentDuration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = segmentElapsed
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

// MARK: - 气泡极简原生语音播控条（收起为精确时长胶囊 · 点击展开单行滑轨 + 时间读数 + 倍速，彻底告别碎段号与重复小字）

struct AgyBubbleVoiceBar: View {
    @Environment(Store.self) private var store
    let messageId: String
    let text: String
    let chatTitle: String
    let convId: String?
    var compactIconOnly: Bool = false
    var prewarmedUrl: String = ""
    var prewarmedDuration: Double = 0

    @Bindable private var player = AgySpeechPlayer.shared

    private var isThisActive: Bool {
        player.activeMessageId == messageId && player.status != .idle
    }

    var body: some View {
        if isThisActive {
            expandedPlayerCard
        } else if compactIconOnly {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                player.toggle(messageId: messageId, text: text, title: chatTitle, convId: convId, store: store, prewarmedUrl: prewarmedUrl)
            } label: {
                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(T.sub)
                    .frame(width: 28, height: 28)
                    .background(T.incomingBubble, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("user-bubble-tts-btn")
            .accessibilityLabel("语音朗读此消息")
        } else {
            let secs = prewarmedDuration > 0.5 ? Int(prewarmedDuration.rounded()) : AgySpeechPlayer.estimateSeconds(for: text)
            let durLabel = AgySpeechPlayer.formatSeconds(secs)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                player.toggle(messageId: messageId, text: text, title: chatTitle, convId: convId, store: store, prewarmedUrl: prewarmedUrl)
            } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(T.ink)
                    Text("语音")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(T.ink)
                    Text(durLabel)
                        .font(.system(size: 12, weight: .regular).monospacedDigit())
                        .foregroundStyle(T.sub)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(T.incomingBubble, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bubble-tts-btn")
        }
    }

    private var expandedPlayerCard: some View {
        HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                player.toggle(messageId: messageId, text: text, title: chatTitle, convId: convId, store: store, prewarmedUrl: prewarmedUrl)
            } label: {
                ZStack {
                    Circle()
                        .fill(T.ink)
                        .frame(width: 30, height: 30)
                    switch player.status {
                    case .loading:
                        ProgressView()
                            .controlSize(.mini)
                            .tint(T.inkInverse)
                    case .playing:
                        Image(systemName: "pause.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(T.inkInverse)
                    case .paused, .idle:
                        Image(systemName: "play.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(T.inkInverse)
                            .offset(x: 1)
                    case .failed:
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(T.inkInverse)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tts-play-pause-btn")

            if case .failed(let errMsg) = player.status {
                Text(errMsg.isEmpty ? "加载失败，点左侧重试" : errMsg)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(T.coral)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if player.status == .loading && player.segmentDuration <= 0.1 {
                Text("正在加载语音…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(T.sub)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let prog = player.overallProgress
                    let thumbX = min(w - 4, max(4, w * prog))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 4)
                        Capsule()
                            .fill(T.ink)
                            .frame(width: max(4, w * prog), height: 4)
                        Circle()
                            .fill(T.ink)
                            .frame(width: 9, height: 9)
                            .position(x: thumbX, y: geo.size.height / 2)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { val in
                                let frac = min(1, max(0, val.location.x / w))
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                player.seek(toOverallFraction: frac)
                            }
                    )
                }
                .frame(height: 22)

                Text(player.timeProgressLabel)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(T.sub)
                    .fixedSize()
            }

            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                player.cycleRate()
            } label: {
                Text(player.rateLabel)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(T.ink)
                    .padding(.horizontal, 8)
                    .frame(height: 25)
                    .background(Color.primary.opacity(0.10), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tts-rate-btn")

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                player.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(T.sub)
                    .frame(width: 25, height: 25)
                    .background(Color.primary.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tts-stop-btn")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(T.incomingBubble, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tts-expanded-bar")
    }
}

// MARK: - 跨页 / 滚出视野顶栏悬浮迷你语音条（Telegram 同款单色胶囊播控）

struct AgyFloatingSpeechMiniBar: View {
    var onOpenConversation: ((String, String) -> Void)? = nil
    @Bindable private var player = AgySpeechPlayer.shared

    var body: some View {
        if player.isActive {
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if player.status == .playing || player.status == .loading {
                            player.pause()
                        } else {
                            player.resume()
                        }
                    } label: {
                        Group {
                            if player.status == .loading {
                                ProgressView().controlSize(.mini).tint(T.ink)
                            } else {
                                Image(systemName: player.status == .playing ? "pause.fill" : "play.fill")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(T.ink)
                            }
                        }
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.09), in: Circle())
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mini-tts-toggle")

                    Button {
                        if let cid = player.activeConvId, let onOpenConversation {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onOpenConversation(cid, player.activeTitle)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 5) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(T.ink)
                                Text(player.activeTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(T.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(player.timeProgressLabel)
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(T.sub)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        player.cycleRate()
                    } label: {
                        Text(player.rateLabel)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(T.ink)
                            .padding(.horizontal, 7.5)
                            .frame(height: 24)
                            .background(Color.primary.opacity(0.09), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        player.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(T.sub)
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mini-tts-close")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.primary.opacity(0.08))
                        Rectangle()
                            .fill(T.ink)
                            .frame(width: max(4, geo.size.width * player.overallProgress))
                    }
                }
                .frame(height: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mini-tts-bar")
        }
    }
}
