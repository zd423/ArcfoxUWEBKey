import Foundation

/// 对数距离路径损耗模型：distance = 10 ^ ((txPower - rssi) / (10 * n))
struct DistanceModel {
    var calibration: Calibration

    func distance(forRSSI rssi: Double) -> Double {
        let exp = (calibration.txPowerAtOneMeter - rssi) / (10 * calibration.pathLossExponent)
        return pow(10, exp)
    }

    /// 用 1m / 3m / 5m 实测点做最小二乘拟合，反推 txPower 与 n。
    /// x = 10*log10(d)，y = rssi；y = txPower - n * x，因此 n = -slope，txPower = meanY + n * meanX。
    static func fit(distances: [Double], rssiValues: [Double]) -> Calibration {
        guard distances.count == rssiValues.count, distances.count >= 2 else {
            return Calibration()
        }
        let xs = distances.map { 10 * log10(max($0, 0.1)) }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n
        let my = rssiValues.reduce(0, +) / n

        var sxx = 0.0
        var sxy = 0.0
        for i in 0..<xs.count {
            sxx += (xs[i] - mx) * (xs[i] - mx)
            sxy += (xs[i] - mx) * (rssiValues[i] - my)
        }
        guard sxx > 1e-6 else { return Calibration() }

        let slope = sxy / sxx
        let nExp = max(1.2, -slope)
        let tx = my + nExp * mx

        var c = Calibration()
        c.txPowerAtOneMeter = tx
        c.pathLossExponent = nExp
        // 用拟合结果把 -65/-55 dBm 门限换算成实际距离门限（默认 3m / 1.5m）
        c.nearRSSI = tx - nExp * 10 * log10(3.0)
        c.immediateRSSI = tx - nExp * 10 * log10(1.5)
        c.nearDistance = 3.0
        return c
    }
}
