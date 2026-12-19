import Foundation

/// Danh sách chặn đóng gói sẵn trong bundle (file BuiltInRules.txt).
/// Extension luôn nạp danh sách này + danh sách người dùng thêm trong app (nếu đọc được App Group).
enum BuiltInRules {
    static let note = "Tích hợp sẵn"

    static func load() -> [BlockRule] {
        guard let url = Bundle.main.url(forResource: "BuiltInRules", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }

        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .compactMap { line -> BlockRule? in
                guard var r = RuleParser.parse(line) else { return nil }
                r.note = note
                return r
            }
    }
}
