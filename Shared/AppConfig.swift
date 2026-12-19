import Foundation

/// Cấu hình chung cho app và extension.
/// Nếu đổi Bundle ID / App Group trong project.yml thì đổi cả ở đây.
enum AppConfig {
    static let appGroup = "group.com.congnghehot68.callblocker"
    static let extensionBundlePrefix = "com.congnghehot68.callblocker.directory"

    /// Số extension chặn cuộc gọi. Mỗi extension nạp một phần danh sách
    /// (iOS dễ dừng một extension nếu nạp quá nhiều số).
    /// Đổi số này thì phải chạy lại scripts/gen_project.py.
    static let extensionCount = 6

    /// Số lượng số tối đa mỗi extension nạp.
    /// Thực tế: 2.000.000 bị iOS từ chối, 1.990.002 nạp được → dùng 1.500.000 cho an toàn.
    static let sliceSize: Int64 = 1_500_000

    /// Tổng sức chứa: 6 x 1.500.000 = 9.000.000 số.
    static var maxEntries: Int64 { sliceSize * Int64(extensionCount) }

    static var extensionIDs: [String] {
        (1...extensionCount).map { "\(extensionBundlePrefix)\($0)" }
    }

    static let defaultCountryCode = "84"
}
