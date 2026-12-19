import SwiftUI

/// Dán nhiều số / dải số cùng lúc, mỗi dòng một mục (hoặc cách nhau bằng dấu phẩy, chấm phẩy).
/// Hỗ trợ mọi dạng mà RuleParser hiểu.
struct BulkImportView: View {
    @Environment(\.dismiss) private var dismiss
    let countryCode: String
    let onImport: ([BlockRule]) -> Void

    @State private var text = ""
    @State private var note = ""

    private var parsed: (valid: [BlockRule], invalid: [String], total: Int64) {
        let tokens = text
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var valid: [BlockRule] = []
        var invalid: [String] = []
        var total: Int64 = 0
        for t in tokens {
            guard var r = RuleParser.parse(t) else { continue }
            r.note = note
            if case .success(let n) = r.totalCount(countryCode: countryCode), n <= AppConfig.maxEntries {
                valid.append(r)
                total += n
            } else {
                invalid.append(t)
            }
        }
        return (valid, invalid, total)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 180)
                        .font(.body.monospacedDigit())
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Mỗi dòng một số hoặc một dải")
                } footer: {
                    Text("""
                    Các dạng được hỗ trợ:
                    02968995251            một số
                    0289*******            đầu số (mỗi * là 1 chữ số)
                    0296899525...          đầu số, tự thêm cho đủ độ dài
                    02**899****            * ở giữa: mọi mã vùng
                    02968995251-02968995299  từ – đến
                    02968995251-299        từ – đến, viết tắt đuôi
                    02968995251 +100       100 số liên tiếp
                    """)
                    .font(.caption.monospaced())
                }
                Section {
                    TextField("Ghi chú chung (tuỳ chọn)", text: $note)
                }
                let p = parsed
                Section {
                    Text("Hợp lệ: \(p.valid.count) mục · \(p.total.formatted()) số")
                    if !p.invalid.isEmpty {
                        Text("Không hợp lệ (bỏ qua): " + p.invalid.prefix(10).joined(separator: ", "))
                            .foregroundStyle(.red).font(.footnote)
                    }
                }
            }
            .navigationTitle("Dán nhiều số")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Thêm") {
                        onImport(parsed.valid)
                        dismiss()
                    }
                    .disabled(parsed.valid.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Dán từ clipboard") {
                        if let s = UIPasteboard.general.string { text += (text.isEmpty ? "" : "\n") + s }
                    }
                }
            }
        }
    }
}
