import Foundation

/// Đọc Bundle ID / App Group THẬT lúc chạy.
/// Khi ký lại bằng Sideloadly / AltStore (Apple ID miễn phí), các ID thường bị đổi
/// (ví dụ thêm Team ID vào cuối), nên không thể dùng giá trị cài cứng trong AppConfig.
enum RuntimeConfig {

    // MARK: App Group

    /// App Group dùng chung giữa app và extension.
    static let appGroup: String = {
        let groups = provisionedAppGroups()
        // Ưu tiên group có chữ "callblocker", rồi tới group đầu tiên trong hồ sơ ký
        let candidates = groups.filter { $0.lowercased().contains("callblocker") } + groups + [AppConfig.appGroup]
        for g in candidates where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) != nil {
            return g
        }
        return candidates.first ?? AppConfig.appGroup
    }()

    /// Có truy cập được thư mục chung không (để hiện cảnh báo trong app).
    static var appGroupAccessible: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }

    /// Đọc danh sách App Group trong embedded.mobileprovision của bundle hiện tại
    /// (app hoặc extension đều có file này sau khi ký).
    static func provisionedAppGroups() -> [String] {
        let groups = provisionedEntitlements["com.apple.security.application-groups"] as? [String] ?? []
        return groups.filter { !$0.contains("*") }
    }

    /// Nhóm Keychain trong hồ sơ ký (thường dạng "TEAMID.*").
    static func provisionedKeychainGroups() -> [String] {
        provisionedEntitlements["keychain-access-groups"] as? [String] ?? []
    }

    /// Entitlements trong embedded.mobileprovision của bundle hiện tại.
    static let provisionedEntitlements: [String: Any] = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return [:] }

        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let ent = plist["Entitlements"] as? [String: Any]
        else { return [:] }
        return ent
    }()

    // MARK: Extension IDs (chỉ dùng trong app)

    /// Bundle ID thật của các extension "Chặn Số 1…N", sắp theo CBSliceIndex.
    static let extensionIDs: [String] = {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return AppConfig.extensionIDs }

        var found: [(index: Int, id: String)] = []
        for url in items where url.pathExtension == "appex" {
            guard let b = Bundle(url: url), let id = b.bundleIdentifier else { continue }
            let ext = b.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
            guard ext?["NSExtensionPointIdentifier"] as? String == "com.apple.callkit.call-directory" else { continue }
            let idx = (b.object(forInfoDictionaryKey: "CBSliceIndex") as? Int) ?? found.count
            found.append((idx, id))
        }
        if found.isEmpty { return AppConfig.extensionIDs }
        return found.sorted { $0.index < $1.index }.map(\.id)
    }()
}
