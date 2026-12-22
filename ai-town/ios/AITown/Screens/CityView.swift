import SwiftUI
import WebKit

/// 全景小镇：直接打开小镇自己的 3D 网页（只读展示），登录凭证用 cookie 带过去
struct CityView: View {
    @Environment(Store.self) private var store
    var query: String
    @State private var url: URL?
    @State private var loading = true
    @State private var failed: String?

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            if store.demo {
                VStack(spacing: 14) {
                    Image(systemName: "building.2").font(.system(size: 54, weight: .thin)).foregroundStyle(T.sub)
                    Text("全景小镇").font(.title3.weight(.semibold))
                    Text("演示模式里不连小镇。登录后这里直接打开小镇的 3D 全景，能拖动、缩放、点员工看详情。")
                        .font(.subheadline).foregroundStyle(T.sub).multilineTextAlignment(.center).padding(.horizontal, 40)
                }
                .accessibilityIdentifier("city-web")
            } else if let url {
                TownWeb(url: url, token: store.backend.token, loading: $loading, failed: $failed)
                    .ignoresSafeArea(edges: .bottom)
                    .accessibilityIdentifier("city-web")
            }
            if loading && failed == nil && !store.demo { ProgressView("正在打开小镇…").font(.subheadline) }
            if let failed {
                EmptyState(symbol: "building.2", title: "小镇没打开", detail: failed)
            }
        }
        .navigationTitle("全景小镇")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { url = await store.backend.webURL(query) }
    }
}

struct TownWeb: UIViewRepresentable {
    var url: URL
    var token: String?
    @Binding var loading: Bool
    @Binding var failed: String?

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = false
        load(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    private func load(_ web: WKWebView) {
        guard let token, let host = url.host else { web.load(URLRequest(url: url)); return }
        var props: [HTTPCookiePropertyKey: Any] = [.name: "town_auth", .value: token, .domain: host, .path: "/",
                                                   .expires: Date(timeIntervalSinceNow: 86400 * 30)]
        if url.scheme == "https" { props[.secure] = "TRUE" }
        if let c = HTTPCookie(properties: props) {
            web.configuration.websiteDataStore.httpCookieStore.setCookie(c) {
                var req = URLRequest(url: url)
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                web.load(req)
            }
        } else {
            web.load(URLRequest(url: url))
        }
    }

    final class Coord: NSObject, WKNavigationDelegate {
        var parent: TownWeb
        init(_ p: TownWeb) { parent = p }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { parent.loading = false }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false; parent.failed = error.localizedDescription
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.loading = false; parent.failed = "连不上小镇网页"
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if let r = navigationResponse.response as? HTTPURLResponse, r.statusCode == 401 {
                parent.failed = "登录过期了，回设置里重新登录"
                return .cancel
            }
            return .allow
        }
    }
}
