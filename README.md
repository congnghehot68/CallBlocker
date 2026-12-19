# Chặn Số – App iOS chặn số điện thoại & dải số

App SwiftUI dùng **CallKit Call Directory Extension** (cơ chế chặn cuộc gọi chính thức của iOS).

## Tính năng
| Dạng | Ví dụ | Ý nghĩa |
|---|---|---|
| Một số | `02968995251` | chặn đúng số đó |
| Đầu số | `0289*******` | mỗi `*` là 1 chữ số → 10.000.000 số |
| Đầu số tự đủ độ dài | `0296899525...` hoặc `0243` | tự thêm `*` (số bàn 11 số, di động 10 số) |
| Dấu * ở giữa | `02**899****` | mọi mã vùng: 02xx899xxxx (tối đa 4 dấu * ở giữa) |
| Từ – đến | `02968995251-02968995299` | mọi số trong khoảng |
| Từ – đến viết tắt | `02968995251-299` | đến `02968995299` |
| Số lượng | `02968995251 +100` | 100 số liên tiếp |

- **Bộ chặn spam số bàn** (bấm + › "Bộ chặn spam số bàn"): `02**899****`, `02489******`, `02889******`, `02888******`, tổng khoảng 4 triệu số, cần bật "Chặn Số 1" và "Chặn Số 2"
- **Dán nhiều số** cùng lúc, mỗi dòng một dạng bất kỳ ở trên
- Bật/tắt từng quy tắc, vuốt để xoá, thêm ghi chú
- **Kiểm tra** một số có đang bị chặn hay không, và bị chặn bởi quy tắc nào
- Tự gộp các dải trùng nhau, hiện tổng số lượng số bị chặn
- Số bắt đầu bằng `0` được tự đổi sang mã quốc gia (mặc định +84, đổi được trong app)

## Cấu trúc
```
project.yml                 # cấu hình XcodeGen (sinh bằng scripts/gen_project.py)
scripts/gen_project.py      # sinh project.yml với N extension
App/                        # giao diện SwiftUI
Shared/                     # model, chuẩn hoá số, lưu trữ (dùng chung app + extension)
Extension/                  # Call Directory Extension (dùng chung cho 6 extension "Chặn Số 1…6")
.github/workflows/build.yml # build trên GitHub Actions (macOS)
```

## Đổi Bundle ID (bắt buộc trước khi ký)
Thay `com.example.callblocker` và `group.com.example.callblocker` bằng ID của bạn ở **2 nơi**:
1. `scripts/gen_project.py` (biến `BUNDLE`, `GROUP`), rồi chạy `python3 scripts/gen_project.py`
2. `Shared/AppConfig.swift`

## Cách build

### Cách 1: có máy Mac + Xcode (khuyên dùng)
```bash
brew install xcodegen
xcodegen generate
open CallBlocker.xcodeproj
```
Chọn Team ở **Signing & Capabilities** cho tất cả target (CallBlocker và CallBlockerExtension1…6), cắm iPhone vào rồi bấm Run.

### Cách 2: GitHub Actions (không cần Mac)
Push lên GitHub, vào tab **Actions** rồi tải artifact `CallBlocker-unsigned.ipa`.
IPA này **chưa ký**, nên bạn cần cài bằng Sideloadly / AltStore (đăng nhập Apple ID để ký lại).
Khi ký lại, nhớ chọn giữ App Group / entitlements để app và extension đọc chung dữ liệu.

## Sau khi cài
1. Mở app, thêm số hoặc dải số cần chặn
2. Vào **Cài đặt › Điện thoại › Chặn & ID cuộc gọi** rồi bật các mục **Chặn Số 1, 2, …** mà app báo cần bật (danh sách lớn như `0289*******` cần 5 mục)
3. Quay lại app, bấm **Áp dụng thay đổi**

## Giới hạn cần biết
- iOS không hỗ trợ ký tự đại diện, nên mỗi dải được bung ra thành từng số. Mỗi extension nạp tối đa **2.000.000 số**; app có **6 extension** nên tổng sức chứa là **12.000.000 số**. Cần nhiều hơn thì tăng `extensionCount` trong `AppConfig.swift` và chạy `python3 scripts/gen_project.py <số mới>`.
- Nạp 10 triệu số có thể mất vài phút. Nếu iOS báo dừng giữa chừng, hãy giảm `sliceSize` (ví dụ 1.000.000) và tăng số extension.
  - `****` (4 sao) = 10.000 số, `*****` = 100.000 số, `******` = 1.000.000 số
- Cuộc gọi bị chặn sẽ không đổ chuông và không hiện thông báo, nhưng vẫn có thể xuất hiện trong nhật ký cuộc gọi tuỳ phiên bản iOS.
- Chỉ chặn được cuộc gọi điện thoại thường (và FaceTime). Không chặn được cuộc gọi Zalo / Messenger / WhatsApp.
- Cần iOS 16 trở lên.
