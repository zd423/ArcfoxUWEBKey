import Foundation
import CoreBluetooth

/// BLE 扫描器。
/// 关键设计：
/// 1. 带 restoreIdentifier 创建 CBCentralManager —— App 被系统回收后，一旦目标设备出现在附近，
///    iOS 会在后台把 App 重新拉起并回调 willRestoreState，这是后台存活的核心。
/// 2. 后台扫描必须指定 service UUID（不指定则后台直接无结果）。
/// 3. 后台不保证收到 manufacturer data、且会合并重复包，因此后台只做「粗略存在性/粗距离」，
///    精细测距依赖前台，或依赖 iBeacon ranging 补位。
final class BleScanner: NSObject, CBCentralManagerDelegate {

    static let restoreKey = "arcfox-radar-central"

    private var central: CBCentralManager?
    private var filter = RssiFilter()
    private var lastPeripheralID: UUID?
    private var nameSkips = 0

    var onSample: ((Observation) -> Void)?
    var onStateChange: ((CBManagerState) -> Void)?

    func start() {
        if central == nil {
            central = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreKey]
            )
        } else {
            beginScan()
        }
    }

    func stop() {
        central?.stopScan()
        EventLog.shared.add("BLE", "stopScan")
    }

    private func beginScan() {
        guard let central, central.state == .poweredOn else { return }
        let uuids = ConfigStore.shared.validServiceUUIDs
        guard !uuids.isEmpty else {
            EventLog.shared.add("BLE", "没有有效的 service UUID，无法后台扫描")
            return
        }
        // AllowDuplicates 在前台生效，后台被系统忽略；这里照给，前台能拿到更密的数据。
        central.scanForPeripherals(
            withServices: uuids,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        EventLog.shared.add("BLE", "开始扫描，服务数=\(uuids.count)")
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onStateChange?(central.state)
        let s: String
        switch central.state {
        case .poweredOn: s = "poweredOn"
        case .poweredOff: s = "poweredOff"
        case .unauthorized: s = "unauthorized"
        case .unsupported: s = "unsupported"
        case .resetting: s = "resetting"
        default: s = "unknown"
        }
        EventLog.shared.add("BLE", "state=\(s)")
        if central.state == .poweredOn {
            beginScan()
        }
    }

    /// iOS 在后台恢复 CBCentralManager 时回调。
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let n = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.count ?? 0
        EventLog.shared.add("BLE", "状态恢复：外设 \(n) 个")
        PassiveKeyEngine.shared.markLaunchedBy(.bluetooth)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssi = RSSI.doubleValue
        // 127 表示 RSSI 不可用
        guard rssi < 0, rssi > -127 else { return }

        // 同名 service UUID 在同型号车队上通用，用车辆名做二次甄别。
        // 后台包常常不带 local name，这时无法甄别，按 UUID 放行。
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let target = ConfigStore.shared.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !target.isEmpty, let advName, !advName.localizedCaseInsensitiveContains(target) {
            nameSkips += 1
            if nameSkips % 50 == 1 {
                EventLog.shared.add("BLE", "跳过非目标车：\(advName)（期望含 \(target)）")
            }
            return
        }

        lastPeripheralID = peripheral.identifier
        let smoothed = filter.push(rssi)
        let model = DistanceModel(calibration: ConfigStore.shared.calibration)
        let d = model.distance(forRSSI: smoothed)

        // 记录广播构成，用于确认后台到底能拿到什么
        let hasMfr = advertisementData[CBAdvertisementDataManufacturerDataKey] != nil
        let name = advName ?? "-"
        EventLog.shared.add(
            "BLE",
            String(
                format: "rssi %.0f -> %.0f  %.1fm  name=%@  mfr=%@",
                rssi, smoothed, d, name, hasMfr ? "yes" : "no"
            )
        )

        onSample?(Observation(source: .ble, rssi: smoothed, distance: d))
    }
}
