import Foundation

/// Lưu quy tắc trong App Group để app và các extension cùng đọc được.
enum RuleStore {
    private static let fileName = "rules.json"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: RuntimeConfig.appGroup) ?? .standard
    }

    private static func fileURL(_ name: String) -> URL? {
        // Ưu tiên thư mục App Group; không có thì lưu riêng trong app để danh sách không bị mất.
        let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RuntimeConfig.appGroup)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return dir?.appendingPathComponent(name)
    }

    private static func read(_ name: String) -> [BlockRule] {
        guard let url = fileURL(name), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([BlockRule].self, from: data)) ?? []
    }

    private static func write(_ rules: [BlockRule], _ name: String) {
        guard let url = fileURL(name), let data = try? JSONEncoder().encode(rules) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Số/dải chặn thêm trong app.
    static func load() -> [BlockRule] { read(fileName) }
    static func save(_ rules: [BlockRule]) { write(rules, fileName) }

    /// Số/dải được bỏ chặn (ngoại lệ).
    static func loadExceptions() -> [BlockRule] { read("exceptions.json") }
    static func saveExceptions(_ rules: [BlockRule]) { write(rules, "exceptions.json") }

    static var countryCode: String {
        get { defaults.string(forKey: "countryCode") ?? AppConfig.defaultCountryCode }
        set { defaults.set(newValue, forKey: "countryCode") }
    }

    // Kết quả lần nạp gần nhất của từng extension (extension ghi, app đọc)
    static func recordLoad(slice: Int, count: Int64) {
        defaults.set(count, forKey: "lastLoadCount_\(slice)")
        defaults.set(Date(), forKey: "lastLoadDate")
    }

    static func lastLoadCount(slice: Int) -> Int64 {
        Int64(defaults.integer(forKey: "lastLoadCount_\(slice)"))
    }

    static var lastLoadTotal: Int64 {
        (0..<AppConfig.extensionCount).reduce(0) { $0 + lastLoadCount(slice: $1) }
    }

    static var lastLoadDate: Date? { defaults.object(forKey: "lastLoadDate") as? Date }
}
