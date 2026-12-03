import Foundation

/// RSSI 平滑：滑动窗口取中位数 + EMA，抑制多径抖动与野值。
/// 与 GeelyPassiveKey 的 RssiFilter 思路一致，额外加了中位数抗野值。
final class RssiFilter {
    private let window: Int
    private let emaAlpha: Double
    private var buffer: [Double] = []
    private var ema: Double?

    init(window: Int = 15, emaAlpha: Double = 0.35) {
        self.window = window
        self.emaAlpha = emaAlpha
    }

    var last: Double? { ema }

    func push(_ rssi: Double) -> Double {
        buffer.append(rssi)
        if buffer.count > window {
            buffer.removeFirst(buffer.count - window)
        }
        let sorted = buffer.sorted()
        let median = sorted[sorted.count / 2]

        if let prev = ema {
            ema = emaAlpha * median + (1 - emaAlpha) * prev
        } else {
            ema = median
        }
        return ema ?? median
    }

    func reset() {
        buffer.removeAll()
        ema = nil
    }
}

/// 单次观测样本，统一 BLE 与 iBeacon 两个来源。
struct Observation {
    enum Source: String {
        case ble = "BLE"
        case beacon = "iBeacon"
    }
    let source: Source
    let rssi: Double
    let distance: Double
    let time = Date()
}
