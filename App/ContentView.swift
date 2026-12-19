import SwiftUI

struct ContentView: View {
    @StateObject private var vm = BlockerViewModel()
    @Environment(\.scenePhase) private var scenePhase

    @State private var editingRule: BlockRule?
    @State private var editingException: BlockRule?
    @State private var showImport = false
    @State private var checkInput = ""
    @State private var checkResult = ""

    var body: some View {
        NavigationStack {
            List {
                statusSection
                builtInSection
                rulesSection
                exceptionsSection
                checkSection
                settingsSection
                diagnosticsSection
            }
            .navigationTitle("Chặn Số")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { editingRule = BlockRule(kind: .single, value: "") } label: {
                            Label("Thêm một số", systemImage: "phone.down")
                        }
                        Button { editingRule = BlockRule(kind: .prefix, value: "") } label: {
                            Label("Thêm đầu số (dải)", systemImage: "number")
                        }
                        Button { editingRule = BlockRule(kind: .range, value: "") } label: {
                            Label("Thêm khoảng từ – đến", systemImage: "arrow.left.and.right")
                        }
                        Button { editingRule = BlockRule(kind: .count, value: "") } label: {
                            Label("Thêm số đầu + số lượng", systemImage: "plus.square.on.square")
                        }
                        Divider()
                        Button { editingException = BlockRule(kind: .single, value: "") } label: {
                            Label("Bỏ chặn một số / dải", systemImage: "phone.arrow.up.right")
                        }
                        Divider()
                        Button { vm.addLandlineSpamPreset() } label: {
                            Label("Bộ chặn spam số bàn (02…89…)", systemImage: "shield.lefthalf.filled")
                        }
                        Button { showImport = true } label: {
                            Label("Dán nhiều số", systemImage: "doc.on.clipboard")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { applyBar }
            .sheet(item: $editingRule) { rule in
                RuleEditView(rule: rule, countryCode: vm.countryCode) { vm.upsert($0) }
            }
            .sheet(item: $editingException) { rule in
                RuleEditView(rule: rule, countryCode: vm.countryCode, isException: true) { vm.upsertException($0) }
            }
            .sheet(isPresented: $showImport) {
                BulkImportView(countryCode: vm.countryCode) { vm.addMany($0) }
            }
            .alert("Thông báo", isPresented: Binding(
                get: { vm.alertMessage != nil },
                set: { if !$0 { vm.alertMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(vm.alertMessage ?? "")
            }
        }
        .onAppear { vm.refreshStatus() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { vm.refreshStatus() }
        }
    }

    // MARK: - Sections

    private var statusSection: some View {
        Section {
            let missing = vm.missingExtensions
            if missing.isEmpty {
                Label(vm.neededSlices == 1 ? "Đã bật chặn cuộc gọi"
                                           : "Đã bật đủ \(vm.neededSlices) mục Chặn Số",
                      systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Cần bật thêm quyền chặn cuộc gọi", systemImage: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                    Text("Vào Cài đặt › Ứng dụng › Điện thoại › Chặn & ID cuộc gọi, rồi bật: "
                         + missing.map { "\"Chặn Số \($0)\"" }.joined(separator: ", ") + ".")
                        .font(.footnote).foregroundStyle(.secondary)
                    if vm.neededSlices > 1 {
                        Text("Danh sách có \(vm.mergedTotal.formatted()) số nên được chia thành \(vm.neededSlices) phần, mỗi phần tối đa \(AppConfig.sliceSize.formatted()) số.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Mở Cài đặt") { vm.openSettings() }
                        .buttonStyle(.bordered)
                }
                .padding(.vertical, 4)
            }
            if let t = vm.lastAckText {
                Text(t).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var builtInSection: some View {
        Section {
            ForEach(vm.builtInRules) { rule in
                HStack(spacing: 12) {
                    Image(systemName: "lock.shield.fill").foregroundStyle(.red).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rule.displayText(countryCode: vm.countryCode))
                            .font(.body.monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if case .success(let n) = rule.totalCount(countryCode: vm.countryCode) {
                            Text("\(n.formatted()) số").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            Text("Danh sách tích hợp sẵn (\(vm.builtInRules.count))")
        } footer: {
            Text("Luôn được chặn. Muốn sửa: sửa file Shared/BuiltInRules.txt trên GitHub, build lại rồi cài lại bằng Sideloadly.")
        }
    }

    private var rulesSection: some View {
        Section {
            if vm.rules.isEmpty {
                Text("Chưa có số nào. Bấm + để thêm số hoặc dải số cần chặn.")
                    .foregroundStyle(.secondary)
                if vm.builtInRules.isEmpty {
                    Button {
                        vm.addLandlineSpamPreset()
                    } label: {
                        Label("Thêm nhanh bộ chặn spam số bàn", systemImage: "shield.lefthalf.filled")
                    }
                }
            }
            ForEach(vm.rules) { rule in
                RuleRow(rule: rule, countryCode: vm.countryCode) { vm.toggle(rule) }
                    .contentShape(Rectangle())
                    .onTapGesture { editingRule = rule }
            }
            .onDelete(perform: vm.delete)
        } header: {
            Text("Danh sách thêm trong app")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !vm.sharedDataWorks {
                    Text("⚠️ Bản cài này không có kênh chia sẻ dữ liệu (App Group/Keychain), nên số thêm ở đây CHƯA được chặn. Hãy thêm vào file BuiltInRules.txt.")
                        .foregroundStyle(.orange)
                    if !vm.rules.isEmpty {
                        Button {
                            UIPasteboard.general.string = vm.rulesAsText
                            vm.alertMessage = "Đã sao chép \(vm.rules.count) dòng. Mở file Shared/BuiltInRules.txt trên GitHub, dán vào cuối file rồi Commit."
                        } label: {
                            Label("Sao chép để dán vào BuiltInRules.txt", systemImage: "doc.on.doc")
                        }
                        .font(.footnote)
                    }
                }
                Text("Tổng cộng: \(vm.mergedTotal.formatted()) số (đã gộp phần trùng).")
                if vm.overLimit {
                    Text("Vượt giới hạn \(AppConfig.maxEntries.formatted()) số — phần dư sẽ không được chặn.")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var exceptionsSection: some View {
        Section {
            if vm.exceptions.isEmpty {
                Text("Chưa có. Dùng khi muốn nghe một số nằm trong dải bị chặn (ví dụ số bàn quen).")
                    .foregroundStyle(.secondary)
            }
            ForEach(vm.exceptions) { rule in
                RuleRow(rule: rule, countryCode: vm.countryCode, isException: true) { vm.toggle(rule) }
                    .contentShape(Rectangle())
                    .onTapGesture { editingException = rule }
            }
            .onDelete(perform: vm.deleteException)
            Button {
                editingException = BlockRule(kind: .single, value: "")
            } label: {
                Label("Thêm số bỏ chặn", systemImage: "plus.circle")
            }
        } header: {
            Text("Bỏ chặn (\(vm.exceptions.count))")
        } footer: {
            Text("Số ở đây luôn gọi được, kể cả khi nằm trong danh sách tích hợp sẵn. Vuốt sang trái để xoá.")
        }
    }

    private var checkSection: some View {
        Section("Kiểm tra / chặn nhanh một số") {
            HStack {
                TextField("Nhập số điện thoại", text: $checkInput)
                    .keyboardType(.phonePad)
                Button("Kiểm tra") { checkResult = vm.check(checkInput) }
                    .disabled(checkInput.isEmpty)
            }
            if !checkResult.isEmpty {
                Text(checkResult).font(.footnote)
            }
            if !checkInput.isEmpty {
                HStack {
                    Button(role: .destructive) {
                        vm.block(checkInput); checkResult = vm.check(checkInput)
                    } label: {
                        Label("Chặn số này", systemImage: "hand.raised.fill")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button {
                        vm.unblock(checkInput); checkResult = vm.check(checkInput)
                    } label: {
                        Label("Bỏ chặn", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                }
                .disabled(!vm.sharedDataWorks)
                if !vm.sharedDataWorks {
                    Text("Bản cài này không chặn/bỏ chặn thủ công được (không có kênh chia sẻ dữ liệu).")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }

    private var settingsSection: some View {
        Section {
            HStack {
                Text("Mã quốc gia mặc định")
                Spacer()
                Text("+")
                TextField("84", text: $vm.countryCode)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                    .multilineTextAlignment(.trailing)
            }
        } header: {
            Text("Cài đặt")
        } footer: {
            Text("Số bắt đầu bằng 0 sẽ được đổi sang mã quốc gia này (0901… → +84901…).")
        }
    }

    private var diagnosticsSection: some View {
        Section {
            DisclosureGroup("Thông tin kỹ thuật") {
                LabeledContent("App Group", value: RuntimeConfig.appGroup)
                    .font(.caption)
                LabeledContent("Truy cập App Group",
                               value: RuntimeConfig.appGroupAccessible ? "Được ✅" : "Không ❌")
                    .font(.caption)
                LabeledContent("Kênh chia sẻ", value: vm.channel ?? "Không có ❌")
                    .font(.caption)
                LabeledContent("Extension đã nhận DS thủ công",
                               value: vm.extensionReceivedManualList ? "Có ✅" : "Chưa")
                    .font(.caption)
                ForEach(Array(RuntimeConfig.extensionIDs.enumerated()), id: \.offset) { i, id in
                    LabeledContent("Chặn Số \(i + 1)", value: id)
                        .font(.caption2)
                }
            }
        } footer: {
            if !vm.sharedDataWorks {
                Text("Không có App Group lẫn Keychain dùng chung: chỉ danh sách tích hợp sẵn được chặn.")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var applyBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                vm.apply()
            } label: {
                HStack {
                    if vm.isApplying { ProgressView().tint(.white) }
                    Text(vm.isApplying ? (vm.progressText.isEmpty ? "Đang cập nhật…" : vm.progressText) :(vm.needsApply ? "Áp dụng thay đổi" : "Cập nhật lại danh sách chặn"))
                        .bold()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(vm.needsApply ? .red : .accentColor)
            .disabled(vm.isApplying)
            .padding()
        }
        .background(.bar)
    }
}

struct RuleRow: View {
    let rule: BlockRule
    let countryCode: String
    var isException = false
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isException ? "checkmark.circle.fill" : icon)
                .foregroundStyle(rule.enabled ? (isException ? .green : .red) : .gray)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.displayText(countryCode: countryCode))
                    .font(.body.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { rule.enabled }, set: { _ in onToggle() }))
                .labelsHidden()
        }
        .opacity(rule.enabled ? 1 : 0.5)
    }

    private var icon: String {
        switch rule.kind {
        case .single: return "phone.down.fill"
        case .prefix: return "number.square.fill"
        case .range:  return "arrow.left.and.right.square.fill"
        case .count:  return "plus.square.fill"
        }
    }

    private var subtitle: String {
        var parts: [String] = [rule.kind.title]
        if case .success(let n) = rule.totalCount(countryCode: countryCode) {
            parts.append("\(n.formatted()) số")
        } else {
            parts.append("không hợp lệ")
        }
        if !rule.note.isEmpty { parts.append(rule.note) }
        return parts.joined(separator: " · ")
    }
}
