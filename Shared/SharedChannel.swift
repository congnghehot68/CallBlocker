import Foundation
import Security

/// Dữ liệu app gửi cho extension: số chặn thêm, số bỏ chặn, mã quốc gia.
struct SharedPayload: Codable {
    var rules: [BlockRule] = []
    var exceptions: [BlockRule] = []
    var countryCode: String = AppConfig.defaultCountryCode
    var updatedAt = Date()
}

/// Báo cáo extension gửi ngược lại cho app sau mỗi lần nạp.
struct ExtensionAck: Codable {
    var count: Int64
    var payloadDate: Date?
    var date = Date()
}

/// Kênh truyền dữ liệu giữa app và extension.
/// 1) App Group (khi có, ví dụ build bằng Xcode / tài khoản trả phí)
/// 2) Keychain dùng chung (thường vẫn hoạt động khi ký bằng Sideloadly + Apple ID miễn phí)
enum SharedChannel {
    private static let service = "callblocker.shared"
    private static let payloadAccount = "payload"
    private static let groupSuffix = "com.callblocker.shared"

    // MARK: - Ghi / đọc payload

    /// App gọi mỗi khi danh sách thay đổi. Trả về true nếu đã gửi được qua ít nhất một kênh.
    @discardableResult
    static func publish(_ payload: SharedPayload) -> Bool {
        guard let data = try? JSONEncoder().encode(payload) else { return false }
        var ok = false
        if let url = groupFile("payload.json") {
            ok = (try? data.write(to: url, options: .atomic)) != nil || ok
        }
        ok = keychainWrite(data, account: payloadAccount) || ok
        return ok
    }

    /// Extension gọi để lấy dữ liệu từ app.
    static func load() -> SharedPayload? {
        if let url = groupFile("payload.json"),
           let data = try? Data(contentsOf: url),
           let p = try? JSONDecoder().decode(SharedPayload.self, from: data) {
            return p
        }
        if let data = keychainRead(account: payloadAccount),
           let p = try? JSONDecoder().decode(SharedPayload.self, from: data) {
            return p
        }
        return nil
    }

    // MARK: - Báo cáo từ extension

    static func writeAck(slice: Int, _ ack: ExtensionAck) {
        guard let data = try? JSONEncoder().encode(ack) else { return }
        if let url = groupFile("ack\(slice).json") { try? data.write(to: url, options: .atomic) }
        _ = keychainWrite(data, account: "ack\(slice)")
    }

    static func readAck(slice: Int) -> ExtensionAck? {
        if let url = groupFile("ack\(slice).json"),
           let data = try? Data(contentsOf: url),
           let a = try? JSONDecoder().decode(ExtensionAck.self, from: data) { return a }
        if let data = keychainRead(account: "ack\(slice)"),
           let a = try? JSONDecoder().decode(ExtensionAck.self, from: data) { return a }
        return nil
    }

    // MARK: - Chẩn đoán

    /// Tên kênh đang dùng được (để hiện trong app).
    static var activeChannel: String? {
        if RuntimeConfig.appGroupAccessible { return "App Group" }
        if let g = workingKeychainGroup { return "Keychain (\(g))" }
        return nil
    }

    // MARK: - App Group

    private static func groupFile(_ name: String) -> URL? {
        guard RuntimeConfig.appGroupAccessible else { return nil }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: RuntimeConfig.appGroup)?
            .appendingPathComponent(name)
    }

    // MARK: - Keychain

    /// Các nhóm Keychain có thể dùng chung, theo thứ tự ưu tiên.
    static var candidateKeychainGroups: [String] {
        var c: [String] = []
        for g in RuntimeConfig.provisionedKeychainGroups() {
            c.append(g.hasSuffix("*") ? String(g.dropLast()) + groupSuffix : g)
        }
        if let team = teamPrefix() { c.append("\(team).\(groupSuffix)") }
        var seen = Set<String>()
        return c.filter { seen.insert($0).inserted }
    }

    /// Nhóm Keychain đã thử ghi thành công (lưu lại để khỏi thử nhiều lần).
    static var workingKeychainGroup: String? {
        if let g = cachedGroup { return g }
        for g in candidateKeychainGroups where keychainProbe(group: g) {
            cachedGroup = g
            return g
        }
        return nil
    }
    private static var cachedGroup: String?

    private static func baseQuery(_ account: String, group: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: group,
        ]
    }

    private static func keychainWrite(_ data: Data, account: String) -> Bool {
        guard let group = workingKeychainGroup else { return false }
        let q = baseQuery(account, group: group)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    private static func keychainRead(account: String) -> Data? {
        for group in candidateKeychainGroups {
            var q = baseQuery(account, group: group)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var res: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &res) == errSecSuccess, let d = res as? Data {
                return d
            }
        }
        return nil
    }

    /// Thử ghi một mục nhỏ vào nhóm; thành công nghĩa là bundle này có quyền dùng nhóm đó.
    private static func keychainProbe(group: String) -> Bool {
        let q = baseQuery("probe", group: group)
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = Data("ok".utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Lấy Team ID bằng cách tạo một mục Keychain không chỉ định nhóm rồi đọc nhóm mặc định ("TEAMID.bundleid").
    private static func teamPrefix() -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "callblocker.teamprobe",
            kSecAttrAccount as String: "probe",
            kSecReturnAttributes as String: true,
        ]
        var res: CFTypeRef?
        var status = SecItemCopyMatching(q as CFDictionary, &res)
        if status == errSecItemNotFound {
            let add: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "callblocker.teamprobe",
                kSecAttrAccount as String: "probe",
                kSecValueData as String: Data(),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            ]
            SecItemAdd(add as CFDictionary, nil)
            status = SecItemCopyMatching(q as CFDictionary, &res)
        }
        guard status == errSecSuccess,
              let attrs = res as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String,
              let team = group.split(separator: ".").first
        else { return nil }
        return String(team)
    }
}
