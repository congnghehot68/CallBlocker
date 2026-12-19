import SwiftUI

struct RuleEditView: View {
    @Environment(\.dismiss) private var dismiss
    @State var rule: BlockRule
    let countryCode: String
    var isException = false
    let onSave: (BlockRule) -> Void

    private var result: Result<[NumberInterval], RuleError> {
        rule.resolveAll(countryCode: countryCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kiểu chặn", selection: $rule.kind) {
                        ForEach(RuleKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    switch rule.kind {
                    case .single:
                        TextField("VD: 02968995251", text: $rule.value)
                            .keyboardType(.phonePad)
                    case .prefix:
                        TextField("VD: 0289******* hoặc 0289...", text: $rule.value)
                            .keyboardType(.numbersAndPunctuation)
                    case .range:
                        TextField("Từ số, VD: 02968995251", text: $rule.value)
                            .keyboardType(.phonePad)
                        TextField("Đến số, VD: 02968995299 hoặc chỉ 299", text: $rule.endValue)
                            .keyboardType(.phonePad)
                    case .count:
                        TextField("Số bắt đầu, VD: 02968995251", text: $rule.value)
                            .keyboardType(.phonePad)
                        TextField("Số lượng, VD: 100", text: $rule.endValue)
                            .keyboardType(.numberPad)
                    }
                    TextField("Ghi chú (tuỳ chọn)", text: $rule.note)
                } footer: {
                    Text(hint)
                }

                if rule.kind == .prefix {
                    Section("Chọn nhanh") {
                        ForEach([("02**899****", "Spam số bàn mọi mã vùng 4 số"),
                                 ("02889******", "TP.HCM 02889…"),
                                 ("02489******", "Hà Nội 02489…"),
                                 ("0296899****", "An Giang 0296899…")], id: \.0) { item in
                            Button {
                                rule.value = item.0
                                if rule.note.isEmpty { rule.note = item.1 }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.0).font(.body.monospacedDigit())
                                    Text(item.1).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Xem trước") {
                    switch result {
                    case .success(let ivs):
                        let total = ivs.reduce(Int64(0)) { $0 + $1.count }
                        LabeledContent("Số lượng", value: total.formatted())
                        if ivs.count > 1 {
                            LabeledContent("Gồm", value: "\(ivs.count) dải")
                        }
                        LabeledContent("Từ", value: "+\(ivs.first!.start)")
                        if total > 1 {
                            LabeledContent("Đến", value: "+\(ivs.last!.end)")
                        }
                        if ivs.count > 1 {
                            Text("Ví dụ: " + ivs.prefix(3).map { "+\($0.start)…" }.joined(separator: ", ") + (ivs.count > 3 ? " …" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if total > AppConfig.sliceSize {
                            Text("Dải lớn: sẽ được chia cho \(Int((total + AppConfig.sliceSize - 1) / AppConfig.sliceSize)) mục \"Chặn Số\". Nhớ bật đủ các mục này trong Cài đặt.")
                                .foregroundStyle(.orange).font(.footnote)
                        }
                        if total > AppConfig.maxEntries {
                            Text("Dải này quá lớn (sức chứa tối đa \(AppConfig.maxEntries.formatted()) số). Hãy dùng đầu số dài hơn.")
                                .foregroundStyle(.red).font(.footnote)
                        }
                    case .failure(let e):
                        Text(rule.value.isEmpty ? "Nhập số để xem trước." : (e.errorDescription ?? "Không hợp lệ"))
                            .foregroundStyle(rule.value.isEmpty ? .secondary : Color.red)
                    }
                }
            }
            .navigationTitle(isException ? "Bỏ chặn" : "Quy tắc chặn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        onSave(rule)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    private var isValid: Bool {
        if case .success(let ivs) = result { return ivs.reduce(Int64(0)) { $0 + $1.count } <= AppConfig.maxEntries }
        return false
    }

    private var hint: String {
        switch rule.kind {
        case .single:
            return "Chặn đúng một số."
        case .prefix:
            return "Mỗi dấu * thay cho một chữ số, đặt được cả ở giữa. 02**899**** chặn mọi số dạng 02xx899xxxx (1.000.000 số, mọi mã vùng).\n"
                 + "Viết \"0296899525...\" hoặc chỉ \"0243\" thì app tự thêm * cho đủ độ dài (số bàn 11 số, di động 10 số)."
        case .range:
            return "Chặn mọi số giữa hai số (gồm cả hai đầu). Ô \"Đến\" có thể chỉ ghi phần đuôi: 02968995251 → 299 nghĩa là đến 02968995299."
        case .count:
            return "Chặn N số liên tiếp: 02968995251 + 100 chặn từ 02968995251 đến 02968995350."
        }
    }
}
