# Smart Food Life — Dart Command Server

Trung gian Client–Server thuần **Dart (`dart:io` HttpServer + WebSocket)** nằm giữa **Flutter Client** và **Supabase PostgreSQL**.

## Chạy Server tại máy Local (Demo trực tiếp với giảng viên)

```powershell
C:\flutter\bin\dart.bat run server/bin/server.dart
```

Server mặc định lắng nghe tại cổng `8080`:
- WebSocket Client-Server: `ws://localhost:8080/ws`
- HTTP Command Fallback: `POST http://localhost:8080/command`
- Real-time Log Web Console: `http://localhost:8080/logs`
- Health Check: `http://localhost:8080/health`

## Chạy Flutter Client trỏ tới Server

- Mặc định khi dev local, `ServerClient` tự kết nối tới `ws://localhost:8080/ws` (hoặc `ws://10.0.2.2:8080/ws` trên Android Emulator).
- Khi deploy lên Cloud (ví dụ Render / Railway / Fly.io), build Web kèm `--dart-define`:

```powershell
flutter build web --release --dart-define=SERVER_URL=wss://your-server-domain.onrender.com/ws
```

## Deploy Docker lên Render.com (miễn phí)

1. Tạo Web Service trên Render trỏ tới repo GitHub này.
2. Đặt **Root Directory** = `server`, **Environment** = `Docker`.
3. Biến môi trường tùy chọn: `SUPABASE_URL`, `SUPABASE_KEY` (mặc định đã cấu hình sẵn).
4. Mở `https://<service>.onrender.com/logs` để xem trực tiếp luồng command `[CLIENT -> SERVER]`, `[SERVER -> DB]`, `[SERVER -> CLIENT]`.
