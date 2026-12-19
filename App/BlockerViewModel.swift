import Foundation
import CallKit
import SwiftUI

@MainActor
final class BlockerViewModel: ObservableObject {
    @Published var rules: [BlockRule] = RuleStore.load()
    /// Danh sách đóng gói sẵn trong app (file Shared/BuiltInRules.txt), chỉ đọc.
    let builtInRules: [BlockRule] = BuiltInRules.load()
    /// Extension đọc được danh sách thêm trong app hay không.
    let sharedDataWorks = RuntimeConfig.appGroupAccessible

    /// Các quy tắc extension thực sự nạp.
    var effectiveRules: [BlockRule] { builtInRules + (sharedDataWorks ? rules : []) }
    @Published var countryCode: String = RuleStore.countryCode {
        didSet { RuleStore.countryCode = countryCode; needsApply = true }
    }
    /// Trạng thái bật/tắt của từng extension "Chặn Số 1…N" trong Cài đặt.
    @Published var enabled: [Bool] = Array(repeating: false, count: AppConfig.extensionCount)
    @Published var needsApply = false
    @Published var isApplying = false
    @Published var progressText = ""
    @Published var alertMessage: String?

    // MARK: - Thống kê
    var mergedTotal: Int64 {
        RuleExpander.totalCount(RuleExpander.mergedIntervals(rules: effectiveRules, countryCode: countryCode))
    }
    var overLimit: Bool { mergedTotal > AppConfig.maxEntries }

    /// Số extension cần bật để chứa hết danh sách.
    var neededSlices: Int {
        let t = min(mergedTotal, AppConfig.maxEntries)
        return max(1, Int((t + AppConfig.sliceSize - 1) / AppConfig.sliceSize))
    }

    /// Các extension cần bật nhưng đang tắt (đánh số từ 1).
    var missingExtensions: [Int] {
        (0..<neededSlices).filter { $0 >= enabled.count || !enabled[$0] }.map { $0 + 1 }
    }

    // MARK: - CRUD
    func upsert(_ rule: BlockRule) {
        if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = rule }
        else { rules.insert(rule, at: 0) }
        persist()
    }

    /// Thêm bộ chặn spam số bàn (bỏ qua mẫu đã có).
    func addLandlineSpamPreset() {
        let existing = Set(rules.map { $0.value })
        let new = RulePresets.landlineSpam.filter { !existing.contains($0.value) }
        if new.isEmpty {
            alertMessage = "Bộ chặn spam số bàn đã có trong danh sách."
            return
        }
        addMany(new)
        alertMessage = "Đã thêm \(new.count) dải spam số bàn. Bấm \"Áp dụng thay đổi\" để bắt đầu chặn."
    }

    func addMany(_ newRules: [BlockRule]) {
        rules.insert(contentsOf: newRules, at: 0)
        persist()
    }

    func delete(at offsets: IndexSet) {
        rules.remove(atOffsets: offsets)
        persist()
    }

    func toggle(_ rule: BlockRule) {
        guard let i = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[i].enabled.toggle()
        persist()
    }

    private func persist() {
        RuleStore.save(rules)
        needsApply = true
    }

    // MARK: - Kiểm tra số
    func check(_ raw: String) -> String {
        guard case .success(let s) = PhoneNormalizer.normalize(raw, countryCode: countryCode, allowWildcard: false),
              let n = Int64(s) else { return "Số không hợp lệ." }
        let hits = effectiveRules.filter { $0.enabled && $0.contains(n, countryCode: countryCode) }
        if hits.isEmpty { return "+\(s) KHÔNG nằm trong danh sách chặn." }
        let names = hits.map { $0.note.isEmpty ? $0.displayText(countryCode: countryCode) : $0.note }
        return "+\(s) bị chặn bởi: " + names.joined(separator: ", ")
    }

    // MARK: - CallKit
    func refreshStatus() {
        Task {
            var result: [Bool] = []
            for id in RuntimeConfig.extensionIDs {
                result.append(await Self.status(id) == .enabled)
            }
            enabled = result
        }
    }

    func openSettings() {
        CXCallDirectoryManager.sharedInstance.openSettings { _ in }
    }

    func apply() {
        isApplying = true
        Task {
            var errors: [String] = []
            let needed = neededSlices
            // Nạp lần lượt từng extension (nạp song song dễ bị iOS dừng).
            for (i, id) in RuntimeConfig.extensionIDs.enumerated() {
                progressText = "Đang nạp phần \(i + 1)/\(RuntimeConfig.extensionIDs.count)…"
                if let err = await Self.reload(id) {
                    // Extension không cần dùng mà đang tắt thì bỏ qua lỗi
                    if i < needed { errors.append("Chặn Số \(i + 1): " + Self.describe(err)) }
                }
            }
            isApplying = false
            progressText = ""
            refreshStatus()

            if errors.isEmpty {
                needsApply = false
                // Không có App Group thì app không đọc được số liệu extension ghi lại → tự tính
                let count = sharedDataWorks ? RuleStore.lastLoadTotal : min(mergedTotal, AppConfig.maxEntries)
                var msg = "Đã cập nhật: đang chặn \(count.formatted()) số."
                if overLimit {
                    msg += "\nDanh sách vượt sức chứa \(AppConfig.maxEntries.formatted()) số nên phần sau bị bỏ qua."
                }
                alertMessage = msg
            } else {
                alertMessage = errors.joined(separator: "\n\n")
            }
        }
    }

    private static func reload(_ id: String) async -> Error? {
        await withCheckedContinuation { c in
            CXCallDirectoryManager.sharedInstance.reloadExtension(withIdentifier: id) { c.resume(returning: $0) }
        }
    }

    private static func status(_ id: String) async -> CXCallDirectoryManager.EnabledStatus {
        await withCheckedContinuation { c in
            CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(withIdentifier: id) { st, _ in
                c.resume(returning: st)
            }
        }
    }

    private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == CXErrorCodeCallDirectoryManagerError.errorDomain,
           let code = CXErrorCodeCallDirectoryManagerError.Code(rawValue: ns.code) {
            switch code {
            case .extensionDisabled:
                return "chưa bật. Vào Cài đặt › Ứng dụng › Điện thoại › Chặn & ID cuộc gọi để bật."
            case .noExtensionFound:
                return "không tìm thấy extension. Hãy cài lại app."
            case .loadingInterrupted:
                return "iOS đã dừng việc nạp (quá nhiều số hoặc quá lâu). Hãy thử lại hoặc giảm bớt dải số."
            case .entriesOutOfOrder, .duplicateEntries:
                return "lỗi thứ tự/trùng số. Vui lòng thử lại."
            case .maximumEntriesExceeded:
                return "vượt quá số lượng tối đa iOS cho phép."
            case .currentlyLoading:
                return "đang nạp dở, đợi một chút rồi thử lại."
            default:
                return ns.localizedDescription
            }
        }
        return ns.localizedDescription
    }
}
