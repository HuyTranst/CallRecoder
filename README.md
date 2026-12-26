# CALL RECORDER PRO – PROFESSIONAL iOS

Ứng dụng iOS chuyên nghiệp (Swift + SwiftUI) dùng để **ghi âm, quản lý, lưu trữ, phân loại, tìm kiếm tiếng Việt không dấu, chuyển giọng nói thành văn bản (AI) và phát lại** các bản ghi âm cuộc gọi.

Repository chính thức: `https://github.com/HuyTranst/CallRecoder`

---

## 1. Tính năng đã triển khai & hoạt động

### Ghi âm & Nhập file (`AVFoundation`)
- Ghi âm trực tiếp qua Micro (`AVAudioRecorder`) với sóng âm thời gian thực (live audio meter), hỗ trợ **Tạm dừng / Tiếp tục / Hoàn thành**, phát nền (`UIBackgroundModes: audio`), tự động lưu checkpoint mỗi 5 giây để khôi phục nếu app bị đóng đột ngột hoặc bị gián đoạn cuộc gọi.
- Hỗ trợ 3 mức chất lượng (`64 kbps`, `128 kbps`, `256 kbps`) và 3 định dạng (`M4A/AAC`, `WAV/PCM`, `CAF`).
- Hiển thị trạng thái rõ ràng: `Đang ghi âm`, `Đang tạm dừng`, `Đã hoàn thành`, `Không hỗ trợ ghi âm nguồn âm thanh này`.
- Yêu cầu xác nhận đồng ý ghi âm minh bạch của các bên tham gia trước khi bắt đầu.
- Nhập file âm thanh từ **Files**, **Voice Memos**, **AirDrop** hoặc bản ghi từ iOS 18.1+.
- Tự động đặt tên file chuẩn: `YYYY-MM-DD_HH-MM_TenLienHe_NguonGoi.m4a`.

### Tìm kiếm thông minh & Bộ lọc nâng cao
- **Tìm kiếm tiếng Việt không dấu & không phân biệt hoa/thường**: ví dụ gõ `nguyen van a` sẽ tìm thấy `Nguyễn Văn A`, `NGUYỄN VĂN A`, `nguyễn văn a`, `Nguyen Van A` (hỗ trợ cả `đ/Đ -> d`).
- **Tìm số điện thoại thông minh**: tự động bỏ qua khoảng trắng, dấu chấm, dấu gạch ngang, dấu ngoặc và chuyển `+84` <-> `0`.
- **Tìm kiếm gần đúng (Levenshtein fuzzy matching)** và **gợi ý kết quả theo thời gian thực** khi đang nhập.
- **Tìm theo câu nói, ghi chú, nhãn, ngày/tháng/năm, "hôm nay", "hôm qua"**.
- **Bộ lọc nâng cao kết hợp nhiều điều kiện cùng lúc**: Từ ngày đến ngày, chọn riêng Ngày/Tháng/Năm, giờ bắt đầu, thời lượng, nguồn cuộc gọi, tên liên hệ, số điện thoại, chỉ bản ghi có ghi chú, chỉ yêu thích, chỉ bản ghi có văn bản AI.

