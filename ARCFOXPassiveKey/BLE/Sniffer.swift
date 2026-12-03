import Foundation
import CoreBluetooth

/// 嗅探模式：不过滤 service，把周围所有 BLE 设备连同广播构成全量列出来。
///
/// 用途有两个，都很关键：
/// 1. 找出车辆在锁车状态下到底广播什么 —— 是带 service UUID、还是只有 manufacturer data。
/// 2. 标定时直接读 RSSI，不需要额外装 nRF Connect。
///
/// 注意：不指定 service UUID 的扫描在前台才有效；后台扫描必须带 service 过滤，
/// 所以「车辆是否广播了 service UUID」直接决定后台能不能用 CoreBluetooth 感知到它。
final class Sniffer: NSObject, CBCentralManagerDelegate, ObservableObject {

    struct Device: Identifiable {
        let id: UUID
        var name: String
        var rssi: Int
        var services: [String]
        var companyID: String?
        var lastSeen: Date
        var seenCount: Int

        var isVehicleLike: Bool {
            // 车钥匙厂商常见 company ID：0x01FE(吉利)、0x004C(Apple iBeacon)、0x0059(Nordic)
            guard let companyID else { return false }
            return ["0x01FE", "0x01fe", "510", "76"].contains(companyID)
                || !services.isEmpty
        }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var active = false
    @Published private(set) var stateText = "-"

    private var central: CBCentralManager?

    func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            begin()
        }
    }

    func stop() {
        central?.stopScan()
        active = false
        EventLog.shared.add("SNIFF", "停止嗅探")
    }

    func clear() {
        devices.removeAll()
    }

    private func begin() {
        guard let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        active = true
        EventLog.shared.add("SNIFF", "开始全量嗅探（仅前台有效）")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        stateText = "\(central.state.rawValue)"
        if central.state == .poweredOn, active == false {
            begin()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssi = RSSI.intValue
        guard rssi < 0, rssi > -127 else { return }

        let svc = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
            .map { $0.uuidString } ?? []
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? "-"

        var companyID: String?
        if let mfr = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           mfr.count >= 2 {
            let lo = UInt16(mfr[0])
            let hi = UInt16(mfr[1]) << 8
            companyID = String(format: "0x%04X", lo | hi)
        }

        let id = peripheral.identifier
        if let i = devices.firstIndex(where: { $0.id == id }) {
            devices[i].rssi = rssi
            devices[i].lastSeen = Date()
            devices[i].seenCount += 1
            devices[i].services = svc
            devices[i].companyID = companyID
            devices[i].name = name
        } else {
            let d = Device(
                id: id, name: name, rssi: rssi, services: svc,
                companyID: companyID, lastSeen: Date(), seenCount: 1
            )
            devices.append(d)
            EventLog.shared.add(
                "SNIFF",
                "新设备 \(name) rssi=\(rssi) svc=\(svc.count) mfr=\(companyID ?? "-")"
            )
        }
        devices.sort { $0.rssi > $1.rssi }
    }
}
