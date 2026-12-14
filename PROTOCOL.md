# Đặc Tả Giao Thức Đồng Bộ Phần Cứng Thực Tế (Bluetooth HC-06 SPP + Arduino Uno R3)

Tài liệu này mô tả chính xác giao thức điều khiển và nhận phản hồi đang chạy trên phần cứng thực tế của xe cứu hỏa (`uno_r3_robot.ino`):
1. **Module Bluetooth Classic `HC-06` (SPP / RFCOMM):** Giao tiếp không dây chuẩn **Serial Port Profile (`00001101-0000-1000-8000-00805F9B34FB`)**, truyền thẳng UART tốc độ **`9600` baud (8N1)** sang chân RX/TX (`D2/D3`) của Arduino Uno R3 (`SoftwareSerial`).
2. **Vi điều khiển Arduino Uno R3 (Thuật toán Zíc-zắc 1-Side Pivot + Hardware PWM Servo D10):** Điều khiển cầu H `L298N` (`IN1..IN4`), Servo đầu dò/vòi phun (`D10` dùng Timer1 OC1B), Relay bơm nước (`D11`), Còi báo (`D12`), LED RGB (`A2..A4`), Cảm biến lửa (`A0`, ngưỡng `< 450`), Khói MQ-2 (`A1`, ngưỡng `> 550`) và Siêu âm `HC-SR04` (`D8/D9`, ngưỡng vật cản `<= 25cm`).

---

## 1. Thông Số Kết Nối Bluetooth HC-06

| Thông số | Giá trị trên Phần cứng thực tế | Ghi chú khi kết nối trên điện thoại Android |
| :--- | :--- | :--- |
| **Tên Bluetooth mặc định** | **`HC-06`** | App hỗ trợ dò sóng trực tiếp hoặc chọn từ danh sách đã ghép đôi. |
| **Mã PIN ghép đôi** | **`1234`** (hoặc `0000`) | Nhập khi điện thoại ghép đôi với module `HC-06` lần đầu. |
| **Chuẩn giao thức** | **Bluetooth Classic SPP (RFCOMM)** | UUID tiêu chuẩn: `00001101-0000-1000-8000-00805F9B34FB`. |
| **Tốc độ UART nội bộ** | **`9600` baud (`8N1`)** | `btSerial.begin(9600)` trên Arduino Uno <-> `HC-06`. |
| **Heartbeat an toàn** | **`H\n` mỗi `450ms`** | Arduino tự dừng xe, tắt bơm, về `MANUAL` và đưa Servo về `90°` nếu quá `1500ms` mất tín hiệu Bluetooth. |

> **Lưu ý khi dò sóng HC-06:** Module `HC-06` chỉ cho phép **1 thiết bị kết nối tại một thời điểm**. Khi chưa kết nối, đèn LED trên `HC-06` sẽ **nhấp nháy liên tục** và có thể dò thấy sóng. Khi đã kết nối, đèn LED sáng đứng. Trên Android 12+, hãy cấp quyền *Thiết bị lân cận (Bluetooth)* và bật *Vị trí (GPS)* khi quét thiết bị chưa ghép đôi lần đầu.

---

## 2. Chiều Điều Khiển: App Flutter -> Bluetooth HC-06 -> Arduino (`<LỆNH>\n`)

Mỗi lệnh được đóng gói thành chuỗi ASCII kết thúc bằng ký tự xuống dòng `\n` (tương thích trực tiếp với `docLenhTuStream` và `xuLyLenh` trên Arduino Uno):

