import Foundation
import CoreLocation

/// iBeacon 管理器。
/// 分工：
/// - 区域监听 (startMonitoring) 可以在 App 被杀死后由系统重新拉起 —— 存活的基础。
/// - 区域测距 (startRangingBeacons) 才能连续拿到 accuracy / rssi —— 精度来源，
///   但后台只在进入区域后的短窗口内回调，因此进入即测距，掉出窗口靠 BLE 兜底。
final class BeaconManager: NSObject, CLLocationManagerDelegate {

    private let manager = CLLocationManager()
    private var region: CLBeaconRegion?

    var onSample: ((Observation) -> Void)?
    var onRegionEvent: ((String) -> Void)?
    var onAuth: ((CLAuthorizationStatus) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
    }

    func requestAuth() {
        manager.requestAlwaysAuthorization()
    }

    func start() {
        guard let uuid = ConfigStore.shared.validBeaconUUID else {
            EventLog.shared.add("BEACON", "beacon UUID 非法，跳过")
            return
        }
        let major = ConfigStore.shared.major.map { CLBeaconMajorValue($0) }
        let minor = ConfigStore.shared.minor.map { CLBeaconMinorValue($0) }

        let r: CLBeaconRegion
        if let major, let minor {
            r = CLBeaconRegion(uuid: uuid, major: major, minor: minor, identifier: "arcfox-vehicle")
        } else if let major {
            r = CLBeaconRegion(uuid: uuid, major: major, identifier: "arcfox-vehicle")
        } else {
            r = CLBeaconRegion(uuid: uuid, identifier: "arcfox-vehicle")
        }
        // 亮屏时也补一次状态判定，提高「走到车边掏手机」场景的命中率
        r.notifyEntryStateOnDisplay = true
        region = r

        manager.startMonitoring(for: r)
        manager.requestState(for: r)
        EventLog.shared.add("BEACON", "开始监听 \(uuid.uuidString)")
    }

    func stop() {
        if let region {
            manager.stopMonitoring(for: region)
            manager.stopRangingBeacons(in: region)
        }
        EventLog.shared.add("BEACON", "停止监听")
    }

    private func beginRanging(_ region: CLBeaconRegion) {
        manager.startRangingBeacons(in: region)
        EventLog.shared.add("BEACON", "开始测距")
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        onAuth?(s)
        EventLog.shared.add("BEACON", "定位授权=\(s.rawValue)")
        if s == .authorizedAlways || s == .authorizedWhenInUse {
            start()
        }
    }

    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        let s: String
        switch state {
        case .inside: s = "inside"
        case .outside: s = "outside"
        default: s = "unknown"
        }
        EventLog.shared.add("BEACON", "区域状态=\(s)")
        onRegionEvent?(s)
        // 进入区域立刻开测距（后台也允许这段短窗口）
        if state == .inside, let r = region as? CLBeaconRegion {
            beginRanging(r)
        }
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        EventLog.shared.add("BEACON", "进入区域")
        onRegionEvent?("enter")
        if let r = region as? CLBeaconRegion {
            beginRanging(r)
        }
        PassiveKeyEngine.shared.markLaunchedBy(.location)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        EventLog.shared.add("BEACON", "离开区域")
        onRegionEvent?("exit")
    }

    func locationManager(_ manager: CLLocationManager, didRange beacons: [CLBeacon], satisfying beaconConstraint: CLBeaconIdentityConstraint) {
        guard let b = beacons.first else { return }
        // accuracy < 0 表示测距无效
        guard b.accuracy > 0 else { return }

        // iBeacon 的 rssi 是 1 米参考功率换算后的值，直接用 accuracy 反推等效 RSSI 做融合
        let model = DistanceModel(calibration: ConfigStore.shared.calibration)
        let eqRSSI = model.calibration.txPowerAtOneMeter
            - 10 * model.calibration.pathLossExponent * log10(max(b.accuracy, 0.1))

        EventLog.shared.add(
            "BEACON",
            String(format: "accuracy %.2fm rssi %ld -> eq %.0f", b.accuracy, b.rssi, eqRSSI)
        )
        onSample?(Observation(source: .beacon, rssi: eqRSSI, distance: b.accuracy))
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        EventLog.shared.add("BEACON", "监听失败：\(error.localizedDescription)")
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        EventLog.shared.add("BEACON", "定位失败：\(error.localizedDescription)")
    }
}
