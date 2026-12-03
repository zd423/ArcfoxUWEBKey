import Foundation
import CoreBluetooth
import CoreLocation
import UIKit
import UserNotifications

/// 总控：融合 BLE 与 iBeacon 两路观测，跑状态机，触发动作。
final class PassiveKeyEngine: ObservableObject {

    static let shared = PassiveKeyEngine()

    // MARK: - 对外状态

    @Published private(set) var proximity: ProximityState = .unknown
    @Published private(set) var smoothedRSSI: Double = 0
    @Published private(set) var distance: Double = -1
    @Published private(set) var lastSampleAt: Date?
    @Published private(set) var bleState: String = "-"
    @Published private(set) var beaconAuth: String = "-"
    @Published private(set) var launchReason: ActionDispatcher.Launcher = .none
    @Published private(set) var running = false
    @Published private(set) var bleSamples = 0
    @Published private(set) var beaconSamples = 0

    // MARK: - 组件

    private let scanner = BleScanner()
    private let beacon = BeaconManager()
    private let log = EventLog.shared
    private lazy var fsm = ProximityStateMachine(debounce: 3)

    private var staleTimer: Timer?
    private var lastDispatchAt: Date = .distantPast
    private let dispatchCooldown: TimeInterval = 20
    /// 预唤醒只触发一次，远离到 1.6 倍门限后才重新武装，避免反复拉起官方 App。
    private var preWakeArmed = true

    private init() {}

    // MARK: - 生命周期

    func markLaunchedBy(_ l: ActionDispatcher.Launcher) {
        launchReason = l
        log.add("ENGINE", "启动来源：\(l.rawValue)")
    }

    func requestPermissions() async {
        beacon.requestAuth()
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        log.add("ENGINE", "通知授权=\(granted)")
    }

    func start() {
        guard !running else { return }
        running = true

        fsm.onTransition = { [weak self] old, new in
            self?.handleTransition(from: old, to: new)
        }

        scanner.onStateChange = { [weak self] s in
            self?.bleState = Self.describe(s)
        }
        scanner.onSample = { [weak self] obs in
            guard let self else { return }
            self.bleSamples += 1
            self.apply(obs)
        }
        beacon.onAuth = { [weak self] s in
            self?.beaconAuth = Self.describe(s)
        }
        beacon.onSample = { [weak self] obs in
            guard let self else { return }
            self.beaconSamples += 1
            self.apply(obs)
        }

        if ConfigStore.shared.enableBLE { scanner.start() }
        if ConfigStore.shared.enableBeacon { beacon.start() }

        // 自愈：长时间没有样本时重启扫描（后台被节流的典型表现）
        staleTimer?.invalidate()
        staleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.healthCheck()
        }
        log.add("ENGINE", "引擎已启动")
    }

    func restart() {
        scanner.stop()
        beacon.stop()
        fsm.reset()
        preWakeArmed = true
        proximity = .unknown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if ConfigStore.shared.enableBLE { self.scanner.start() }
            if ConfigStore.shared.enableBeacon { self.beacon.start() }
        }
    }

    private func healthCheck() {
        guard let last = lastSampleAt else {
            log.add("ENGINE", "从未收到样本，重启扫描")
            restart()
            return
        }
        if Date().timeIntervalSince(last) > 60 {
            log.add("ENGINE", String(format: "样本已中断 %.0f 秒，重启扫描", Date().timeIntervalSince(last)))
            restart()
        }
    }

    // MARK: - 数据处理

    /// 两路观测融合：近期以 iBeacon 为准（accuracy 更贴近真实距离），否则用 BLE 平滑值。
    private func apply(_ obs: Observation) {
        let c = ConfigStore.shared.calibration
        let model = DistanceModel(calibration: c)

        smoothedRSSI = obs.rssi
        distance = obs.source == .beacon ? obs.distance : model.distance(forRSSI: obs.rssi)
        lastSampleAt = obs.time

        fsm.update(rssi: obs.rssi, calibration: c)
        if proximity != fsm.state {
            DispatchQueue.main.async { self.proximity = self.fsm.state }
        }

        // 预唤醒：距离进入 preWakeDistance（默认 12 米）就提前拉起官方 App，把建连时间藏进走路过程
        let wake = c.preWakeDistance
        if distance > 0 && distance <= wake {
            if preWakeArmed {
                preWakeArmed = false
                if ConfigStore.shared.notifyOnNear || ConfigStore.shared.autoOpenOnNear {
                    ActionDispatcher.preWake()
                }
            }
        } else if distance > wake * 1.6 {
            preWakeArmed = true
        }
    }

    private func handleTransition(from old: ProximityState, to new: ProximityState) {
        log.add("FSM", "\(old.display) -> \(new.display)  rssi=\(Int(smoothedRSSI))  d=\(String(format: "%.1f", distance))m")
        DispatchQueue.main.async { self.proximity = new }

        guard new == .near || new == .immediate else { return }
        // 冷却，防止在门口来回走触发刷屏
        guard Date().timeIntervalSince(lastDispatchAt) > dispatchCooldown else { return }
        lastDispatchAt = Date()

        if ConfigStore.shared.notifyOnNear {
            ActionDispatcher.notifyNear(distance: distance)
        }
        if ConfigStore.shared.autoOpenOnNear {
            ActionDispatcher.openOfficialApp()
        }
    }

    // MARK: - 描述

    private static func describe(_ s: CBManagerState) -> String {
        switch s {
        case .poweredOn: return "已开启"
        case .poweredOff: return "已关闭"
        case .unauthorized: return "未授权"
        case .unsupported: return "不支持"
        case .resetting: return "重置中"
        default: return "未知"
        }
    }

    private static func describe(_ s: CLAuthorizationStatus) -> String {
        switch s {
        case .authorizedAlways: return "始终允许"
        case .authorizedWhenInUse: return "使用期间"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未询问"
        default: return "未知"
        }
    }
}
