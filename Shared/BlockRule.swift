import Foundation

enum RuleKind: String, Codable, CaseIterable, Identifiable {
    case single   // Một số cụ thể
    case prefix   // Đầu số: 090123****, 0296899525..., 0296899
    case range    // Từ A đến B (B có thể viết tắt đuôi: 02968995251-299)
    case count    // Số bắt đầu + số lượng: 02968995251 +100

    var id: String { rawValue }

    var title: String {
        switch self {
        case .single: return "Một số"
        case .prefix: return "Đầu số"
        case .range:  return "Từ – đến"
        case .count:  return "Số lượng"
        }
    }
}

struct BlockRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: RuleKind
    var value: String          // số, mẫu đầu số, hoặc số bắt đầu
    var endValue: String = ""  // .range: số kết thúc (hoặc đuôi) · .count: số lượng
    var note: String = ""
    var enabled: Bool = true
    var createdAt = Date()
}

struct NumberInterval: Hashable {
    let start: Int64
    let end: Int64
    var count: Int64 { end - start + 1 }
}

enum RuleError: LocalizedError {
    case empty
    case invalidNumber
    case tooShortOrLong
    case wildcardNotTrailing
    case noWildcard
    case unknownLength
    case rangeLengthMismatch
    case rangeReversed
    case invalidCount
    case tooManyMiddleWildcards

    var errorDescription: String? {
        switch self {
        case .empty: return "Chưa nhập số."
        case .invalidNumber: return "Số không hợp lệ."
        case .tooShortOrLong: return "Số phải dài 6–15 chữ số (tính cả mã quốc gia)."
        case .wildcardNotTrailing: return "Dấu * chỉ được đặt ở cuối, ví dụ 090123****."
        case .noWildcard: return "Không đoán được độ dài số này. Hãy thêm dấu * ở cuối, ví dụ 1900****."
        case .unknownLength: return "Không đoán được độ dài số. Hãy dùng dấu *, ví dụ 1900****."
        case .rangeLengthMismatch: return "Số bắt đầu và số kết thúc phải cùng độ dài."
        case .rangeReversed: return "Số kết thúc phải lớn hơn hoặc bằng số bắt đầu."
        case .invalidCount: return "Số lượng phải là số nguyên từ 1 trở lên."
        case .tooManyMiddleWildcards: return "Tối đa 4 dấu * ở giữa số, ví dụ 02**899****."
        }
    }
}

extension BlockRule {
    /// Chuyển quy tắc thành khoảng số (dạng quốc tế, không có dấu +).
    func resolve(countryCode: String) -> Result<NumberInterval, RuleError> {
        switch kind {
        case .single:
            return Self.single(value, cc: countryCode).map { NumberInterval(start: $0, end: $0) }

        case .prefix:
            // Mẫu có * ở giữa sẽ thành nhiều khoảng; resolve() trả về khoảng bao ngoài.
            return resolveAll(countryCode: countryCode).map {
                NumberInterval(start: $0.first!.start, end: $0.last!.end)
            }

        case .range:
            let a = PhoneNormalizer.normalize(value, countryCode: countryCode, allowWildcard: false)
            guard case .success(let sa) = a else {
                if case .failure(let e) = a { return .failure(e) }
                return .failure(.invalidNumber)
            }
            let sb: String
            let endDigits = PhoneNormalizer.digits(endValue)
            let endTrim = endValue.trimmingCharacters(in: .whitespaces)
            if !endDigits.isEmpty, endDigits.count < 7, !endTrim.hasPrefix("+"), endDigits.count < sa.count {
                // Viết tắt đuôi: 02968995251-299 -> thay 3 số cuối
                sb = String(sa.prefix(sa.count - endDigits.count)) + endDigits
            } else {
                let b = PhoneNormalizer.normalize(endValue, countryCode: countryCode, allowWildcard: false)
                guard case .success(let full) = b else {
                    if case .failure(let e) = b { return .failure(e) }
                    return .failure(.invalidNumber)
                }
                sb = full
            }
            guard sa.count == sb.count else { return .failure(.rangeLengthMismatch) }
            guard let lo = Int64(sa), let hi = Int64(sb) else { return .failure(.invalidNumber) }
            guard lo <= hi else { return .failure(.rangeReversed) }
            return .success(NumberInterval(start: lo, end: hi))

        case .count:
            guard let n = Int64(PhoneNormalizer.digits(endValue)), n >= 1 else {
                return .failure(endValue.isEmpty ? .invalidCount : .invalidCount)
            }
            return Self.single(value, cc: countryCode).flatMap { start in
                let (end, overflow) = start.addingReportingOverflow(n - 1)
                return overflow ? .failure(.invalidCount) : .success(NumberInterval(start: start, end: end))
            }
        }
    }

