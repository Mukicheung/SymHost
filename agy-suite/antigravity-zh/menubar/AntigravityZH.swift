import Cocoa
import Foundation

struct EngineStatus: Decodable {
    let enabled: Bool
    let autoTakeover: Bool
    let antigravityRunning: Bool
    let antigravityHasDebugPort: Bool
    let cdpConnected: Bool
    let cdpPort: Int
    let attachedCount: Int
    let translatedNodes: Int
    let translatedAttrs: Int
    let dictCount: Int
    let patternCount: Int
    let customDictPath: String
    let untranslatedPath: String
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var engineProcess: Process?
    private var pollTimer: Timer?
    private var currentStatus: EngineStatus?

    private let bundleId = "io.opensource.antigravity-zh"
    private var apiBase: String {
        let port = ProcessInfo.processInfo.environment["AGY_ZH_API_PORT"] ?? "18923"
        return "http://127.0.0.1:\(port)"
    }

    // 优先使用 App Bundle 内部 Contents/Resources（保证拖入 /Applications 或任意目录 100% 独立运行），回退才找源码目录
    private lazy var projectRoot: String = {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["AGY_ZH_ROOT"],
           fm.fileExists(atPath: envRoot + "/engine/server.mjs") {
            return envRoot
        }
        if let resPath = Bundle.main.resourcePath,
           fm.fileExists(atPath: resPath + "/engine/server.mjs") {
            return resPath
        }
        let bundleURL = URL(fileURLWithPath: Bundle.main.bundlePath)
        let candidate = bundleURL.deletingLastPathComponent().deletingLastPathComponent().path
        if fm.fileExists(atPath: candidate + "/engine/server.mjs") {
            return candidate
        }
        let cwd = fm.currentDirectoryPath
        if fm.fileExists(atPath: cwd + "/engine/server.mjs") {
            return cwd
        }
        return Bundle.main.resourcePath ?? candidate
    }()

    private let logPath = NSHomeDirectory() + "/Library/Logs/antigravity-zh.log"
    private let menubarLogPath = NSHomeDirectory() + "/Library/Logs/antigravity-zh-menubar.log"
    private let launchAgentLabel = "io.opensource.antigravity-zh"
    private var launchAgentPath: String {
        NSHomeDirectory() + "/Library/LaunchAgents/\(launchAgentLabel).plist"
    }

