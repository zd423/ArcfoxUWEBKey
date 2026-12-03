import Foundation
import CoreBluetooth

/// 可持久化配置：目标 UUID、标定参数、触发动作。
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    private let d = UserDefaults.standard

    /// 车辆广播候选 UUID。
    /// 来源：对极狐 iOS 3.4.36 (com.bxbe.arcfox) 主二进制与 TKDigitalKey 框架的静态提取。
    /// 实测后把不相关的删掉，只留真正在锁车状态持续广播的那一个。
    static let candidateServiceUUIDs: [String] = [
        // 实测确认（2026-12 现场嗅探，车辆名 K4RZ111509）：
        // 车端锁车状态持续广播的 128 位 service UUID，同时出现在 TKDigitalKey.framework
        // 的 UUID 常量簇里，与瓶钵（trustkernel）数字钥匙协议的车辆侧 UUID 一致。
        "0D0C0B0A-0908-0706-0504-030201001000",
        "7E0A040C-EAA5-4081-876C-9B8B576D079E",
        "2F234454-CF6D-4A0F-ADF2-F4911BA9FFA6",
        "A1242C5F-C8C8-4B74-838E-7E478BA0B887",
        "FDA50693-A4E2-4FB1-AFCF-C6EB07641111",
        "E2C56DB5-DFFB-48D2-B060-D0F5A71096E0",
        "25A48245-B34B-4ED4-8F63-41390D31B277",
    ]

    static let candidateBeaconUUIDs: [String] = [
        "2F234454-CF6D-4A0F-ADF2-F4911BA9FFA6",
        "FDA50693-A4E2-4FB1-AFCF-C6EB07641111",
        "E2C56DB5-DFFB-48D2-B060-D0F5A71096E0",
        "7E0A040C-EAA5-4081-876C-9B8B576D079E",
    ]

    @Published var serviceUUIDs: [String] {
        didSet { d.set(serviceUUIDs, forKey: "serviceUUIDs") }
    }
    /// 车辆广播名（实测：K4RZ111509）。
    /// 同型号车队会共用同一个 service UUID，靠名字做二次甄别；
    /// 后台包常常不带 local name，那种情况下不参与过滤（UUID 已经筛过一层）。
    @Published var targetName: String {
        didSet { d.set(targetName, forKey: "targetName") }
    }

    @Published var beaconUUID: String {
        didSet { d.set(beaconUUID, forKey: "beaconUUID") }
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
        serviceUUIDs = d.stringArray(forKey: "serviceUUIDs") ?? [Self.candidateServiceUUIDs[0]]
        targetName = d.string(forKey: "targetName") ?? "K4RZ111509"
        beaconUUID = d.string(forKey: "beaconUUID") ?? "2F234454-CF6D-4A0F-ADF2-F4911BA9FFA6"
        major = d.object(forKey: "major") as? Int
        minor = d.object(forKey: "minor") as? Int
        calibration = Calibration.decode(d.string(forKey: "calibration")) ?? Calibration()
        enableBLE = d.object(forKey: "enableBLE") as? Bool ?? true
        enableBeacon = d.object(forKey: "enableBeacon") as? Bool ?? true
        notifyOnNear = d.object(forKey: "notifyOnNear") as? Bool ?? true
        autoOpenOnNear = d.object(forKey: "autoOpenOnNear") as? Bool ?? false
    }

    var validServiceUUIDs: [CBUUID] {
        serviceUUIDs.compactMap { CBUUID(string: $0) }
    }
    var validBeaconUUID: UUID? {
        UUID(uuidString: beaconUUID)
    }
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
