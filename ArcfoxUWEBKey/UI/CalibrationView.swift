import SwiftUI

/// 三步标定：分别在 1m / 3m / 5m 处采集 RSSI，拟合成 txPower 与路径损耗系数 n。
struct CalibrationView: View {
    @EnvironmentObject var config: ConfigStore
    @Environment(\.dismiss) var dismiss

    @State private var r1 = ""
    @State private var r3 = ""
    @State private var r5 = ""
    @State private var message = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text("站在车旁固定距离处，读取首页的 dBm 数值填入。三个点都填完后点「拟合」。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("实测 RSSI") {
                    HStack { Text("1 米"); Spacer(); TextField("-59", text: $r1).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing) }
                    HStack { Text("3 米"); Spacer(); TextField("-70", text: $r3).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing) }
                    HStack { Text("5 米"); Spacer(); TextField("-76", text: $r5).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing) }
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
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).font(.system(.body, design: .monospaced)).foregroundColor(.secondary) }
    }

    private func fit() {
        guard let a = Double(r1), let b = Double(r3), let c = Double(r5) else {
            message = "三个数值都要填"
            return
        }
        var cal = DistanceModel.fit(distances: [1, 3, 5], rssiValues: [a, b, c])
        cal.nearHysteresis = config.calibration.nearHysteresis
        config.calibration = cal
        message = String(format: "已应用：txPower %.1f, n %.2f", cal.txPowerAtOneMeter, cal.pathLossExponent)
    }
}
