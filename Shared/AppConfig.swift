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
    /// iPhone báo "vượt quá số lượng tối đa" ở mức 2.000.000 → dùng 1.000.000 cho an toàn.
    static let sliceSize: Int64 = 1_000_000

    /// Tổng sức chứa: 6 x 1.000.000 = 6.000.000 số.
    static var maxEntries: Int64 { sliceSize * Int64(extensionCount) }

    static var extensionIDs: [String] {
        (1...extensionCount).map { "\(extensionBundlePrefix)\($0)" }
    }

    static let defaultCountryCode = "84"
}
