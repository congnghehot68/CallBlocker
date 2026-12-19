import Foundation
import CallKit
import SwiftUI

@MainActor
final class BlockerViewModel: ObservableObject {
    /// Số/dải chặn thêm thủ công trong app.
    @Published var rules: [BlockRule] = RuleStore.load()
    /// Số/dải bỏ chặn (ngoại lệ) — được trừ ra khỏi mọi danh sách chặn.
    @Published var exceptions: [BlockRule] = RuleStore.loadExceptions()
    /// Danh sách đóng gói sẵn trong app (file Shared/BuiltInRules.txt), chỉ đọc.
    let builtInRules: [BlockRule] = BuiltInRules.load()
    /// Kênh gửi dữ liệu sang extension (App Group hoặc Keychain); nil = không có.
    let channel: String? = SharedChannel.activeChannel
    /// App gửi được số chặn/bỏ chặn thủ công sang extension hay không.
    var sharedDataWorks: Bool { channel != nil }

    /// Các quy tắc chặn extension thực sự nạp.
    var effectiveRules: [BlockRule] { builtInRules + (sharedDataWorks ? rules : []) }
    var effectiveExceptions: [BlockRule] { sharedDataWorks ? exceptions : [] }
    @Published var countryCode: String = RuleStore.countryCode {
        didSet { RuleStore.countryCode = countryCode; persistCountry() }
    }
    /// Trạng thái bật/tắt của từng extension "Chặn Số 1…N" trong Cài đặt.
    @Published var enabled: [Bool] = Array(repeating: false, count: AppConfig.extensionCount)
    @Published var needsApply = false
    @Published var isApplying = false
    @Published var progressText = ""
    @Published var alertMessage: String?

    private func persistCountry() {
        SharedChannel.publish(SharedPayload(rules: rules, exceptions: exceptions, countryCode: countryCode))
        needsApply = true
    }

    /// Danh sách thêm trong app ở dạng văn bản, mỗi dòng một mẫu (để dán vào BuiltInRules.txt).
    var rulesAsText: String {
        rules.filter(\.enabled).map { r -> String in
            switch r.kind {
            case .single, .prefix: return r.value
            case .range: return "\(r.value)-\(r.endValue)"
            case .count: return "\(r.value) +\(r.endValue)"
            }
        }.joined(separator: "\n")
    }

    /// Lần extension nạp gần nhất (đọc từ báo cáo extension gửi về).
    var lastAckText: String? {
        let acks = (0..<AppConfig.extensionCount).compactMap { SharedChannel.readAck(slice: $0) }
        guard let latest = acks.map(\.date).max() else { return nil }
        let total = acks.reduce(Int64(0)) { $0 + $1.count }
        return "Lần nạp gần nhất: \(latest.formatted(date: .abbreviated, time: .shortened)) · \(total.formatted()) số"
    }

    /// Extension đã nhận được danh sách thủ công mới nhất chưa.
    var extensionReceivedManualList: Bool {
        SharedChannel.readAck(slice: 0)?.payloadDate != nil
    }

    // MARK: - Thống kê
    var mergedTotal: Int64 {
        RuleExpander.totalCount(RuleExpander.mergedIntervals(rules: effectiveRules,
                                                             exceptions: effectiveExceptions,
                                                             countryCode: countryCode))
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
        if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i].enabled.toggle() }
        else if let i = exceptions.firstIndex(where: { $0.id == rule.id }) { exceptions[i].enabled.toggle() }
        persist()
    }

    // MARK: - Bỏ chặn (ngoại lệ)
    func upsertException(_ rule: BlockRule) {
        if let i = exceptions.firstIndex(where: { $0.id == rule.id }) { exceptions[i] = rule }
        else { exceptions.insert(rule, at: 0) }
        persist()
    }

    func deleteException(at offsets: IndexSet) {
        exceptions.remove(atOffsets: offsets)
        persist()
    }

    /// Bỏ chặn nhanh một số đang bị chặn (từ ô Kiểm tra).
    func unblock(_ raw: String) {
        guard case .success(let s) = PhoneNormalizer.normalize(raw, countryCode: countryCode, allowWildcard: false) else { return }
        // Nếu số này nằm trong danh sách chặn thủ công dạng "một số" thì xoá luôn quy tắc đó
        let before = rules.count
        rules.removeAll { r in
            r.kind == .single && (try? PhoneNormalizer.normalize(r.value, countryCode: countryCode, allowWildcard: false).get()) == s
        }
        _ = before
        if isBlocked(s) {
            exceptions.insert(BlockRule(kind: .single, value: "+" + s, note: "Bỏ chặn thủ công"), at: 0)
        }
        persist()
        alertMessage = "Đã bỏ chặn +\(s). Bấm \"Áp dụng thay đổi\" để cập nhật."
    }

    /// Chặn nhanh một số (từ ô Kiểm tra).
    func block(_ raw: String) {
        guard case .success(let s) = PhoneNormalizer.normalize(raw, countryCode: countryCode, allowWildcard: false) else { return }
        // Nếu số đang nằm trong danh sách bỏ chặn dạng "một số" thì xoá ngoại lệ đó
        exceptions.removeAll { r in
            r.kind == .single && (try? PhoneNormalizer.normalize(r.value, countryCode: countryCode, allowWildcard: false).get()) == s
        }
        if !isBlocked(s) {
            rules.insert(BlockRule(kind: .single, value: "+" + s, note: "Chặn thủ công"), at: 0)
        }
        persist()
        alertMessage = "Đã chặn +\(s). Bấm \"Áp dụng thay đổi\" để cập nhật."
    }

    /// Số (dạng quốc tế không dấu +) hiện có bị chặn không.
    func isBlocked(_ normalized: String) -> Bool {
        guard let n = Int64(normalized) else { return false }
        let blocked = effectiveRules.contains { $0.enabled && $0.contains(n, countryCode: countryCode) }
        let excepted = effectiveExceptions.contains { $0.enabled && $0.contains(n, countryCode: countryCode) }
        return blocked && !excepted
    }

    private func persist() {
        RuleStore.save(rules)
        RuleStore.saveExceptions(exceptions)
        SharedChannel.publish(SharedPayload(rules: rules, exceptions: exceptions, countryCode: countryCode))
        needsApply = true
    }

    // MARK: - Kiểm tra số
    func check(_ raw: String) -> String {
        guard case .success(let s) = PhoneNormalizer.normalize(raw, countryCode: countryCode, allowWildcard: false),
              let n = Int64(s) else { return "Số không hợp lệ." }
        let hits = effectiveRules.filter { $0.enabled && $0.contains(n, countryCode: countryCode) }
        if hits.isEmpty { return "+\(s) KHÔNG nằm trong danh sách chặn." }
        if effectiveExceptions.contains(where: { $0.enabled && $0.contains(n, countryCode: countryCode) }) {
            return "+\(s) nằm trong dải chặn nhưng ĐÃ ĐƯỢC BỎ CHẶN."
        }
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
            SharedChannel.publish(SharedPayload(rules: rules, exceptions: exceptions, countryCode: countryCode))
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
                let acked = (0..<AppConfig.extensionCount).compactMap { SharedChannel.readAck(slice: $0) }
                let count = acked.isEmpty ? min(mergedTotal, AppConfig.maxEntries) : acked.reduce(0) { $0 + $1.count }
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
