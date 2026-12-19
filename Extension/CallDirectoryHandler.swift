import Foundation
import CallKit

/// Dùng chung cho mọi extension "Chặn Số 1…N".
/// Mỗi extension đọc CBSliceIndex (0, 1, 2…) trong Info.plist và chỉ nạp
/// phần danh sách của mình: số thứ [slice * sliceSize, (slice + 1) * sliceSize).
final class CallDirectoryHandler: CXCallDirectoryProvider {

    private var sliceIndex: Int {
        (Bundle.main.object(forInfoDictionaryKey: "CBSliceIndex") as? Int) ?? 0
    }

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self

        if context.isIncremental {
            context.removeAllBlockingEntries()
        }

        let slice = sliceIndex
        // Danh sách tích hợp sẵn (luôn có) + số chặn/bỏ chặn thêm trong app (qua App Group hoặc Keychain)
        let payload = SharedChannel.load()
        let cc = payload?.countryCode ?? AppConfig.defaultCountryCode
        let rules = BuiltInRules.load() + (payload?.rules ?? [])
        let merged = RuleExpander.mergedIntervals(rules: rules, exceptions: payload?.exceptions ?? [], countryCode: cc)

        let skip = Int64(slice) * AppConfig.sliceSize   // bỏ qua bấy nhiêu số đầu
        let limit = AppConfig.sliceSize
        var offset: Int64 = 0                            // vị trí toàn cục của số đầu khoảng hiện tại
        var added: Int64 = 0

        // CallKit yêu cầu số tăng dần, không trùng → merged đã sắp xếp & gộp.
        for iv in merged {
            if added >= limit { break }
            let nextOffset = offset + iv.count
            defer { offset = nextOffset }
            if nextOffset <= skip { continue }

            var n = iv.start + max(0, skip - offset)
            while n <= iv.end && added < limit {
                autoreleasepool {
                    let chunkEnd = min(iv.end, n + 9_999)
                    while n <= chunkEnd && added < limit {
                        context.addBlockingEntry(withNextSequentialPhoneNumber: n)
                        added += 1
                        n += 1
                    }
                }
            }
        }

        RuleStore.recordLoad(slice: slice, count: added)
        SharedChannel.writeAck(slice: slice, ExtensionAck(count: added, payloadDate: payload?.updatedAt))
        context.completeRequest()
    }
}

extension CallDirectoryHandler: CXCallDirectoryExtensionContextDelegate {
    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        NSLog("CallBlocker extension \(sliceIndex) failed: \(error.localizedDescription)")
    }
}
