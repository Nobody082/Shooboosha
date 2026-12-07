# Shooboosha — Ứng Dụng Điều Khiển Xe Cứu Hỏa Mini (Flutter + ESP-01)

Ứng dụng Android thời gian thực được thiết kế theo kiến trúc **Clean Architecture + Riverpod** để điều khiển và giám sát xe cứu hỏa mini qua module Wi-Fi **ESP-01 (ESP8266)** với giao thức **Raw TCP Compact ASCII**.

## Tính Năng Chính

- **Kết nối Wi-Fi TCP linh hoạt:** Cho phép nhập, kiểm tra định dạng (IPv4/Port) và lưu cấu hình gần nhất bằng `SharedPreferences` (mặc định `192.168.4.1:8888`), tích hợp cơ chế `PING`/`PONG` Heartbeat Watchdog phát hiện mất kết nối tức thì.
- **Chế độ Giả lập tích hợp (Mock ESP-01):** Hỗ trợ mô phỏng cảm biến lửa, siêu âm đo vật cản, mức pin và chế độ tự hành để kiểm thử toàn diện ngay trên điện thoại/máy ảo khi chưa nạp firmware phần cứng.
- **Buồng lái điều khiển thời gian thực:**
  - **Joystick ảo 2D:** Mượt mà, tự động giới hạn tần suất gói tin (`50ms` / 20Hz) tránh tràn bộ đệm ESP-01 và gửi tức thì lệnh dừng (`S\n`) ngay khi thả tay.
  - **Điều khiển cơ cấu chấp hành:** Giới hạn tốc độ động cơ (`0–100%`), góc quay servo vòi phun (`0°–180°`), bật/tắt máy bơm nước, bật/tắt còi hú & đèn cảnh báo.
  - **Chuyển đổi Thủ công (Manual) / Tự động (Auto):** Tự động khóa an toàn các điều khiển tay không phù hợp khi ở chế độ `Auto` và hỗ trợ nút `STOP` khẩn cấp giành lại quyền điều khiển.
- **Hỗ trợ xoay màn hình mượt mà:** Bố cục thích ứng tự động giữa **Portrait** (dọc gọn gàng, chống tràn khung hình) và **Landscape** (tay cầm điều khiển Gamepad 2 ngón cái) mà vẫn giữ nguyên kết nối và dữ liệu Telemetry.

## Đặc Tả Giao Thức Cho Firmware ESP-01

Xem chi tiết bảng mã lệnh gửi/nhận và code mẫu Arduino C++ cho ESP-01 tại file [PROTOCOL.md](PROTOCOL.md).

## Thiết Lập Nhanh Lệnh `flutter` Trên Windows

Bộ cài Flutter SDK đã được đặt tại `C:\Users\phamk\AppData\Local\flutter\bin`. Nếu Terminal báo lỗi `flutter is not recognized`, hãy chạy lệnh PowerShell sau **1 lần duy nhất** để thêm Flutter vào biến môi trường `Path` của Windows và kích hoạt ngay cho cửa sổ hiện tại:

```powershell
# 1. Thêm vĩnh viễn vào User Path của Windows (cho các lần mở Terminal sau)
[Environment]::SetEnvironmentVariable(
  "Path",
  [Environment]::GetEnvironmentVariable("Path", "User") + ";$env:LOCALAPPDATA\flutter\bin",
  "User"
)

# 2. Kích hoạt ngay lập tức cho cửa sổ Terminal hiện tại
$env:Path += ";$env:LOCALAPPDATA\flutter\bin"
```

Sau đó kiểm tra bằng `flutter --version`.

## Lệnh Chạy & Kiểm Chứng

```bash
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --debug
```