    /// Danh sách khoảng số chính xác của quy tắc (đã sắp xếp tăng dần).
    /// Với mẫu có * ở giữa như 02**899**** sẽ ra 100 khoảng, mỗi khoảng 10.000 số.
    func resolveAll(countryCode: String) -> Result<[NumberInterval], RuleError> {
        guard kind == .prefix else { return resolve(countryCode: countryCode).map { [$0] } }
        switch PhoneNormalizer.normalize(value, countryCode: countryCode, allowWildcard: true, autoFill: true) {
        case .failure(let e): return .failure(e)
        case .success(let s):
            guard s.contains("x") else { return .failure(.noWildcard) }
            let chars = Array(s)
            // tách phần đầu (tới chữ số cuối cùng) và các * ở đuôi
            let lastDigit = chars.lastIndex(where: { $0 != "x" }) ?? 0
            let head = Array(chars[...lastDigit])
            let tail = chars.count - head.count
            let slots = head.indices.filter { head[$0] == "x" }
            let combos = Int(pow(10.0, Double(slots.count)))
            var out: [NumberInterval] = []
            out.reserveCapacity(combos)
            for c in 0..<combos {
                var h = head
                var v = c
                for idx in slots.reversed() {
                    h[idx] = Character(String(v % 10))
                    v /= 10
                }
                let base = String(h)
                guard let lo = Int64(base + String(repeating: "0", count: tail)),
                      let hi = Int64(base + String(repeating: "9", count: tail))
                else { return .failure(.invalidNumber) }
                out.append(NumberInterval(start: lo, end: hi))
            }
            return .success(out)   // đã tăng dần vì duyệt c từ nhỏ đến lớn
        }
    }

    /// Tổng số lượng số thực sự bị chặn bởi quy tắc.
    func totalCount(countryCode: String) -> Result<Int64, RuleError> {
        resolveAll(countryCode: countryCode).map { $0.reduce(0) { $0 + $1.count } }
    }

    /// Số này có thuộc quy tắc không.
    func contains(_ n: Int64, countryCode: String) -> Bool {
        guard case .success(let ivs) = resolveAll(countryCode: countryCode) else { return false }
        return ivs.contains { $0.start <= n && n <= $0.end }
    }

    private static func single(_ raw: String, cc: String) -> Result<Int64, RuleError> {
        switch PhoneNormalizer.normalize(raw, countryCode: cc, allowWildcard: false) {
        case .failure(let e): return .failure(e)
        case .success(let s):
            guard let n = Int64(s) else { return .failure(.invalidNumber) }
            return .success(n)
        }
    }

    /// Chuỗi hiển thị thân thiện.
    func displayText(countryCode: String) -> String {
        switch kind {
        case .single:
            if case .success(let s) = PhoneNormalizer.normalize(value, countryCode: countryCode, allowWildcard: false) {
                return "+" + s
            }
            return value
        case .prefix:
            if case .success(let s) = PhoneNormalizer.normalize(value, countryCode: countryCode, allowWildcard: true, autoFill: true) {
                return "+" + s.replacingOccurrences(of: "x", with: "*")
            }
            return value
        case .range, .count:
            if case .success(let iv) = resolve(countryCode: countryCode) {
                return "+\(iv.start) → +\(iv.end)"
            }
            return kind == .range ? "\(value) → \(endValue)" : "\(value) +\(endValue)"
        }
    }
}

// MARK: - Hiểu một dòng văn bản tự do (dùng cho "Dán nhiều số")