    // Menu items
    private let statusHeaderItem = NSMenuItem(title: "状态：正在连接引擎...", action: nil, keyEquivalent: "")
    private let dictInfoItem = NSMenuItem(title: "词库：加载中...", action: nil, keyEquivalent: "")
    private let toggleLangItem = NSMenuItem(title: "启用中文界面（0 秒热切）", action: #selector(toggleLanguage), keyEquivalent: "t")
    private let takeoverItem = NSMenuItem(title: "立即重启 Antigravity 并接管汉化", action: #selector(takeoverApp), keyEquivalent: "r")
    private let autoTakeoverItem = NSMenuItem(title: "冷启动自动接管", action: #selector(toggleAutoTakeover), keyEquivalent: "")
    private let reloadDictItem = NSMenuItem(title: "重载词库", action: #selector(reloadDict), keyEquivalent: "")
    private let openCustomDictItem = NSMenuItem(title: "编辑自定义词库 (custom.json)", action: #selector(openCustomDict), keyEquivalent: "")
    private let openUntranslatedItem = NSMenuItem(title: "查看待补词条 (untranslated.json)", action: #selector(openUntranslated), keyEquivalent: "")
    private let openProjectItem = NSMenuItem(title: "打开词库与引擎目录", action: #selector(openProjectFolder), keyEquivalent: "")
    private let openLogItem = NSMenuItem(title: "查看运行日志", action: #selector(openLog), keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "退出反重力汉化", action: #selector(quitApp), keyEquivalent: "q")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let myPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        if running.contains(where: { $0.processIdentifier != myPid }) {
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.accessory)
        setupStatusBar()
        ensureEngineRunning()
        refreshStatus()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        if let url = URL(string: apiBase + "/shutdown") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 0.8
            let sem = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
            _ = sem.wait(timeout: .now() + 0.8)
        }
        if let proc = engineProcess, proc.isRunning {
            proc.terminate()
        }
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusButtonTitle("译")

        let menu = NSMenu()
        menu.delegate = self
        statusHeaderItem.isEnabled = false
        dictInfoItem.isEnabled = false

        toggleLangItem.target = self
        takeoverItem.target = self
        autoTakeoverItem.target = self
        reloadDictItem.target = self
        openCustomDictItem.target = self
        openUntranslatedItem.target = self
        openProjectItem.target = self
        openLogItem.target = self
        launchAtLoginItem.target = self
        quitItem.target = self

        menu.addItem(statusHeaderItem)
        menu.addItem(dictInfoItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(toggleLangItem)
        menu.addItem(takeoverItem)
        menu.addItem(autoTakeoverItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(reloadDictItem)
        menu.addItem(openCustomDictItem)
        menu.addItem(openUntranslatedItem)
        menu.addItem(openProjectItem)
        menu.addItem(openLogItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(quitItem)

        statusItem.menu = menu
        launchAtLoginItem.state = FileManager.default.fileExists(atPath: launchAgentPath) ? .on : .off
    }

    func menuWillOpen(_ menu: NSMenu) {
        launchAtLoginItem.state = FileManager.default.fileExists(atPath: launchAgentPath) ? .on : .off
        refreshStatus()
    }

    private func updateStatusButtonTitle(_ text: String) {
        DispatchQueue.main.async {
            if let button = self.statusItem.button {
                button.title = text
                button.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
                button.toolTip = "Antigravity 中文汉化"
            }
        }
    }

    private func collectVersionedNodeBins(in parentDir: String, subPath: String) -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: parentDir) else { return [] }
        return entries.sorted().reversed().map { "\(parentDir)/\($0)/\(subPath)" }
    }

    private func findNodeBinary() -> String {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        if let envNode = ProcessInfo.processInfo.environment["AGY_NODE_BIN"],
           fm.isExecutableFile(atPath: envNode) {
            return envNode
        }

        var candidates: [String] = []
        candidates.append(contentsOf: collectVersionedNodeBins(in: home + "/.local/share/mise/installs/node", subPath: "bin/node"))
        candidates.append(contentsOf: collectVersionedNodeBins(in: home + "/.nvm/versions/node", subPath: "bin/node"))
        candidates.append(contentsOf: collectVersionedNodeBins(in: home + "/.local/share/fnm/node-versions", subPath: "installation/bin/node"))
        candidates.append(contentsOf: collectVersionedNodeBins(in: home + "/Library/Application Support/fnm/node-versions", subPath: "installation/bin/node"))
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            home + "/.local/share/mise/shims/node",
            home + "/.nvm/current/bin/node",
            home + "/.fnm/current/bin/node",
            home + "/.volta/bin/node"
        ])
        if let brewOpts = try? fm.contentsOfDirectory(atPath: "/opt/homebrew/opt") {
            for item in brewOpts.sorted().reversed() where item.hasPrefix("node") {
                candidates.append("/opt/homebrew/opt/\(item)/bin/node")
            }
        }

        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        return "/usr/bin/env"
    }

    private func ensureEngineRunning() {
        request(method: "GET", path: "/status") { [weak self] data in
            guard let self = self else { return }
            if data != nil { return }
            self.startEngineProcess()
        }
    }

    private func startEngineProcess() {
        if let proc = engineProcess, proc.isRunning { return }
        let nodeBin = findNodeBinary()
        let proc = Process()
        let serverScript = "\(projectRoot)/engine/server.mjs"
        if nodeBin == "/usr/bin/env" {
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            proc.arguments = ["node", serverScript]
        } else {
            proc.executableURL = URL(fileURLWithPath: nodeBin)
            proc.arguments = [serverScript]
        }
        proc.currentDirectoryURL = URL(fileURLWithPath: projectRoot)

        var env = ProcessInfo.processInfo.environment
        env["AGY_ZH_ROOT"] = projectRoot
        proc.environment = env

        let logDir = (logPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            proc.standardOutput = handle
            proc.standardError = handle
        }

        do {
            try proc.run()
            self.engineProcess = proc
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.refreshStatus()
            }
        } catch {
            DispatchQueue.main.async {
                self.statusHeaderItem.title = "状态：引擎启动失败（请确认已安装 Node.js 20+）"
            }
        }
    }

    private func request(method: String, path: String, timeout: TimeInterval = 2.0, completion: @escaping (Data?) -> Void) {
        guard let url = URL(string: apiBase + path) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        URLSession.shared.dataTask(with: req) { data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                completion(data)
            } else {
                completion(nil)
            }
        }.resume()
    }

    private func refreshStatus() {
        request(method: "GET", path: "/status") { [weak self] data in
            guard let self = self else { return }
            guard let data = data, let status = try? JSONDecoder().decode(EngineStatus.self, from: data) else {
                DispatchQueue.main.async {
                    self.statusHeaderItem.title = "状态：引擎未连接，正在拉起..."
                    self.updateStatusButtonTitle("译")
                }
                self.startEngineProcess()
                return
            }
            self.currentStatus = status
            DispatchQueue.main.async {
                self.applyStatusToUI(status)
            }
        }
    }

    private func applyStatusToUI(_ s: EngineStatus) {
        // 仅当 CDP 真实接管且启用汉化时显示勾号，绝不在未接管时空切假勾号
        toggleLangItem.state = (s.cdpConnected && s.enabled) ? .on : .off
        autoTakeoverItem.state = s.autoTakeover ? .on : .off
        dictInfoItem.title = "词库：\(s.dictCount) 词条 · \(s.patternCount) 动态规则"

        if s.cdpConnected {
            if s.enabled {
                let total = s.translatedNodes + s.translatedAttrs
                statusHeaderItem.title = "状态：已汉化（\(s.attachedCount) 窗口 · 实时 \(total) 处）"
                toggleLangItem.title = "启用中文界面（0 秒热切）"
                updateStatusButtonTitle("中")
            } else {
                statusHeaderItem.title = "状态：已接管（当前显示英文原版）"
                toggleLangItem.title = "启用中文界面（0 秒热切）"
                updateStatusButtonTitle("EN")
            }
            takeoverItem.title = "重新连接 / 重启 Antigravity"
        } else if s.antigravityRunning {
            statusHeaderItem.title = "状态：Antigravity 运行中（未带调试端口）"
            toggleLangItem.title = "启用中文界面（需重启接管客户端）"
            takeoverItem.title = "立即重启 Antigravity 并接管汉化"
            updateStatusButtonTitle("译")
        } else {
            statusHeaderItem.title = "状态：等待 Antigravity 启动"
            toggleLangItem.title = "启用中文界面并启动 Antigravity"
            takeoverItem.title = "以中文汉化模式启动 Antigravity"
            updateStatusButtonTitle("译")
        }
    }

    @objc private func toggleLanguage() {
        // 若尚未接管 CDP，主动弹窗引导一键重启/启动并接管，杜绝空切假勾号
        if currentStatus?.cdpConnected != true {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            if currentStatus?.antigravityRunning == true {
                alert.messageText = "需要重启 Antigravity 以启用无损中文界面"
                alert.informativeText = "当前运行中的 Antigravity 未携带本地调试端口。点击下方按钮将优雅通知客户端退出并以中文汉化模式重新打开（不修改任何官方安装包文件）。"
                alert.addButton(withTitle: "立即优雅重启并汉化")
            } else {
                alert.messageText = "当前未检测到运行中的 Antigravity"
                alert.informativeText = "是否立即以无损中文汉化模式启动 Google Antigravity 客户端？"
                alert.addButton(withTitle: "立即启动并汉化")
            }
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn {
                return
            }
            request(method: "POST", path: "/enable") { [weak self] _ in
                self?.request(method: "POST", path: "/takeover", timeout: 22.0) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self?.refreshStatus()
                    }
                }
            }
            return
        }

        request(method: "POST", path: "/toggle") { [weak self] _ in
            self?.refreshStatus()
        }
    }

