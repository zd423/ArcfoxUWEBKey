import Foundation
import CoreBluetooth

/// 可持久化配置：目标 UUID、标定参数、触发动作。
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    private let d = UserDefaults.standard

    /// 唯一目标 UUID：车端锁车状态持续广播的 128 位 service UUID。
    /// 实测确认（2026-12 现场嗅探，车辆名 K4RZ111509，锁车 -76 dBm）；
    /// 同一串出现在 TKDigitalKey.framework 的 UUID 常量簇（二进制偏移 829008），
    /// 即瓶钵（trustkernel）数字钥匙协议的车辆侧 UUID。BLE 与 iBeacon 通道共用它。
    static let targetServiceUUID = "0D0C0B0A-0908-0706-0504-030201001000"

    /// 车辆广播名（实测：K4RZ111509）。
    /// 同型号车队会共用同一个 service UUID，靠名字做二次甄别；
    /// 后台包常常不带 local name，那种情况下不参与过滤（UUID 已经筛过一层）。
    @Published var targetName: String {
        didSet { d.set(targetName, forKey: "targetName") }
    }

    @Published var major: Int? {
        didSet { d.set(major, forKey: "major") }
    }
    @Published var minor: Int? {
        didSet { d.set(minor, forKey: "minor") }
    }
    @Published var calibration: Calibration {
        didSet { d.set(calibration.encoded, forKey: "calibration") }
    }
    @Published var enableBLE: Bool {
        didSet { d.set(enableBLE, forKey: "enableBLE") }
    }
    @Published var enableBeacon: Bool {
        didSet { d.set(enableBeacon, forKey: "enableBeacon") }
    }
    @Published var notifyOnNear: Bool {
        didSet { d.set(notifyOnNear, forKey: "notifyOnNear") }
    }
    @Published var autoOpenOnNear: Bool {
        didSet { d.set(autoOpenOnNear, forKey: "autoOpenOnNear") }
    }

    private init() {
        targetName = d.string(forKey: "targetName") ?? "K4RZ111509"
        major = d.object(forKey: "major") as? Int
        minor = d.object(forKey: "minor") as? Int
        calibration = Calibration.decode(d.string(forKey: "calibration")) ?? Calibration()
        enableBLE = d.object(forKey: "enableBLE") as? Bool ?? true
        enableBeacon = d.object(forKey: "enableBeacon") as? Bool ?? true
        notifyOnNear = d.object(forKey: "notifyOnNear") as? Bool ?? true
        autoOpenOnNear = d.object(forKey: "autoOpenOnNear") as? Bool ?? false
    }

    /// BLE 扫描过滤用的 service UUID。后台扫描必须带 service 过滤，否则系统一包都不给。
    var validServiceUUIDs: [CBUUID] { [CBUUID(string: Self.targetServiceUUID)] }
    /// iBeacon 区域用的 UUID，与 BLE 通道共用同一个目标值。
    var validBeaconUUID: UUID? { UUID(uuidString: Self.targetServiceUUID) }
}

/// 对数距离路径损耗模型参数：RSSI(d) = txPower - 10 * n * log10(d)
struct Calibration: Codable, Equatable {
    // 默认值按实车实测收敛：车端广播功率明显低于普通 BLE 设备（站在车旁只有 -76 dBm 左右）。
    var txPowerAtOneMeter: Double = -72
    var pathLossExponent: Double = 2.2
    // 由上面两个值换算：3 米 ≈ -82.5 dBm，1.5 米 ≈ -76 dBm
    var nearRSSI: Double = -82.5
    var immediateRSSI: Double = -76
    var nearHysteresis: Double = 6
    var nearDistance: Double = 3.0
    /// 预唤醒距离：进入这个范围就先把官方 App 顶到前台，让它的 BLE 栈提前连上车。
    /// 这是纯 BLE 钥匙场景下最有效的一招 —— 用户走到车边时官方 App 已经连好了。
    var preWakeDistance: Double = 12.0

    var encoded: String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func decode(_ s: String?) -> Calibration? {
        guard let s, let data = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Calibration.self, from: data)
    }
}
