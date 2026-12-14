# Shooboosha — Ứng Dụng Điều Khiển Xe Cứu Hỏa Mini (Flutter + Bluetooth HC-06)

Ứng dụng Android thời gian thực được thiết kế theo kiến trúc **Clean Architecture + Riverpod** để dò sóng, kết nối và điều khiển xe cứu hỏa mini qua module **Bluetooth Classic HC-06 (SPP / RFCOMM — UART 9600 baud)**.

## Tính Năng Chính

- **Dò sóng & Kết nối Bluetooth HC-06 trực tiếp:**
  - Tự động quét thiết bị Bluetooth Classic xung quanh (`startDiscovery`) và liệt kê thiết bị đã ghép đôi, ưu tiên nhận diện nhanh module **`HC-06`** kèm cường độ sóng (`RSSI dBm`).
  - Hỗ trợ tự động dò & kết nối nhanh theo tên `HC-06` ngay lần đầu bấm **Kết nối**, lưu địa chỉ MAC vào `SharedPreferences` cho các lần kết nối tiếp theo, và tự phát hiện mất sóng Bluetooth (`ACL_DISCONNECTED` / RFCOMM EOF).
- **Chế độ Giả lập tích hợp (Mock HC-06):** Hỗ trợ mô phỏng cảm biến lửa, khói, siêu âm đo vật cản và 3 chế độ vận hành để kiểm thử toàn diện khi không có xe vật lý.
- **Buồng lái điều khiển thời gian thực:**
  - **Joystick ảo 2D:** Mượt mà, chỉ truyền mã lệnh hướng (`F\n`, `B\n`, `L\n`, `R\n`) khi chuyển vùng hướng (tránh tràn bộ đệm UART 9600 baud) và gửi tức thì lệnh dừng (`S\n`) ngay khi thả tay.
  - **Điều khiển cơ cấu chấp hành:** Góc quay servo vòi phun (`0°–180°` -> `V<góc>\n`, throttle `70ms`), bật/tắt máy bơm nước (`P\n`).
  - **3 Chế độ Thủ công `[M]` / Tự động `[A]` / Trực chiến `[W]`:** Tự động khóa an toàn điều khiển tay khi xe chạy `Auto` / `Standby` và hỗ trợ nút dừng khẩn cấp giành lại quyền điều khiển.
- **Hỗ trợ xoay màn hình mượt mà:** Bố cục thích ứng tự động giữa **Portrait** và **Landscape** (tay cầm Gamepad 2 ngón cái) mà vẫn giữ nguyên kết nối RFCOMM Bluetooth và dữ liệu Telemetry.

## Đặc Tả Giao Thức Bluetooth HC-06 & Arduino

Xem chi tiết bảng mã lệnh gửi/nhận UART 9600 baud tại file [PROTOCOL.md](PROTOCOL.md).

## Thiết Lập Nhanh Lệnh `flutter` Trên Windows

Bộ cài Flutter SDK đã được đặt tại `C:\Users\phamk\AppData\Local\flutter\bin`. Nếu Terminal báo lỗi `flutter is not recognized`, chạy lệnh PowerShell:

```powershell
$env:Path += ";$env:LOCALAPPDATA\flutter\bin"
```

## Lệnh Chạy & Kiểm Chứng

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
```