### Trình phát âm thanh chuyên nghiệp
- Phát/tạm dừng, tua tới/lùi 15s, thanh tiến trình, phát liên tục nhiều bản ghi trong hàng đợi.
- Tốc độ phát: `0.5x`, `0.75x`, `1x`, `1.25x`, `1.5x`, `2x`.
- Phát nền và điều khiển từ màn hình khóa (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`).
- Hiển thị sóng âm thật (`AVAssetReader`) có thể chạm/kéo để tua, đánh dấu đoạn âm thanh quan trọng (`Bookmarks`).
- **Cắt và lưu đoạn âm thanh** thành bản ghi mới (`AVAssetExportSession`).

### AI Tiếng Việt On-Device (`Speech` & `NaturalLanguage`)
- Chuyển giọng nói thành văn bản tiếng Việt (`vi-VN`), ưu tiên xử lý trên thiết bị (`requiresOnDeviceRecognition`) để bảo vệ quyền riêng tư.
- Tóm tắt nội dung cuộc trò chuyện, tự động nhận diện chủ đề, đánh dấu đoạn hội thoại quan trọng và tạo ghi chú nhanh.

### Quản lý danh bạ, Bảo mật & Sao lưu
- Thêm/sửa liên hệ thủ công (nhiều số điện thoại, Zalo, Facebook, ảnh đại diện), xem lịch sử ghi âm theo từng người. Không tự ý truy cập danh bạ hệ thống.
- Khóa ứng dụng bằng **Face ID / Touch ID** + **mật khẩu dự phòng 4 số** (lưu hash SHA-256), tự động khóa khi thoát ứng dụng, che mờ màn hình xem trước trong App Switcher, ẩn nội dung bản ghi khi xem trước.
- **Mã hóa AES-GCM (CryptoKit)** cho file âm thanh nhạy cảm; thùng rác khôi phục hoặc xóa vĩnh viễn.
- Xuất file `.m4a`, danh sách `.csv` (UTF-8 BOM), bản chép lời `.txt`, chia sẻ qua **AirDrop / Files / iCloud Drive**, sao lưu & khôi phục toàn bộ dữ liệu qua gói `.crpbackup`.
- Kiểm tra dung lượng trống trên iPhone và cảnh báo khi dưới 200 MB.

---

## 2. Danh sách chức năng bị giới hạn bởi iOS & Giải pháp thay thế

Ứng dụng tuân thủ tuyệt đối cơ chế bảo mật, quyền riêng tư và Sandbox của iOS (không dùng private API hay vượt rào sandbox):

| Nguồn âm thanh | Trạng thái trên iOS | Giới hạn kỹ thuật của iOS | Giải pháp thay thế hợp lệ trong ứng dụng |
| :--- | :--- | :--- | :--- |
| **Micro trực tiếp** | **Hỗ trợ đầy đủ** | Cần người dùng cấp quyền Micro. | Ghi âm trực tiếp qua `AVAudioRecorder`, hỗ trợ ghi nền. |
| **Cuộc gọi SIM (Điện thoại)** | **Không hỗ trợ thu âm nội bộ** | iOS không cấp public API cho ứng dụng bên thứ 3 đọc luồng âm thanh baseband/cellular. | 1) Chọn chế độ **Micro + Loa ngoài** khi bật loa ngoài cuộc gọi (với sự đồng ý của các bên).<br>2) **Nhập file** bản ghi từ tính năng ghi âm cuộc gọi gốc trên iOS 18.1+ hoặc thiết bị ngoài. |
| **Cuộc gọi Zalo** | **Không hỗ trợ thu âm nội bộ** | iOS Sandbox cô lập luồng âm thanh nội bộ giữa các ứng dụng. | 1) Chọn chế độ **Micro + Loa ngoài**.<br>2) **Nhập file** ghi âm từ Files/AirDrop. |
| **Cuộc gọi Facebook Messenger** | **Không hỗ trợ thu âm nội bộ** | iOS Sandbox cô lập luồng âm thanh nội bộ giữa các ứng dụng. | 1) Chọn chế độ **Micro + Loa ngoài**.<br>2) **Nhập file** ghi âm từ Files/AirDrop. |
| **Cuộc gọi VoIP khác** | **Không hỗ trợ thu âm nội bộ** | Tương tự trên, app thứ 3 không thể thu âm audio nội bộ của app VoIP khác. | Dùng **Micro + Loa ngoài** hoặc **Nhập file**. |

Khi người dùng chọn phương thức **Thu âm nội bộ hệ thống** cho các nguồn SIM/Zalo/Messenger/VoIP, ứng dụng sẽ thông báo rõ trạng thái **`Không hỗ trợ ghi âm nguồn âm thanh này`** và hướng dẫn chuyển sang phương thức hợp lệ.

---

## 3. Hướng dẫn build IPA tự động qua GitHub Actions

Repository đã tích hợp sẵn workflow `.github/workflows/build-ipa.yml`:
1. Cài đặt **XcodeGen** trên runner `macos-15` và sinh `CallRecorderPro.xcodeproj` từ `project.yml` (Deployment Target: `iOS 15.0`).
2. Chạy **Unit Tests** (`CallRecorderProTests`) trên iOS Simulator để kiểm tra logic tìm kiếm tiếng Việt không dấu, chuẩn hóa SĐT, đặt tên file, lọc nâng cao, mã hóa AES-GCM và tóm tắt NLP.
3. Biên dịch bản `Release` không ký (`CODE_SIGNING_ALLOWED=NO`) và đóng gói thành `CallRecorderPro.ipa`.
4. Tải lên **GitHub Actions Artifacts** (`CallRecorderPro-TrollStore-IPA`) và tạo **GitHub Release** khi chạy thủ công (`workflow_dispatch` với `create_release = true`).

### Tự build trên máy Mac (tùy chọn)
```bash
brew install xcodegen
xcodegen generate
xcodebuild -project CallRecorderPro.xcodeproj -scheme CallRecorderPro -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -archivePath build/CallRecorderPro.xcarchive archive CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""
mkdir -p build/Payload
cp -r build/CallRecorderPro.xcarchive/Products/Applications/CallRecorderPro.app build/Payload/
cd build && zip -r -9 CallRecorderPro.ipa Payload
```

---

## 4. Hướng dẫn cài đặt bằng TrollStore

> **Lưu ý tương thích:** TrollStore chỉ hoạt động trên các thiết bị iPhone/iPad chạy phiên bản iOS tương thích với lỗ hổng CoreTrust (ví dụ iOS 14.0 – 16.6.1, 16.7 RC, và 17.0 tùy thiết bị/chip). Ứng dụng **không** yêu cầu tài khoản Apple Developer trả phí hay chứng chỉ ký khi cài qua TrollStore, nhưng không thể cài trực tiếp bằng TrollStore trên các phiên bản iOS mới hơn không hỗ trợ TrollStore.

1. Vào tab **Actions** (chọn workflow **Build CallRecorderPro IPA (TrollStore)**) hoặc tab **Releases** trên GitHub.
2. Tải về tệp `CallRecorderPro.ipa`.
3. Mở tệp `CallRecorderPro.ipa` trên iPhone bằng ứng dụng **TrollStore** và chọn **Install**.
4. Mở **Call Recorder Pro**, cấp quyền Micro (và Face ID / Nhận dạng giọng nói khi sử dụng).

---

## 5. Hướng dẫn sử dụng nhanh (5 Tab)

1. **Trang chủ**: Xem tổng số bản ghi, tổng thời lượng, thống kê hôm nay/tháng này, truy cập nhanh Ghi âm, Tìm kiếm, Nhập file và các bản ghi gần đây.
2. **Ghi âm**: Chọn nguồn cuộc gọi và phương thức thu âm, xác nhận đồng ý ghi âm, theo dõi sóng âm trực tiếp và trạng thái rõ ràng (`Đang ghi âm`, `Đang tạm dừng`, `Đã hoàn thành`).
3. **Tìm kiếm**: Gõ tên không dấu, số điện thoại, tài khoản Zalo/Facebook, từ khóa ghi chú hoặc câu nói trong bản ghi; nhấn biểu tượng bộ lọc để kết hợp nhiều điều kiện nâng cao.
4. **Thư viện**: Xem tất cả bản ghi, nhóm theo liên hệ, xem mục yêu thích, khôi phục/xóa vĩnh viễn trong Thùng rác, quản lý Danh bạ thủ công, hoặc chọn nhiều bản ghi để xuất M4A/CSV. Chạm vào bản ghi để mở **Trình phát âm thanh** (tốc độ 0.5x–2x, waveform, đánh dấu, cắt đoạn, AI Speech-to-Text).
5. **Cài đặt**: Tùy chỉnh chất lượng, định dạng, giao diện Sáng/Tối, Face ID, mật khẩu 4 số, mã hóa AES-GCM, sao lưu/khôi phục `.crpbackup` và kiểm tra dung lượng.
