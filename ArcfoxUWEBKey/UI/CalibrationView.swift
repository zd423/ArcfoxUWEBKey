import SwiftUI

/// 三步标定：分别在 1m / 3m / 5m 处一键采集 RSSI，拟合成 txPower 与路径损耗系数 n。
///
/// 采集方式：站到指定距离，点「我确认距离」，取当前 3 秒内的真实样本中位数自动填数。
/// 比手抄首页读数准得多，也能直接看到 3 秒内的波动幅度，判断这个点采信不采信。
struct CalibrationView: View {
    @EnvironmentObject var config: ConfigStore
    @ObservedObject var engine = PassiveKeyEngine.shared
    @Environment(\.dismiss) var dismiss

    @State private var r1 = ""
    @State private var r3 = ""
    @State private var r5 = ""
    @State private var message = ""

    // 采集状态
    @State private var captureTarget: Double?
    @State private var captureValues: [Double] = []
    @State private var captureDeadline = Date()
    @State private var liveRSSI: Double = 0

    private let captureSeconds: Double = 3

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text("站到车里车外的固定距离（1 米 / 3 米 / 5 米），点「我确认距离」，App 会用当前 3 秒内的真实采样自动填数。三行都填完后点「拟合并应用」。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("建议：手机拿在身前、屏幕朝自己，人站定别走动。车端模块通常在 B 柱或后视镜附近，量距离请以它为准。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Section("实测 RSSI") {
                    distanceRow("1 米", $r1, 1.0)
                    distanceRow("3 米", $r3, 3.0)
                    distanceRow("5 米", $r5, 5.0)
                }

                Section("预唤醒") {
                    HStack {
                        Text("触发距离")
                        Spacer()
                        Text(String(format: "%.0f 米", config.calibration.preWakeDistance))
                            .font(.system(.body, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { config.calibration.preWakeDistance },
                            set: { config.calibration.preWakeDistance = $0 }
                        ),
                        in: 4...20,
                        step: 1
                    )
                    Text("进入该距离就提前拉起极狐 App，让蓝牙钥匙先连上车。太大会误触发，太小等于没提前。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Section("拟合结果") {
                    row("txPower @1m", String(format: "%.1f dBm", config.calibration.txPowerAtOneMeter))
                    row("路径损耗 n", String(format: "%.2f", config.calibration.pathLossExponent))
                    row("靠近门限", String(format: "%.0f dBm", config.calibration.nearRSSI))
                    row("贴身门限", String(format: "%.0f dBm", config.calibration.immediateRSSI))
                    row("迟滞", String(format: "%.0f dB", config.calibration.nearHysteresis))
                }

                Section {
                    Button("拟合并应用") { fit() }
                        .frame(maxWidth: .infinity)
                    Button("恢复默认") {
                        config.calibration = Calibration()
                        r1 = ""; r3 = ""; r5 = ""
                        message = "已恢复默认"
                    }
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
                }

                if !message.isEmpty {
                    Section { Text(message).font(.caption) }
                }
            }
            .navigationTitle("标定")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onReceive(engine.$smoothedRSSI) { v in
                liveRSSI = v
                guard captureTarget != nil, v < 0, v > -127 else { return }
                captureValues.append(v)
                if Date() >= captureDeadline { finishCapture() }
            }
        }
    }

    // MARK: - 行与采集

    private var liveText: String {
        guard liveRSSI < 0, liveRSSI > -127 else { return "-" }
        return String(format: "%.0f", liveRSSI)
    }

    private func distanceRow(_ title: String, _ text: Binding<String>, _ distance: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                    .frame(width: 46, alignment: .leading)
                Text(liveText)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.blue)
                    .frame(width: 44, alignment: .leading)
                TextField("dBm", text: text)
                    .keyboardType(.numbersAndPunctuation)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 64)
                Spacer(minLength: 4)
                Button(captureTarget == distance ? "采集中" : "我确认距离") {
                    beginCapture(distance)
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .disabled(captureTarget != nil)
            }
            if captureTarget == distance {
                Text("正在采集 \(String(format: "%.0f", captureSeconds)) 秒，已收 \(captureValues.count) 个样本…")
                    .font(.caption2)
                    .foregroundColor(.orange)
            }
        }
    }

    private func beginCapture(_ distance: Double) {
        guard captureTarget == nil else { return }
        guard engine.smoothedRSSI < 0, engine.smoothedRSSI > -127 else {
            message = "还没收到蓝牙样本：确认车在旁边、首页有 dBm 读数再采"
            return
        }
        message = ""
        captureValues = [engine.smoothedRSSI]
        captureTarget = distance
        captureDeadline = Date().addingTimeInterval(captureSeconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + captureSeconds + 0.3) {
            finishCapture()
        }
    }

    private func finishCapture() {
        guard let d = captureTarget else { return }
        let values = captureValues
        captureTarget = nil
        captureValues = []

        guard values.count > 0 else {
            message = "没采到样本，站到车旁再试一次"
            return
        }

        let sorted = values.sorted()
        let median = sorted[sorted.count / 2]
        let spread = (sorted.last ?? median) - (sorted.first ?? median)
        let text = String(format: "%.0f", median)

        if d == 1 { r1 = text }
        else if d == 3 { r3 = text }
        else { r5 = text }

        if spread > 10 {
            message = String(format: "%.0f 米填入了 %@ dBm，但 3 秒内波动 %.0f dB（%d 个样本），建议站定重采", d, text, spread, values.count)
        } else {
            message = String(format: "%.0f 米填入了 %@ dBm（%d 个样本，波动 %.0f dB）", d, text, values.count, spread)
        }
    }

    // MARK: - 拟合

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).font(.system(.body, design: .monospaced)).foregroundColor(.secondary) }
    }

    private func fit() {
        guard let a = Double(r1), let b = Double(r3), let c = Double(r5) else {
            message = "三个数值都要填（可以点「我确认距离」自动填）"
            return
        }
        var cal = DistanceModel.fit(distances: [1, 3, 5], rssiValues: [a, b, c])
        cal.nearHysteresis = config.calibration.nearHysteresis
        config.calibration = cal
        message = String(format: "已应用：txPower %.1f dBm，n %.2f，靠近门限 %.0f dBm", cal.txPowerAtOneMeter, cal.pathLossExponent, cal.nearRSSI)
    }
}