enum RuleParser {
    /// Nhận dạng các kiểu:
    ///   0901234567                  -> một số
    ///   090123**** / 0296899525...  -> đầu số
    ///   0296899  (ghi "đầu:" hoặc dùng ...) -> đầu số
    ///   0901230000-0901239999       -> từ – đến
    ///   02968995251-299             -> từ – đến (viết tắt đuôi)
    ///   02968995251 +100            -> số bắt đầu + số lượng
    static func parse(_ line: String) -> BlockRule? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }

        // Số lượng: "A +N" (dấu + không nằm ở đầu)
        if let plus = t.range(of: "+", options: .backwards), plus.lowerBound != t.startIndex {
            let left = String(t[..<plus.lowerBound])
            let right = String(t[plus.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !right.isEmpty, right.allSatisfy(\.isNumber), PhoneNormalizer.digits(left).count >= 6 {
                return BlockRule(kind: .count, value: left, endValue: right)
            }
        }

        // Đầu số: có *, x, ... hoặc …
        let lower = t.lowercased()
        if lower.contains("*") || lower.contains("x") || lower.contains("...") || lower.contains("…") {
            return BlockRule(kind: .prefix, value: t)
        }

        // Khoảng: "A-B" hoặc "A~B" hoặc "A đến B"
        for sep in ["~", " đến ", " den ", "-", "–", "—"] {
            if let r = t.range(of: sep, options: .backwards), r.lowerBound != t.startIndex {
                let left = String(t[..<r.lowerBound])
                let right = String(t[r.upperBound...])
                // bên trái phải là một số đầy đủ (≥ 9 chữ số) để không nhầm với "090-123-4567"
                if PhoneNormalizer.digits(left).count >= 9, !PhoneNormalizer.digits(right).isEmpty {
                    return BlockRule(kind: .range, value: left, endValue: right)
                }
            }
        }

        return BlockRule(kind: .single, value: t)
    }
}

// MARK: - Bộ quy tắc dựng sẵn

enum RulePresets {
    /// Bộ chặn spam số bàn: dựa trên các số spam thực tế có dạng
    /// <mã vùng> + 89 / 899 + ..., ví dụ 02968995251, 02518994536, 02889976159, 02489965320.
    static let landlineSpamNote = "Spam số bàn"
    static var landlineSpam: [BlockRule] {
        [
            BlockRule(kind: .prefix, value: "02**899****", note: landlineSpamNote + " (mọi mã vùng 4 số)"),
            BlockRule(kind: .prefix, value: "02489******", note: landlineSpamNote + " (Hà Nội)"),
            BlockRule(kind: .prefix, value: "02889******", note: landlineSpamNote + " (TP.HCM)"),
            BlockRule(kind: .prefix, value: "02888******", note: landlineSpamNote + " (TP.HCM)"),
        ]
    }
}

enum RuleExpander {
    /// Gộp các khoảng chồng lấn / liền kề, trả về danh sách đã sắp xếp tăng dần.
    static func merge(_ intervals: [NumberInterval]) -> [NumberInterval] {
        let sorted = intervals.sorted { $0.start < $1.start }
        var out: [NumberInterval] = []
        out.reserveCapacity(sorted.count)
        for iv in sorted {
            if let last = out.last, iv.start <= last.end &+ 1 {
                out[out.count - 1] = NumberInterval(start: last.start, end: max(last.end, iv.end))
            } else {
                out.append(iv)
            }
        }
        return out
    }

    static func mergedIntervals(rules: [BlockRule], exceptions: [BlockRule] = [], countryCode: String) -> [NumberInterval] {
        let ivs = rules.filter(\.enabled).flatMap { (try? $0.resolveAll(countryCode: countryCode).get()) ?? [] }
        let holes = exceptions.filter(\.enabled).flatMap { (try? $0.resolveAll(countryCode: countryCode).get()) ?? [] }
        return subtract(merge(ivs), holes)
    }

    /// Bỏ các khoảng "holes" (số được bỏ chặn) ra khỏi danh sách đã gộp "base".
    static func subtract(_ base: [NumberInterval], _ holes: [NumberInterval]) -> [NumberInterval] {
        let h = merge(holes)
        guard !h.isEmpty else { return base }
        var out: [NumberInterval] = []
        out.reserveCapacity(base.count + h.count)
        var j = 0
        for iv in base {
            var s = iv.start
            while j < h.count && h[j].end < s { j += 1 }
            var k = j
            while k < h.count && h[k].start <= iv.end && s <= iv.end {
                if h[k].start > s { out.append(NumberInterval(start: s, end: h[k].start - 1)) }
                s = max(s, h[k].end &+ 1)
                k += 1
            }
            if s <= iv.end { out.append(NumberInterval(start: s, end: iv.end)) }
        }
        return out
    }

    static func totalCount(_ merged: [NumberInterval]) -> Int64 {
        merged.reduce(0) { $0 + $1.count }
    }
}
