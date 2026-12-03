import SwiftUI

/// 嗅探界面：找出车辆广播特征，并一键把它设为目标。
struct SnifferView: View {
    @StateObject private var sniffer = Sniffer()
    @EnvironmentObject var config: ConfigStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text("锁车后站在车旁 1~2 米。按 RSSI 从强到弱找你的车：通常是信号最强、且带 service UUID 或厂商 ID 的那台。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("已发现 \(sniffer.devices.count) 台") {
                    ForEach(sniffer.devices) { d in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(d.name).font(.subheadline).bold()
                                Spacer()
                                Text("\(d.rssi) dBm")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(d.rssi > -70 ? .orange : .secondary)
                            }
                            if !d.services.isEmpty {
                                Text("SVC: " + d.services.joined(separator: ", "))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.blue)
                            }
                            HStack {
                                Text("MFR: \(d.companyID ?? "-")  ×\(d.seenCount)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button("设为目标") {
                                    if let s = d.services.first {
                                        config.serviceUUIDs = [s]
                                        if d.name != "-" { config.targetName = d.name }
                                        EventLog.shared.add("SNIFF", "目标设为 \(d.name) / \(s)")
                                        dismiss()
                                    } else {
                                        EventLog.shared.add(
                                            "SNIFF",
                                            "该设备没有广播 service UUID，只能靠 iBeacon 通道"
                                        )
                                    }
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    Button(sniffer.active ? "停止嗅探" : "开始嗅探") {
                        sniffer.active ? sniffer.stop() : sniffer.start()
                    }
                    Button("清空列表") { sniffer.clear() }
                        .foregroundColor(.red)
                }
            }
            .navigationTitle("嗅探车辆广播")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        sniffer.stop()
                        dismiss()
                    }
                }
            }
            .onAppear { sniffer.start() }
            .onDisappear { sniffer.stop() }
        }
    }
}