    @objc private func takeoverApp() {
        if currentStatus?.antigravityRunning == true {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "确认优雅重启 Antigravity 并接管汉化？"
            alert.informativeText = "这会通知当前 Antigravity 保存状态并退出，随后以无损 CDP 调试模式重新打开（不改动任何官方安装包文件）。"
            alert.addButton(withTitle: "立即重启并汉化")
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn {
                return
            }
        }
        request(method: "POST", path: "/takeover", timeout: 22.0) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self?.refreshStatus()
            }
        }
    }

    @objc private func toggleAutoTakeover() {
        request(method: "POST", path: "/auto-takeover/toggle") { [weak self] _ in
            self?.refreshStatus()
        }
    }

    @objc private func reloadDict() {
        request(method: "POST", path: "/reload") { [weak self] _ in
            self?.refreshStatus()
        }
    }

    @objc private func openCustomDict() {
        let path = currentStatus?.customDictPath ?? (NSHomeDirectory() + "/.config/antigravity-zh/custom.json")
        if !FileManager.default.fileExists(atPath: path) {
            let dir = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? "{\n  \"_comment\": \"在此添加自定义翻译，保存后点击菜单栏「重载词库」生效\"\n}\n".write(toFile: path, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func openUntranslated() {
        let path = currentStatus?.untranslatedPath ?? (NSHomeDirectory() + "/.config/antigravity-zh/untranslated.json")
        if !FileManager.default.fileExists(atPath: path) {
            let dir = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? "[]\n".write(toFile: path, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func openProjectFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: projectRoot))
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: logPath))
    }

    // 原生 PropertyListSerialization 读写开机自启配置：
    // 1) 自动对任意含空格、& 的路径做严格 XML 转义
    // 2) 随 App 当前所在位置（如 /Applications/AntigravityZH.app）动态绑定可执行路径
    // 3) 取消开机自启时仅移除 plist，绝不调用 launchctl bootout 自杀终止当前正在运行的菜单栏进程
    @objc private func toggleLaunchAtLogin() {
        let fm = FileManager.default
        if fm.fileExists(atPath: launchAgentPath) {
            try? fm.removeItem(atPath: launchAgentPath)
            launchAtLoginItem.state = .off
            return
        }

        guard let execPath = Bundle.main.executablePath else { return }
        let laDir = (launchAgentPath as NSString).deletingLastPathComponent
        let logDir = (menubarLogPath as NSString).deletingLastPathComponent
        try? fm.createDirectory(atPath: laDir, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: logDir, withIntermediateDirectories: true)

        let nodeBin = findNodeBinary()
        let nodeDir = nodeBin == "/usr/bin/env" ? "/opt/homebrew/bin" : (nodeBin as NSString).deletingLastPathComponent
        let plistDict: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [execPath],
            "WorkingDirectory": projectRoot,
            "EnvironmentVariables": [
                "HOME": NSHomeDirectory(),
                "AGY_ZH_ROOT": projectRoot,
                "PATH": "\(nodeDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            ],
            "RunAtLoad": true,
            "KeepAlive": false,
            "StandardOutPath": menubarLogPath,
            "StandardErrorPath": menubarLogPath
        ]

        if let xmlData = try? PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0) {
            try? xmlData.write(to: URL(fileURLWithPath: launchAgentPath), options: .atomic)
        }
        launchAtLoginItem.state = fm.fileExists(atPath: launchAgentPath) ? .on : .off
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
