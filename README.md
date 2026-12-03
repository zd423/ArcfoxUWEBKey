# ArcfoxUWEBKey (iOS)

对标 Android 版 [GeelyPassiveKey](https://github.com/yangyongyongyong/GeelyPassiveKey) 的 iOS 实现：
自己扫描车辆 BLE / iBeacon 广播，判定手机与车的距离，并在「靠近」时驱动开锁链路。

针对极狐 ARCFOX（bundleId `com.bxbe.arcfox`，iOS 3.4.36）逆向得到的目标特征。

> 名字里的 UWB 只是代号。这台车没有 UWB 硬件，技术路线是纯 BLE 广播测距。

**新用户从这里开始 → [docs/USAGE.md](docs/USAGE.md)**（安装、嗅探、标定、日常使用、排错）

---

## 一、可行性分级（不是「不可行」，而是分级交付）

| 能力 | iOS 可行性 | 依据 | 本工程是否实现 |
|---|---|---|---|
| 前台实时扫描 + 连续测距 | ✅ 完全可行 | `bluetooth-central` 前台无限制，`AllowDuplicates` 生效 | ✅ |
| 后台持续扫描（有 service 过滤） | ⚠️ 部分可行 | 后台扫描保留，但系统合并重复包、限制占空比，实测回调间隔数秒~数十秒 | ✅ |
| App 被杀后自动复活 | ✅ 可行 | `CBCentralManagerOptionRestoreIdentifierKey` + `willRestoreState`；`CLBeaconRegion` 区域事件 | ✅ |
| iBeacon 进出区域监听 | ✅ 可行 | `startMonitoring`，后台与终止态都能唤醒 | ✅ |
| iBeacon 后台连续 ranging | ❌ 受限 | 仅进入/离开区域后的短窗口内有 `didRangeBeacons` 回调 | ⚠️ 用 BLE 兜底 |
| 读车辆广播 manufacturer data（后台） | ⚠️ 不保证 | 后台 advertisement 字段被裁剪 | ✅ 有 fallback（不强依赖） |
| 复用官方钥匙鉴权会话 | ❌ 不可能 | 钥匙在官方 App 的 Keychain（access group 绑定其 TeamID），第三方不可读 | — |
| 把扫描结果注入官方 App | ❌ 无机制 | iOS 无 Android 的跨 App exported service 绑定 | — |
| 后台直接唤醒官方 App | ⚠️ 需用户点一次 | 仅「本 App 前台」或「用户点通知」时 `openURL` 生效 | ✅ 通知 + 一键动作 |

**结论**：iOS 上做不出「完全零交互」的真无感，但可以做出 **「零操作的靠近检测 + 一次点按即解锁」** 的降级闭环。这比官方 App 自己罚站强，因为我们的雷达独立于官方 App 的后台策略运行、且被杀也能复活。

---

## 二、架构

```
        ┌──────────────────────────────────────────┐
        │              PassiveKeyEngine            │
        │  (融合 / 状态机 / 触发 / 自愈 / 日志)      │
        └───────┬───────────────────┬──────────────┘
                │ Observation       │ Observation
      ┌─────────┴────────┐   ┌──────┴─────────────┐
      │   BleScanner     │   │   BeaconManager    │
      │ CBCentralManager │   │ CLLocationManager  │
      │ 后台+状态恢复     │   │ 区域监听+短窗测距   │
      └─────────┬────────┘   └──────┬─────────────┘
                │                   │
         车辆 BLE 广播        车辆 iBeacon 广播
                │                   │
                └─────────┬─────────┘
                          ▼
                 ProximityStateMachine
                (中位数+EMA 平滑 → 迟滞 → 去抖)
                          ▼
                  ActionDispatcher
              (本地通知 / 唤起官方 App)
```

关键设计取舍：

1. **双通道冗余**。BLE 通道给「存在性 + 粗距离」，iBeacon 通道给「区域事件 + 精距离」。任一路被系统节流，另一路仍在。
2. **中位数 + EMA 平滑**（`RssiFilter`）。只做 EMA 会被开门瞬间的多径野值带偏，中位数先剔除再平滑，门口抖动显著下降。
3. **迟滞 + 去抖状态机**（`ProximityStateMachine`）。进入需连续 3 帧过门限；退出需连续 3 帧低于「门限 − 迟滞」。这是解决「站在门口反复解锁-闭锁」的核心。
4. **状态恢复优先**。`CBCentralManager` 带 restore identifier 创建；App 被系统回收后，目标设备一出现在附近，iOS 会在后台重新拉起并回调 `willRestoreState`。
5. **自愈定时器**。60 秒无样本就重启扫描（后台节流后的常见状态）。
6. **参数可标定**。对数距离路径损耗模型 + 三点最小二乘拟合，把 RSSI 换成「米」。

---

## 三、权限清单

| 权限 | Info.plist key | 用途 |
|---|---|---|
| 蓝牙 | `NSBluetoothAlwaysUsageDescription` | 扫描车辆广播 |
| 定位「始终允许」 | `NSLocationAlwaysAndWhenInUseUsageDescription` | 后台 iBeacon 区域监听（后台 ranging 的必要条件） |
| 通知 | 运行时申请 | 靠近提醒 + 一键解锁入口 |
| 后台模式 | `UIBackgroundModes = bluetooth-central, location` | 后台扫描/区域监听 |
| 查询 scheme | `LSApplicationQueriesSchemes = BMSuperApp` | 唤起极狐官方 App |

用户必须手动设置：设置 → 极狐/无感雷达 → 位置 → **始终** + **精确位置**；后台 App 刷新 → 开。

---

## 四、后台运行策略

1. **常驻型后台扫描**：`bluetooth-central` 下带 service UUID 过滤的 `scanForPeripherals`，系统持续调度。
2. **事件型复活**：`CLBeaconRegion` 的 enter/exit 是系统级事件，App 被用户划掉也能拉动。
3. **状态恢复复活**：`willRestoreState` 拿到恢复名单后立刻恢复扫描。
4. **不做的事**：不申请 `audio` 静音保活（会被 App Store 拒），不申请 `voip`，不后台轮询定位（耗电且无必要）。
5. **电量**：区域监听极省电；BLE 扫描由系统统一调度，实际功耗接近官方 App 水平。

---

## 五、编译运行

### 方式 A：XcodeGen（推荐）

```bash
brew install xcodegen
cd ios-passive-key
xcodegen generate
open ArcfoxUWEBKey.xcodeproj
```

### 方式 B：手工建工程

1. Xcode → New Project → iOS App → SwiftUI → 名字 `ArcfoxUWEBKey`
2. 把 `ArcfoxUWEBKey/` 下所有 `.swift` 拖进工程（勾 Copy items if needed）
3. 用本仓库的 `Info.plist` 覆盖工程默认的（Build Settings → `INFOPLIST_FILE`）
4. Signing & Capabilities → 加 **Background Modes** → 勾 *Uses Bluetooth LE accessories* + *Location updates*

真机运行（后台 BLE/iBeacon 在模拟器上不工作，必须真机）。

---

## 六、上车标定流程

> **目标特征已实测确认（2026-12，锁车状态现场嗅探）**
>
> | 项 | 值 |
> |---|---|
> | 车辆广播名 | `K4RZ111509` |
> | Service UUID | `0D0C0B0A-0908-0706-0504-030201001000` |
> | 车旁 RSSI | 约 `-76 dBm` |
>
> 该 UUID 同时出现在 `TKDigitalKey.framework` 的 UUID 常量簇（与 `2F234454-CF6D-4A0F-ADF2-F4911BA9FFA6`、
> `A1242C5F-C8C8-4B74-838E-7E478BA0B887` 相邻），与瓶钵（trustkernel）数字钥匙协议的车辆侧 UUID 一致。
> 默认配置已按此收敛，UUID 是代码里的唯一常量（`ConfigStore.targetServiceUUID`），界面上没有候选列表，**不存在勾错的可能，也不用手改**。

1. 打开 App，确认首页出现 `BLE 已开启`、`定位 始终允许`。
2. **三点标定**：站到 1m / 3m / 5m，各点一次「我确认距离」，App 自动取当前 3 秒样本中位数填入 → 拟合并应用。
   （3 秒内波动 >10 dB 会提示重采，说明那个位置多径严重。）
3. 调 `preWakeDistance`：小区车位远就调到 12~15 米；误触发多就调小。
4. 实车验证：手机锁屏装兜里，从 15m 外走向车，观察通知是否在 3m 左右触发。

---

## 六点五、纯蓝牙钥匙（BLE Key）场景的关键结论

如果钥匙形态确认是**手机蓝牙钥匙**（而不是 Apple CarKey / NFC / UWB 数字钥匙），那么：

1. **Apple 钱包 + 快捷模式这条路彻底不存在**。那条路要求车端接入 CCC 数字钥匙体系，纯 BLE 钥匙没有。
2. **解锁流程是**：手机 BLE 扫描发现车 → 建立 GATT 连接 → 用钥匙材料做鉴权 → 车端判定"人在附近"→ 解锁。
   其中**建连 + 鉴权要几秒**，官方 App 还没连上时你已经站到车门边了 —— 这就是罚站的物理来源。
3. **因此本工程增加「预唤醒」**（`Calibration.preWakeDistance`，默认 12 米）：
   一进入 10 米就尝试把官方 App 顶到前台，让它提前建连。
   把这几秒藏进你走路的 10 米里，到车门边时它已经连好了。
4. **后台能否直接拉起官方 App**：不能（系统限制）。所以预唤醒在后台退化为一条静默通知，
   用户点一下即可；前台则直接 `openURL` 成功。
5. **后台能不能用 CoreBluetooth 感知到车**：取决于**车有没有广播 service UUID**。
   后台扫描必须带 service 过滤，若车只广播 manufacturer data（很多车钥匙就是这样），
   后台 CoreBluetooth 完全看不到它，只能靠 iBeacon 通道。
   为此工程内置了**嗅探模式**，30 秒就能判定属于哪种情况。

## 七、已知限制（每条都有对应降级）

| 限制 | 具体表现 | 本工程的降级 |
|---|---|---|
| 后台 ranging 短窗口 | 站车前不动时 `didRangeBeacons` 停掉 | BLE 通道兜底 + 进入区域即开测距 |
| 后台扫描被合并 | RSSI 更新变慢，距离跳变 | 中位数 + EMA + 3 帧去抖 |
| 后台 advertisement 裁字段 | 拿不到 manufacturer data | 只依赖 service UUID，不解析厂商数据 |
| 无法后台拉官方 App 到前台 | `openURL` 静默失败 | 发通知，用户点按即进入（`ACTION_UNLOCK` 动作） |
| 无法复用钥匙鉴权 | 无法自己发解锁指令 | 本 App 只做雷达，解锁交给官方 App |
| 车端不广播就全废 | 扫不到任何 UUID | 日志会明确显示「从未收到样本」，据此判定是车端问题 |

---

## 八、与 Android 版的分工

| | Android (GeelyPassiveKey) | iOS (本工程) |
|---|---|---|
| 距离判定 | ✅ | ✅ |
| 注入官方 App BLE 栈 | ✅ 绑定 `MiuiService` | ❌ 无机制 |
| 自动解锁 | ✅ 点通知按钮 | ❌ 只能唤起 App |
| 后台限制 | 宽松 | 严格 |
| 结论 | 真无感 | 近似无感（一次点按） |

---

## 八点五、GitHub Actions 构建

仓库根目录就是本工程根目录，两个 workflow：

| 文件 | 触发 | 产物 | 需要配置 |
|---|---|---|---|
| `.github/workflows/ios-unsigned.yml` | push / PR / 打 tag / 手动 | `ArcfoxUWEBKey-unsigned.ipa` | 无 |
| `.github/workflows/ios-signed.yml` | 仅手动 | `ArcfoxUWEBKey-signed.ipa` | 5 个 Secrets |

**未签名 IPA 怎么用**：iOS 只装签过名的 App，所以产物要用 Sideloadly / AltStore 重签后安装
（Sideloadly 用免费 Apple ID 即可，7 天有效）。注意 TrollStore 只覆盖 iOS 14.0–16.6.1 与 17.0 的部分组合，
iOS 18 全系不支持，别指望永久签名。

**要直接可装的 IPA**：按 [docs/SIGNING.md](docs/SIGNING.md) 配好 5 个 Secrets，手动跑 signed workflow。

**流水线结构**：`compile-check`（模拟器构建，几十秒暴露语法/类型错误）→ `unsigned-ipa`（真机 arm64 Release，关闭签名）→ 打包 → artifact。打 `v*` tag 时自动挂到 Release。

**踩过的坑（已规避）**：

1. `CODE_SIGNING_ALLOWED=NO` 只跳过签名，仍产出完整 arm64 .app，可被外部工具重签。
2. 打包脚本必须剔除 `_CodeSignature` 和 `embedded.mobileprovision`，否则重签会失败。
3. `.sh` 必须 LF 换行，否则 macOS runner 报 `bad interpreter` → 用 `.gitattributes` 强制。
4. `ExportOptions.plist` 不内联进 YAML（heredoc 终止符必须顶格，和 YAML 块标量缩进冲突），改用 `scripts/make_export_options.py` 生成。
5. 免费账号证书 7 天过期；描述文件必须包含手机 UDID，且 App ID 要与 `com.arcfox.uwbkey` 一致。

## 八点六、在你的设备上安装（iPhone 16 Pro Max / iOS 18.3）

硬件完全够用，麻烦全在签名和系统策略上。有 5 个具体的坑，按顺序处理：

1. **TrollStore 无解，别浪费时间**。它不覆盖 iOS 18.3，所以「一次性永久签名」不存在。只有两条路：
   免费 Apple ID 签名（7 天重签一次）或 99 美元开发者账号（1 年）。
2. **免费签名不影响后台蓝牙**。`UIBackgroundModes` 是 Info.plist 键而非 entitlement，
   系统运行时直接读 App 的 Info.plist 决定是否放行后台模式，免费 profile 同样包含它。
   所以 `bluetooth-central` 和 `location` 的后台行为不会因为没付费而失效。
3. **iOS 16+ 需要开发者模式**。Sideloadly 装完若启动报「需要开发者模式」，
   去 设置 → 隐私与安全性 → 开发者模式 打开并重启。这个开关在装过一次自签 App 后才会出现。
4. **三个必须手动改的系统设置，少一个就废一半**：
   - 设置 → 蓝牙 → 无感雷达 → 开
   - 设置 → 隐私与安全性 → 定位服务 → 无感雷达 → **始终** + **精确位置** 开
   - 设置 → 通用 → 后台 App 刷新 → 无感雷达 → 开
5. **不要上滑杀掉 App**。iOS 18 上用户手动划掉 App 后，系统停止一切后台唤醒
   （BLE 状态恢复、iBeacon 区域事件都不再拉起它），直到你重新打开。
   这是「昨晚还好好的、今天不灵了」最常见的原因。低电量模式同样会掐掉后台扫描。

**重签不丢数据**：7 天到期后覆盖安装同一 bundle id，UserDefaults 里的标定参数保留，重签后接着用。

**本工程无 UWB**。车端没有 UWB 硬件，项目名里的 UWB 只是代号，与实际技术无关——
全部测距走 BLE 广播 RSSI 与 iBeacon accuracy。

---

## 九、工程结构

```
ios-passive-key/
├── project.yml                          # XcodeGen 工程定义
├── README.md
├── .github/workflows/                   # ios-unsigned.yml / ios-signed.yml
├── scripts/                             # package_ipa.sh / make_export_options.py
├── docs/SIGNING.md                      # 5 个 Secrets 的配置步骤
└── ArcfoxUWEBKey/
    ├── Info.plist
    ├── App/
    │   ├── PassiveKeyApp.swift          # SwiftUI 入口
    │   └── AppDelegate.swift            # 后台恢复 / 通知动作
    ├── Config/
    │   └── ConfigStore.swift            # UUID + 标定参数持久化
    ├── BLE/
    │   ├── BleScanner.swift             # CBCentralManager + 状态恢复
    │   └── Sniffer.swift                # 全量嗅探（判定车端广播什么）
    ├── Beacon/
    │   └── BeaconManager.swift          # iBeacon 区域监听 + 测距
    ├── Model/
    │   ├── RssiFilter.swift             # 中位数 + EMA
    │   ├── DistanceModel.swift          # 对数距离模型 + 最小二乘拟合
    │   └── ProximityStateMachine.swift  # 迟滞 + 去抖
    ├── Engine/
    │   ├── PassiveKeyEngine.swift       # 融合 / 触发 / 自愈
    │   ├── ActionDispatcher.swift       # 通知 / 唤起官方 App
    │   └── EventLog.swift               # 环形日志
    └── UI/
        ├── ContentView.swift            # 主界面 + 实时日志
        ├── CalibrationView.swift        # 三点标定向导
        └── SnifferView.swift            # 嗅探列表 + 一键设为目标
```
