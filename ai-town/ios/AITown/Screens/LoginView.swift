import SwiftUI

struct LoginView: View {
    @Environment(Store.self) private var store
    @State private var server = UserDefaults.standard.string(forKey: "server") ?? ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field { case server, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    AppMark(size: 84)
                    Text("SymHost Cockpit").font(.largeTitle.weight(.bold))
                    Text("AI 小镇随身总控 · 多机会话、可插拔工作流与实时算力")
                        .font(.body).foregroundStyle(T.sub)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 56)

                VStack(spacing: 0) {
                    HStack {
                        Text("服务器").frame(width: 64, alignment: .leading).foregroundStyle(T.sub)
                        TextField("192.168.1.x:8886 或公网域名", text: $server)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($focus, equals: .server)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                            .accessibilityIdentifier("login-server")
                    }
                    .padding(.horizontal, T.pad).frame(height: 52)
                    Divider2()
                    HStack {
                        Text("密码").frame(width: 64, alignment: .leading).foregroundStyle(T.sub)
                        SecureField("网关访问密码（AITOWN_PASSWORD）", text: $password)
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(login)
                            .accessibilityIdentifier("login-password")
                    }
                    .padding(.horizontal, T.pad).frame(height: 52)
                }
                .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))

                VStack(spacing: 14) {
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline).foregroundStyle(.red)
                            .accessibilityIdentifier("login-error")
                    }
                    Button(action: login) {
                        ZStack {
                            if busy { ProgressView().tint(Color(.systemBackground)) } else { Text("登录").font(.headline) }
                        }
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .foregroundStyle(Color(.systemBackground))
                        .background(Color.primary.opacity(password.isEmpty ? 0.3 : 1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(password.isEmpty || busy)
                    .accessibilityIdentifier("login-submit")

                    Button("先看演示") { store.enterDemo() }
                        .font(.body.weight(.medium))
                        .accessibilityIdentifier("login-demo")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Hint(symbol: "wifi", text: "同一局域网 Wi-Fi 下自动直连 Mac 网关，出门自动切公网地址。")
                    Hint(symbol: "lock", text: "登录只做一次，凭证存在这台手机的钥匙串里，密码本身不保存。")
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg.ignoresSafeArea())
    }

    private func login() {
        guard !password.isEmpty, !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try await store.login(server: server, password: password)
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

private struct Hint: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(T.sub).frame(width: 18)
            Text(text).font(.footnote).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AppMark: View {
    var size: CGFloat
    var body: some View {
        let r = size * 0.225
        ZStack {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.11))
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.8))
            Image("mac-studio")
                .resizable()
                .scaledToFit()
                .padding(size * 0.14)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
