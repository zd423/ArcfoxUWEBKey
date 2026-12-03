import Foundation

struct LogEntry: Identifiable {
    let id = UUID()
    let time = Date()
    let tag: String
    let text: String

    var stamp: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: time)
    }
}

/// 环形日志，给 UI 和排障用。
final class EventLog: ObservableObject {
    static let shared = EventLog()
    private let limit = 400

    @Published private(set) var entries: [LogEntry] = []

    func add(_ tag: String, _ text: String) {
        let e = LogEntry(tag: tag, text: text)
        DispatchQueue.main.async {
            self.entries.insert(e, at: 0)
            if self.entries.count > self.limit {
                self.entries.removeLast(self.entries.count - self.limit)
            }
        }
        NSLog("[%@] %@", tag, text)
    }

    func clear() {
        DispatchQueue.main.async { self.entries.removeAll() }
    }
}
