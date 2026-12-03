import Foundation
import UIKit
import UserNotifications

/// 触发动作层。
/// iOS 上第三方 App 拿不到官方钥匙的鉴权会话，也不存在 Android 那种
/// 把 ScanResult 注入官方 App BLE 栈的 exported service 机制。
/// 因此这里做的是「尽量接近无感」的降级闭环：
///   1) 判定靠近 -> 本地通知（带可操作按钮）
///   2) 直接 openURL 把官方 App 顶到前台，官方 App 在前台拿到全速 BLE 栈后自行完成解锁
final class ActionDispatcher {

    static let officialScheme = "BMSuperApp://"

    enum Launcher: String {
        case bluetooth = "蓝牙后台事件"
        case location = "定位后台事件"
        case user = "用户手动"
        case none = "-"
    }

    /// 本地通知：后台/锁屏状态下唯一能让用户立刻感知并一键进入官方 App 的手段。
    static func notifyNear(distance: Double) {
        let content = UNMutableNotificationContent()
        content.title = "已靠近车辆"
        content.body = String(format: "距离约 %.1f 米，点按打开极狐 App 完成解锁", distance)
        content.sound = .default
        content.categoryIdentifier = "CAT_PROXIMITY"

        let req = UNNotificationRequest(
            identifier: "near-\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req) { err in
            if let err {
                EventLog.shared.add("ACTION", "通知失败：\(err.localizedDescription)")
            } else {
                EventLog.shared.add("ACTION", "已发送靠近通知")
            }
        }
    }

    /// 预唤醒：在 preWakeDistance（默认 12 米）就开始尝试把官方 App 顶到前台。
    /// 纯 BLE 钥匙需要「手机与车建立 GATT 连接 → 鉴权 → 解锁」，建连要几秒；
    /// 提前唤醒能把这几秒藏进用户走路的时间里，从而消除罚站。
    /// 若本 App 处于后台且无用户交互，open 会被系统拒绝，此时退化为静默通知。
    static func preWake() {
        if UIApplication.shared.applicationState == .active {
            openOfficialApp()
        } else {
            let content = UNMutableNotificationContent()
            content.title = "已接近车辆"
            content.body = "点按打开极狐 App，让蓝牙钥匙提前连上车"
            content.sound = nil
            content.categoryIdentifier = "CAT_PROXIMITY"
            let req = UNNotificationRequest(
                identifier: "prewake-\(Int(Date().timeIntervalSince1970))",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
            EventLog.shared.add("ACTION", "预唤醒：后台无法直接唤起，已发提示通知")
        }
    }

    /// 把官方 App 唤到前台。
    /// 注意：iOS 不允许后台 App 直接把另一个 App 拉到前台，只有两种情形能成功：
    ///   - 本 App 处于前台/前台活跃状态；
    ///   - 用户点按了通知按钮（通知动作会把本 App 短暂前置，此时 open 生效）。
    /// 其余情形会失败，属于系统限制，代码无法绕过。
    @discardableResult
    static func openOfficialApp() -> Bool {
        guard let url = URL(string: officialScheme) else { return false }
        guard UIApplication.shared.canOpenURL(url) else {
            EventLog.shared.add("ACTION", "官方 App 未安装（无法响应 \(officialScheme)）")
            return false
        }
        UIApplication.shared.open(url, options: [:]) { ok in
            EventLog.shared.add("ACTION", ok ? "已唤起官方 App" : "唤起失败（需 App 处于前台或由通知触发）")
        }
        return true
    }
}
