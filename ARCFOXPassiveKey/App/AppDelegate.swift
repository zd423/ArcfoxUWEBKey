import UIKit
import CoreBluetooth
import CoreLocation
import UserNotifications

/// 关键：App 被系统回收后，靠「蓝牙状态恢复」和「iBeacon 区域事件」两条路径重新拉起。
/// 这是 iOS 上唯一能让第三方 App 在不被用户点开的情况下获得执行机会的机制。
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        registerNotificationCategory()

        // 蓝牙中心被系统恢复：说明是后台 BLE 事件把我们拉起来的
        if launchOptions?[.bluetoothCentrals] != nil {
            PassiveKeyEngine.shared.markLaunchedBy(.bluetooth)
        }
        // 定位事件恢复（iBeacon 进出区域）
        if launchOptions?[.location] != nil {
            PassiveKeyEngine.shared.markLaunchedBy(.location)
        }
        PassiveKeyEngine.shared.start()
        return true
    }

    private func registerNotificationCategory() {
        let unlock = UNNotificationAction(
            identifier: "ACTION_UNLOCK",
            title: "打开极狐App",
            options: [.foreground]
        )
        let cat = UNNotificationCategory(
            identifier: "CAT_PROXIMITY",
            actions: [unlock],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    // 前台也展示通知，便于观察
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == "ACTION_UNLOCK" {
            ActionDispatcher.openOfficialApp()
        }
        completionHandler()
    }
}
