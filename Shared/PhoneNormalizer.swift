import Foundation

/// Chuẩn hoá số điện thoại về dạng quốc tế không dấu "+", ví dụ:
///   0901234567      -> 84901234567
///   +84 90 123 4567 -> 84901234567
///   0084901234567   -> 84901234567
///   090123****      -> 8490123xxxx   (allowWildcard)
///   0296899525...   -> 84296899525x  (allowWildcard + autoFill: tự thêm * cho đủ độ dài)
///   0296899         -> 84296899xxxx  (allowWildcard + autoFill)
///   02**899****     -> 842xx899xxxx  (dấu * ở giữa: mọi mã vùng)
enum PhoneNormalizer {
    static func normalize(_ raw: String,
                          countryCode: String,
                          allowWildcard: Bool,
                          autoFill: Bool = false) -> Result<String, RuleError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return .failure(.empty) }

        let hasEllipsis = trimmed.contains("...") || trimmed.contains("…")
        let hasPlus = trimmed.hasPrefix("+")
        var s = ""
        for ch in trimmed {
            if ch >= "0" && ch <= "9" {
                s.append(ch)
            } else if allowWildcard && (ch == "*" || ch == "x") {
                s.append("x")
            }
            // bỏ qua khoảng trắng, dấu chấm, gạch ngang, ngoặc...
        }
        guard !s.isEmpty else { return .failure(.invalidNumber) }

        let cc = countryCode.filter { $0 >= "0" && $0 <= "9" }
        if hasPlus {
            // đã có mã quốc gia
        } else if s.hasPrefix("00") {
            s.removeFirst(2)
        } else if s.hasPrefix("0") {
            s = cc + s.dropFirst()
        } else if !(s.hasPrefix(cc) && s.count >= 11) {
            s = cc + s
        }

        // Dấu * được phép ở giữa (02**899****) và ở cuối; tối đa 4 dấu * ở giữa
        if s.first == "x" { return .failure(.invalidNumber) }
        if let lastDigit = s.lastIndex(where: { $0 != "x" }) {
            let middle = s[...lastDigit].filter { $0 == "x" }.count
            if middle > 4 { return .failure(.tooManyMiddleWildcards) }
        }

        // Tự thêm * cho đủ độ dài số (khi viết "..." hoặc chỉ ghi đầu số)
        if allowWildcard && autoFill && (hasEllipsis || !s.contains("x")) {
            if let full = expectedLength(international: s, countryCode: cc), s.count < full {
                s += String(repeating: "x", count: full - s.count)
            } else if hasEllipsis && !s.contains("x") {
                return .failure(.unknownLength)
            }
        }

        guard (6...15).contains(s.count) else { return .failure(.tooShortOrLong) }
        return .success(s)
    }

    /// Độ dài đầy đủ (dạng quốc tế) của số Việt Nam:
    ///   số bàn 02x…  : 0 + 10 chữ số  -> 84 + 10 = 12
    ///   di động 03/05/07/08/09 : 0 + 9 -> 84 + 9  = 11
    /// Các nước khác / đầu số 1800, 1900: không đoán được -> nil.
    static func expectedLength(international s: String, countryCode cc: String) -> Int? {
        guard cc == "84", s.hasPrefix("84"), s.count > 2 else { return nil }
        let first = s[s.index(s.startIndex, offsetBy: 2)]
        switch first {
        case "2": return 12
        case "3", "5", "7", "8", "9": return 11
        default: return nil
        }
    }

    /// Chỉ lấy chữ số trong chuỗi.
    static func digits(_ raw: String) -> String {
        raw.filter { $0 >= "0" && $0 <= "9" }
    }
}
