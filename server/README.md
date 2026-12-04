# Smart Food Life — Dart TCP Socket Server (Standalone)

Server TCP Socket viết thuần bằng **`dart:io` (`ServerSocket` & `Socket`)**, tuyệt đối **không sử dụng HTTP, HTTPS, WebSocket hay REST API**.

## 1. Khởi động Server

```powershell
C:\flutter\bin\dart.bat run server/bin/server.dart
```

Server mặc định lắng nghe trên **TCP Port `9000`** (`0.0.0.0:9000`), tự động hiển thị:
- Địa chỉ IP LAN thực tế của máy Server (`192.168.x.x`) để kết nối điện thoại thật cùng Wi-Fi
- Địa chỉ loopback cho Android Studio Emulator (`10.0.2.2:9000`) và Desktop (`127.0.0.1:9000`)
- Nhật ký tiếp nhận Client (`[SERVER] Tiep nhan ket noi Socket Client #N tu <IP>:<Port>`), gói tin chuỗi nhận (`CMD|...`), xử lý và gói tin chuỗi trả về (`RES|...` / `EVT|...`).

## 2. Giao thức gói tin chuỗi (Line-Framed UTF-8 over TCP Socket)

Mỗi gói tin truyền qua TCP Socket kết thúc bằng ký tự xuống dòng `\n`:

- `WELCOME|server|CONNECTED|{"clientId":1,"serverIp":"...","serverPort":9000,...}`
- `CMD|<requestId>|<COMMAND>|<json_payload>`
- `RES|<requestId>|OK|<json_data>` hoặc `RES|<requestId>|ERR|<json_error>`
- `SUB|<requestId>|SUBSCRIBE_TABLE|{"table":"<ten_bang>"}`
- `EVT|broadcast|TABLE_CHANGED|{"table":"<ten_bang>","reason":"..."}`

## 3. Lưu trữ dữ liệu Standalone

Dữ liệu của cả 5 phân hệ (tài khoản mẫu, đơn vị, thực phẩm, kho lô, biến động kho, mua sắm, công thức, kế hoạch bữa ăn) được lưu trực tiếp trên máy Server tại `server/data/database.json` kèm xử lý giao dịch nguyên tử (`complete_meal_fefo`, `reschedule_meal_atomic`, `sync_shopping_to_pantry`).
