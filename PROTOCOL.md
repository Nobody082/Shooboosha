# Đặc Tả Giao Thức Đồng Bộ Phần Cứng Thực Tế (ESP-01 HTTP + Arduino RoverKit)

Tài liệu này mô tả chính xác giao thức đang chạy trên bộ đôi phần cứng thực tế của xe cứu hỏa:
1. **Module Wi-Fi ESP-01 (`ESP8266WebServer`):** Tự phát sóng Wi-Fi riêng (`SoftAP`) và mở cổng **HTTP Port `80`**, cầu nối UART tốc độ **`9600` baud** sang chân `D2/D3` của Arduino Uno.
2. **Vi điều khiển Arduino Uno (Thuật toán `RoverKit`):** Điều khiển cầu H `L298N` (`IN1..IN4`), Servo đầu dò/vòi phun (`D10`), Relay bơm nước (`D11`), Còi báo (`D12`), LED RGB (`A2..A4`), Cảm biến lửa (`A0`), Khói MQ-2 (`A1`) và Siêu âm `HC-SR04` (`D8/D9`).

---

## 1. Thông Số Kết Nối Wi-Fi & Mạng

| Thông số | Giá trị trên Firmware thực tế | Ghi chú khi kết nối trên điện thoại Android |
| :--- | :--- | :--- |
| **Tên Wi-Fi (SSID)** | **`Robot_Cuu_Hoa`** | ESP-01 tự phát ở chế độ `WIFI_AP` (`WiFi.softAP`). |
| **Mật khẩu Wi-Fi** | **`12345678`** | Bắt trực tiếp từ phần Cài đặt Wi-Fi của điện thoại. |
| **Địa chỉ IP ESP-01** | **`192.168.4.1`** | IP mặc định của `ESP8266` SoftAP. |
| **Cổng giao tiếp (Port)** | **`80` (HTTP)** | Tương ứng với `ESP8266WebServer server(80)`. |
| **Tốc độ UART nội bộ** | **`9600` baud** | `Serial.begin(9600)` (ESP-01) <-> `espSerial.begin(9600)` (Arduino D2/D3). |

> **Lưu ý bắt buộc khi dùng trên điện thoại thật:** Vì Wi-Fi `Robot_Cuu_Hoa` không có Internet, hãy **tạm tắt 4G/5G (Dữ liệu di động)** và chọn *"Giữ kết nối Wi-Fi"* nếu điện thoại hỏi, để tránh Android đẩy nhầm request `192.168.4.1:80` sang mạng di động.

---

## 2. Chiều Điều Khiển: App Flutter -> ESP-01 -> Arduino (`GET /cmd?c=<LỆNH>`)

Khi nhận `GET http://192.168.4.1:80/cmd?c=<LỆNH>`, ESP-01 thực thi `Serial.println(cmd)` đẩy thẳng chuỗi lệnh sang hàm `xuLyLenh(String cmd)` trên Arduino Uno:

| Nhóm chức năng | Tham số `c` | Request HTTP đầy đủ | Hành vi thực thi trên Arduino Uno |
| :--- | :---: | :--- | :--- |
| **Chế độ Thủ công** | **`M`** | `GET /cmd?c=M` | `currentMode = MANUAL`, dừng bánh xe, tắt bơm, tắt còi, bật LED Xanh lá. |
| **Chế độ Tự động** | **`A`** | `GET /cmd?c=A` | `currentMode = AUTO`, kích hoạt thuật toán dò đường RoverKit + tự tìm/dập lửa, bật LED Xanh dương. |
| **Chế độ Trực chiến** | **`W`** | `GET /cmd?c=W` | `currentMode = STANDBY`, đứng canh gác: hễ phát hiện Khói (`MQ-2`) hoặc Lửa sẽ hú còi và tự chuyển sang `AUTO`! |
| **Tiến thẳng** | **`F`** | `GET /cmd?c=F` | `xeTien()` (chỉ nhận khi `MANUAL`). App chỉ gửi 1 lần khi Joystick vào vùng Tiến (không spam lặp). |
| **Lùi thẳng** | **`B`** | `GET /cmd?c=B` | `xeLui()` (chỉ nhận khi `MANUAL`). |
| **Quay trái** | **`L`** | `GET /cmd?c=L` | `xeTrai()` (chỉ nhận khi `MANUAL`). |
| **Quay phải** | **`R`** | `GET /cmd?c=R` | `xePhai()` (chỉ nhận khi `MANUAL`). |
| **Dừng bánh xe** | **`S`** | `GET /cmd?c=S` | `xeDung()` — App gửi **tức thì** ngay khi thả tay khỏi Joystick hoặc đưa cần về tâm. |
| **Đảo Bơm nước** | **`P`** | `GET /cmd?c=P` | `setPump(!pumpState)` — bật/tắt Relay bơm nước chân `D11` (chỉ nhận khi `MANUAL`). |
| **Quay góc Servo** | **`V<0..180>`** | Ví dụ: `GET /cmd?c=V90` | `head.write(angle)` trên chân `D10` (`0°` = Phải, `90°` = Giữa, `180°` = Trái). Throttle `70ms`. |

---

## 3. Chiều Phản Hồi: Arduino -> ESP-01 -> App Flutter (`GET /status`)

Mỗi **`800ms`**, ứng dụng Flutter gọi `GET http://192.168.4.1:80/status`. ESP-01 trả về văn bản thuần (`text/plain`):

```text
<0|1>|<Thông báo trạng thái mới nhất>
<Dòng log Arduino 1>
...
<Dòng log Arduino 8>
```

### Quy tắc đồng bộ tự động trên App Flutter (`ShoobooshaProtocol.parseStatusResponse`):
- **Cờ nguy hiểm (`0|` hoặc `1|` ở dòng đầu):**
  - `1|...`: Bật ngay **Banner Đỏ Nhấp Nháy Cảnh Báo Lửa / Khói** kèm thông điệp chi tiết từ Arduino (`[CANH BAO] Phat hien lua tai goc ...`, `[CANH BAO] Phat hien khoi trong phong!`, `[KHAN CAP] Phat hien KHOI/LUA! Chuyen sang TU DONG!`, `[HANH DONG] Dang phun nuoc dap lua...`).
  - `0|...`: Trạng thái an toàn (`[HOAN TAT] Da dap tat lua!`, `[MODE]...`).
- **Đồng bộ Chế độ thực tế:** Tự động chuyển trạng thái nút `M / A / W` trên App khớp với dòng `[MODE]` hoặc khi xe tự nhảy từ Trực chiến sang Tự động (`Chuyen sang TU DONG!`).
- **Đồng bộ Bơm nước thực tế:** Bật/tắt chỉ báo Bơm theo `[PUMP] Bat bom nuoc`, `[HANH DONG] Dang phun nuoc...` và `[PUMP] Tat bom nuoc`, `[HOAN TAT]...`.
- **Đồng bộ Góc Servo & Khoảng cách Siêu âm:** Tự động bóc tách góc từ `[SERVO] Goc voi phun: <deg>` và khoảng cách 2 bên từ `[SCAN] Trai: <L>cm | Phai: <R>cm`.
