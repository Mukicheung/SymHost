import BackgroundTasks
import SwiftUI
import UIKit
import UserNotifications

/// 原生界面方向总控：
/// - 默认锁死 `.portrait`，确保工作台、机房、审片首页与竖屏短视频 100% 保持竖屏；
/// - 进入横屏成片审片播放器时放开横竖屏，并支持通过 `UIWindowScene.GeometryPreferences.iOS`
///   在开启系统竖排方向锁定时依然一键真横屏 / 切回竖屏。
@MainActor
final class OrientationManager {
    static let shared = OrientationManager()

    private(set) var mask: UIInterfaceOrientationMask = .portrait

    private init() {}

    /// 当前窗口是否处于横屏几何形态
    var isCurrentlyLandscape: Bool {
        if let ws = activeWindowScene {
            return ws.effectiveGeometry.interfaceOrientation.isLandscape
        }
        return false
    }

    /// 放开横屏与竖屏（允许重力感应自动切换，也允许手动按钮切换）
    func allowLandscape() {
        mask = [.portrait, .landscapeLeft, .landscapeRight]
        notifySupportedOrientationsChanged()
    }

    /// 允许横屏并强制旋转至横屏（无视控制中心竖排方向锁定）
    func rotateToLandscape(_ target: UIInterfaceOrientationMask = .landscapeRight) {
        mask = [.portrait, .landscapeLeft, .landscapeRight]
        notifySupportedOrientationsChanged()
        requestGeometryUpdate(target)
    }

    /// 切回竖屏；`lock = true` 时重新锁死竖屏（退出横屏播放器时使用）
    func rotateToPortrait(lock: Bool = false) {
        if lock {
            mask = .portrait
        } else {
            mask = [.portrait, .landscapeLeft, .landscapeRight]
        }
        notifySupportedOrientationsChanged()
        requestGeometryUpdate(.portrait)
    }

    private var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    private func notifySupportedOrientationsChanged() {
        guard let ws = activeWindowScene else { return }
        for window in ws.windows {
            var vc = window.rootViewController
            while let current = vc {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                vc = current.presentedViewController
            }
        }
    }

    private func requestGeometryUpdate(_ orientations: UIInterfaceOrientationMask) {
        guard let ws = activeWindowScene else { return }
        let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: orientations)
        ws.requestGeometryUpdate(prefs) { _ in }
    }
}

/// 挂接至 `AITownApp` 的 UIKit AppDelegate：
/// 1) 在 `didFinishLaunchingWithOptions` 返回前严格单次注册 `BGTaskScheduler` 与 `UNUserNotificationCenterDelegate`（杜绝通知唤醒时 SwiftUI `App.init()` 晚注册或重入触发 `NSInternalInconsistencyException` 闪退）；
/// 2) 向系统声明当前允许的屏幕方向掩码。
final class AITownAppDelegate: NSObject, UIApplicationDelegate {
    private static var didRegisterLaunchHandlers = false

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        Notifier.registerCategories()
        if !Self.didRegisterLaunchHandlers {
            Self.didRegisterLaunchHandlers = true
            BGTaskScheduler.shared.register(forTaskWithIdentifier: "com.example.aitown.refresh", using: nil) { task in
                guard let refreshTask = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                AITownApp.backgroundRefresh(refreshTask)
            }
        }
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.mask
    }
}
