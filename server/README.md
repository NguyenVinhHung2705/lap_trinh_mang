# Smart Food Life — Dart TCP Socket Server & PostgreSQL

Server TCP Socket viết thuần bằng **`dart:io` (`ServerSocket` & `Socket`)**, kết nối trực tiếp tới **PostgreSQL** qua **TCP Wire Protocol (port `5432`)** — tuyệt đối **0% HTTP, 0% HTTPS, 0% WebSocket, 0% REST API**.

---

## Hướng dẫn cài đặt & chạy cho thành viên nhóm

### Bước 1: Khởi tạo PostgreSQL tại máy cá nhân (chọn 1 trong 2 cách)

- **Cách A — Dùng Docker Desktop (nhanh nhất, tự tạo bảng & dữ liệu mẫu):**
  ```powershell
  docker compose up -d
  ```
  Docker sẽ tự bật PostgreSQL 16 ở cổng `5432` (database `smart_food_life`, user `postgres`, pass `123456`) và tự nạp sẵn toàn bộ bảng + hàm FEFO + dữ liệu mẫu từ [init_full_postgres.sql](sql/init_full_postgres.sql).

- **Cách B — Dùng PostgreSQL cài sẵn + pgAdmin 4:**
  1. Tạo database tên `smart_food_life` trong pgAdmin 4.
  2. Mở Query Tool và chạy file `server/sql/init_full_postgres.sql`.
  3. Nếu mật khẩu `postgres` của bạn khác `123456`, copy `server/.env.example` thành `server/.env` và sửa `DB_PASS=...`.

---

### Bước 2: Khởi động Dart TCP Socket Server

- **Cách 1 — Chạy bằng giao diện Server Manager (có nút Bật/Tắt & Xuất Log):**
  Bấm đúp `server/Start_Server_Manager.bat` (hoặc chọn mode `PostgreSQL` / `JSON Offline`).
- **Cách 2 — Chạy trực tiếp bằng Terminal:**
  ```powershell
  cd server
  C:\flutter\bin\dart.bat pub get
  cd ..
  C:\flutter\bin\dart.bat run server/bin/server.dart
  ```

---

### Bước 3: Chạy Flutter Client trên Android Studio

Bấm **Run** trên Android Emulator (app tự động nối TCP Socket tới `10.0.2.2:9000`).
Tài khoản demo có sẵn trong PostgreSQL:
- `khoi@gmail.com` / `123456`
- `honguyenkhoi2710@gmail.com` / `toilahnk2710`
- `tester@gmail.com` / `123456`
