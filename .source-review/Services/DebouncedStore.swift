import Foundation

/// บันทึกค่า Codable ลง UserDefaults แบบหน่วงเวลา (กันเขียนถี่ตอนลากสไลเดอร์)
@MainActor
final class DebouncedStore<Value: Codable> {
    private let key: String
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?

    init(key: String, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
    }

    func load() -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func schedule(_ value: @escaping @MainActor () -> Value) {
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            if let data = try? JSONEncoder().encode(value()) {
                self.defaults.set(data, forKey: self.key)
            }
        }
    }
}