| Nhóm chức năng | Mã lệnh | Khung truyền UART/SPP | Hành vi thực thi trên Arduino Uno |
| :--- | :---: | :---: | :--- |
| **Chế độ Thủ công** | **`M`** | `M\n` | `currentMode = MANUAL`, dừng bánh xe, tắt bơm, tắt còi, bật LED Xanh lá. |
| **Chế độ Tự động** | **`A`** | `A\n` | `currentMode = AUTO`, kích hoạt thuật toán Zíc-zắc 1-Side Pivot + tự tìm/dập lửa, bật LED Xanh dương. |
| **Chế độ Trực chiến** | **`W`** | `W\n` | `currentMode = STANDBY`, đứng canh gác: hễ phát hiện Khói (`MQ-2`) hoặc Lửa sẽ cảnh báo và tự chuyển sang `AUTO`! |
| **Tiến thẳng** | **`F`** | `F\n` | `xeTien()` (chỉ nhận khi `MANUAL`). App chỉ gửi 1 lần khi Joystick vào vùng Tiến (không spam lặp). |
| **Lùi thẳng** | **`B`** | `B\n` | `xeLui()` (chỉ nhận khi `MANUAL`). |
| **Quay trái** | **`L`** | `L\n` | `xeTrai()` — khóa trụ bánh trái, tiến bánh phải (chỉ nhận khi `MANUAL`). |
| **Quay phải** | **`R`** | `R\n` | `xePhai()` — khóa trụ bánh phải, tiến bánh trái (chỉ nhận khi `MANUAL`). |
| **Dừng bánh xe** | **`S`** | `S\n` | `xeDung()` — App gửi **tức thì** ngay khi thả tay khỏi Joystick hoặc đưa cần về tâm. |
| **Đảo Bơm nước** | **`P`** | `P\n` | `setPump(!pumpState)` — bật/tắt Relay bơm nước chân `D11` (chỉ nhận khi `MANUAL`). |
| **Quay góc Servo** | **`V<0..180>`** | Ví dụ: `V90\n` | `head.write(angle)` trên chân `D10` (`0°` = Phải, `90°` = Giữa, `180°` = Trái). Throttle `70ms`. |
| **Heartbeat** | **`H`** | `H\n` | App tự gửi mỗi `450ms` để duy trì kết nối & kích hoạt cơ chế tự dừng an toàn khi mất Bluetooth (`1500ms`). |
| **Đọc cảm biến ngay** | **`I`** | `I\n` | Yêu cầu Arduino đọc và gửi ngay gói `DATA\|FLAME=...,SMOKE=...,DIST=...`. App gửi ngay khi vừa kết nối. |
| **Tắt/Bật tiếng còi** | **`Z`** | `Z\n` | Đảo trạng thái `buzzerMuted` (hoạt động ở mọi chế độ `M`/`A`/`W`). |

---

## 3. Chiều Phản Hồi: Arduino -> Bluetooth HC-06 -> App Flutter (Luồng Serial Thời Gian Thực)

Arduino Uno gửi trực tiếp các gói telemetry và dòng trạng thái qua UART (`btSerial.println`) sang `HC-06`. Ứng dụng đọc luồng byte RFCOMM liên tục, tách dòng theo `\n` và phân tích thời gian thực qua `ShoobooshaProtocol.parseSerialLine`:

- **Gói Telemetry Cảm biến định kỳ (mỗi 1 giây hoặc khi gửi `I`):**
  - Định dạng: `DATA|FLAME=<0..1023>,SMOKE=<0..1023>,DIST=<cm>`
  - App tự tách 3 giá trị thực tế lên `TelemetryPanel` (không làm trôi khung log) và đối chiếu ngưỡng (`FLAME < 450` = Lửa, `SMOKE > 550` = Khói, `DIST <= 25` = Vật cản gần).
- **Phát hiện nguy hiểm & Cảnh báo Lửa / Khói:**
  - Tự động kích hoạt **Banner Đỏ Nhấp Nháy** khi nhận `[FIRE] Goc <deg>`, `[FIRE+SMOKE] Goc <deg>`, `[FIRE] Con lua, phun tiep`, `[SMOKE] Phat hien khoi`, `[STANDBY] Phat hien canh bao -> AUTO`, `[PUMP] Phun dap lua...`, hoặc cảm biến trong gói `DATA|...` vượt ngưỡng.
  - Tự động trở về trạng thái an toàn khi nhận `[OK] Da tat lua`, `[MODE] ...`, `=== ROBOT SAN SANG (M/A/W) ===`, hoặc cảm biến trong `DATA|...` trở về ngưỡng an toàn.
- **Đồng bộ Chế độ thực tế:** Tự động chuyển trạng thái nút `M / A / W` theo `[MODE] THU CONG`, `[MODE] TU DONG`, `[MODE] TRUC CHIEN`, `[STANDBY] Phat hien canh bao -> AUTO`, và `[BT] Mat ket noi Bluetooth -> Da DUNG XE an toan!`.
- **Đồng bộ Bơm nước & Còi báo:**
  - Bơm: `[PUMP] ON` / `[PUMP] Phun dap lua...` (Bật) và `[PUMP] OFF` / `[OK] Da tat lua` (Tắt).
  - Còi: `[BUZZER] MUTE` (Tắt còi) và `[BUZZER] ON` (Bật còi).
- **Đồng bộ Góc Servo:** Bóc tách trực tiếp từ `[SERVO] <deg>` (đồng thời vẫn tương thích ngược với định dạng cũ `[SERVO] Goc voi phun: <deg>`).
