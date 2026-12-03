import Foundation

enum ProximityState: String {
    case unknown
    case far
    case near
    case immediate

    var display: String {
        switch self {
        case .unknown: return "未知"
        case .far: return "远离"
        case .near: return "靠近"
        case .immediate: return "贴身"
        }
    }
}

/// 带迟滞 + 去抖的状态机。
/// 进入需要连续 N 帧过门限，退出需要连续 N 帧低于「门限 - 迟滞」，避免站在门口反复抖动。
final class ProximityStateMachine {
    private(set) var state: ProximityState = .unknown
    var onTransition: ((ProximityState, ProximityState) -> Void)?

    private let debounce: Int
    private var upCount = 0
    private var downCount = 0

    init(debounce: Int = 3) {
        self.debounce = debounce
    }

    func reset() {
        state = .unknown
        upCount = 0
        downCount = 0
    }

    func update(rssi: Double, calibration c: Calibration) {
        let nearEnter = c.nearRSSI
        let nearExit = c.nearRSSI - c.nearHysteresis
        let immEnter = c.immediateRSSI
        let immExit = c.immediateRSSI - c.nearHysteresis

        let target: ProximityState
        if rssi >= immEnter {
            target = .immediate
        } else if rssi >= nearEnter {
            target = .near
        } else {
            target = .far
        }

        // 升级：需要向上确认
        if rank(target) > rank(state) {
            upCount += 1
            downCount = 0
            if upCount >= debounce {
                transition(to: target)
            }
            return
        }

        // 降级：需要低于滞回门限并向下确认
        if rank(target) < rank(state) {
            var canDowngrade = false
            switch state {
            case .immediate:
                canDowngrade = rssi <= immExit
            case .near:
                canDowngrade = rssi <= nearExit
            case .far, .unknown:
                canDowngrade = true
            }
            downCount += 1
            upCount = 0
            if canDowngrade && downCount >= debounce {
                transition(to: target)
            }
            return
        }

        upCount = 0
        downCount = 0
    }

    private func rank(_ s: ProximityState) -> Int {
        switch s {
        case .unknown: return 0
        case .far: return 1
        case .near: return 2
        case .immediate: return 3
        }
    }

    private func transition(to new: ProximityState) {
        let old = state
        state = new
        upCount = 0
        downCount = 0
        onTransition?(old, new)
    }
}
