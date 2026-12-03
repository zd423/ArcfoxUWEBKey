import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: PassiveKeyEngine
    @EnvironmentObject var config: ConfigStore
    @ObservedObject var log = EventLog.shared

    @State private var showCalibration = false
    @State private var showSniffer = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    metricsCard
                    actionCard
                    settingsCard
                    logCard
                }
                .padding()
            }
            .navigationTitle("无感雷达")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        engine.restart()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showCalibration) {
                CalibrationView().environmentObject(config)
            }
            .sheet(isPresented: $showSniffer) {
                SnifferView().environmentObject(config)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var statusCard: some View {
        VStack(spacing: 10) {
            Text(engine.proximity.display)
                .font(.system(size: 46, weight: .bold))
                .foregroundColor(color(for: engine.proximity))

            Text(engine.distance >= 0 ? String(format: "约 %.1f 米", engine.distance) : "等待信号")
                .font(.title3)
                .foregroundColor(.secondary)

            HStack(spacing: 18) {
                Label("\(Int(engine.smoothedRSSI)) dBm", systemImage: "dot.radiowaves.left.and.right")
                Label("BLE \(engine.bleState)", systemImage: "antenna.radiowaves.left.and.right")
                Label("定位 \(engine.beaconAuth)", systemImage: "location")
            }
            .font(.caption)
            .foregroundColor(.secondary)

            if let t = engine.lastSampleAt {
                Text("最后样本：\(timeString(t))  来源：\(engine.launchReason.rawValue)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var metricsCard: some View {
        HStack {
            metric("BLE 样本", "\(engine.bleSamples)")
            Divider().frame(height: 32)
            metric("Beacon 样本", "\(engine.beaconSamples)")
            Divider().frame(height: 32)
            metric("扫描", config.enableBLE ? "开" : "关")
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline)
            Text(title).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var actionCard: some View {
        VStack(spacing: 12) {
            Toggle("靠近时发通知", isOn: $config.notifyOnNear)
            Toggle("靠近时尝试唤起极狐 App", isOn: $config.autoOpenOnNear)
            Button {
                ActionDispatcher.openOfficialApp()
            } label: {
                Label("立即打开极狐 App", systemImage: "car.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("目标 UUID（锁车状态下仍持续广播的那个）")
                .font(.caption)
                .foregroundColor(.secondary)

            ForEach(ConfigStore.candidateServiceUUIDs, id: \.self) { uuid in
                Toggle(isOn: binding(for: uuid)) {
                    Text(uuid)
                        .font(.system(.caption2, design: .monospaced))
                }
            }

            HStack {
                Text("车辆名过滤")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                TextField("K4RZ111509", text: $config.targetName)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.caption, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .disableAutocorrection(true)
            }

            Divider()

            Text("iBeacon UUID")
                .font(.caption)
                .foregroundColor(.secondary)
            Picker("iBeacon UUID", selection: $config.beaconUUID) {
                ForEach(ConfigStore.candidateBeaconUUIDs, id: \.self) { u in
                    Text(u).font(.caption2).tag(u)
                }
            }
            .pickerStyle(.menu)

            HStack {
                Button("嗅探广播") { showSniffer = true }
                    .buttonStyle(.bordered)
                Button("标定向导") { showCalibration = true }
                    .buttonStyle(.bordered)
                Button("重启扫描") { engine.restart() }
                    .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("运行日志").font(.headline)
                Spacer()
                Button("清空") { log.clear() }.font(.caption)
            }
            ForEach(log.entries.prefix(120)) { e in
                HStack(alignment: .top, spacing: 8) {
                    Text(e.stamp).font(.system(size: 10, design: .monospaced)).foregroundColor(.secondary)
                    Text(e.tag).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundColor(.blue)
                    Text(e.text).font(.system(size: 10, design: .monospaced))
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private func binding(for uuid: String) -> Binding<Bool> {
        Binding(
            get: { config.serviceUUIDs.contains(uuid) },
            set: { on in
                if on {
                    if !config.serviceUUIDs.contains(uuid) {
                        config.serviceUUIDs.append(uuid)
                    }
                } else {
                    config.serviceUUIDs.removeAll { $0 == uuid }
                }
            }
        )
    }

    private func color(for s: ProximityState) -> Color {
        switch s {
        case .immediate: return .red
        case .near: return .orange
        case .far: return .green
        case .unknown: return .gray
        }
    }

    private func timeString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: d)
    }
}
