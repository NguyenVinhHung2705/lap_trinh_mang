# HỢP ĐỒNG TÍCH HỢP CHUNG & QUY TẮC CHỐNG XUNG ĐỘT CHO 5 THÀNH VIÊN

> **Mục đích:** Tài liệu chuẩn bắt buộc dùng chung khi 5 thành viên (và AI coding assistant của mỗi thành viên) triển khai sửa lỗi theo các báo cáo trong thư mục `AUDIT_REPORTS/01..05`.
> **Trạng thái hiện tại:** `MOD-02 Shopping` đã hoàn tất sửa lỗi (21/21 vấn đề) và tạo sẵn `supabase/mod02_shopping.sql`.

---

## 1. Hợp đồng Database Schema (Supabase PostgreSQL) — BẮT BUỘC THỐNG NHẤT

Mọi file SQL mới (`supabase/mod01_pantry.sql`, `supabase/mod03_recipe.sql`, cập nhật `supabase/mod04_meal_plan.sql`, `supabase/seed_demo_data.sql`) **phải tuân thủ 100% quy ước sau** để không ghi đè hoặc làm gãy module khác:

### 1.1. Bảng `don_vi` — Hệ số quy đổi `he_so_quy_doi`
Đã được định nghĩa trong `supabase/mod02_shopping.sql` (gốc nhỏ chuẩn: `g = 1`, `ml = 1`):

| Nhóm đo lường | `id` / `ky_hieu` | `he_so_quy_doi` bắt buộc |
|---|---|---:|
| `MASS` | `unit_kg` / `kg` | `1000.0` |
| `MASS` | `unit_g` / `g` | `1.0` |
| `MASS` | `unit_mg` / `mg` | `0.001` |
| `VOLUME` | `unit_l` / `l` | `1000.0` |
| `VOLUME` | `unit_ml` / `ml` | `1.0` |
| `COUNT` | `unit_cai`, `unit_qua`, `unit_hop`, `unit_goi`, `piece`, `pack`, ... | `1.0` |

- **KHÔNG** đổi sang hệ `kg = 1.0, g = 0.001` trong SQL `UPDATE` để tránh lệch dữ liệu giữa `mod02_shopping.sql` và `mod04_meal_plan.sql`.
- Công thức quy đổi chuẩn ở mọi module: `converted = qty * (fromUnit.toBaseFactor / toUnit.toBaseFactor)`.

### 1.2. Bảng `bien_dong_kho` — Sổ cái tồn kho bất biến
Đã bổ sung các cột truy vết trong `supabase/mod02_shopping.sql`:
- **Tên cột bắt buộc dùng thống nhất:**
  - `ma_lo UUID` (ID lô thực phẩm trong `lo_thuc_pham`)
  - `ma_chi_tiet_mua UUID` (dành cho `MOD-02`, có unique index `bien_dong_kho_chi_tiet_mua_uq`)
  - `created_at TIMESTAMPTZ` (KHÔNG tạo thêm cột `thoi_diem`; `StockMovement.fromMap` đọc `created_at ?? thoi_diem`)
- **Giá trị `loai_bien_dong` hợp lệ (CHECK constraint):**
  - `'IMPORT'` (nhập kho — MOD-01 & MOD-02; **KHÔNG** dùng `'IN'`)
  - `'CONSUME'` (xuất tiêu thụ bữa ăn — MOD-04)
  - `'ADJUST'` (điều chỉnh kiểm kê — MOD-01)
  - `'DISCARD'` (hủy lô hết hạn/hỏng — MOD-01)

### 1.3. Bảng `thuc_pham_global` — Danh mục dùng chung
- **CẤM** chạy `UPDATE thuc_pham_global` từ client (`PAN-DATA-004`). Chỉ được dùng `INSERT ... ON CONFLICT (id) DO NOTHING` (hoặc `upsert(..., ignoreDuplicates: true)`).
- Cột `don_vi_co_so` bắt buộc lưu `id` chuẩn tồn tại trong bảng `don_vi`.

### 1.4. Thời điểm bật Bảo mật RLS (`AUTH-SEC-001`, `AUTH-SEC-003`)
- **KHÔNG** thu hồi quyền `anon` hoặc bật RLS chặn đọc/ghi trên Supabase **trước khi** MOD-05 đã cấu hình hoàn chỉnh cầu nối **Firebase JWT ↔ Supabase Third-Party Auth** ở cả client lẫn server.
- Mọi thay đổi RLS chỉ chạy ở **Bước 4 (tích hợp cuối)** sau khi cả 5 module đã merge xanh.

---

## 2. Hợp đồng Dart API & Riverpod Providers — KHÔNG ĐƯỢC PHÁ VỠ

### 2.1. `currentUserIdProvider` (`lib/features/auth/presentation/providers/auth_providers.dart`)
- **Tất cả 5 module** chỉ import duy nhất `currentUserIdProvider` từ `lib/features/auth/presentation/providers/auth_providers.dart` (xóa các provider trùng tên ở MOD-03, MOD-04).
- **Quy ước tương thích:**
  - Giữ nguyên tên `currentUserIdProvider` và `isLocalModeProvider`.
  - Mock UID duy nhất toàn hệ thống ở Local Mode: `'mock_user_nguyen_van_dinh'`.
  - Nếu MOD-05 đổi kiểu trả về từ `Provider<String>` sang `Provider<String?>` (để xử lý `AsyncLoading` theo `PAN-SEC-010`), phải thông báo ngay trước khi merge và kiểm tra `dart analyze lib test` trên toàn repo.

### 2.2. `PantryRepository.addFoodBatch(...)` (MOD-01 ↔ MOD-02)
`lib/features/shopping/presentation/providers/shopping_providers.dart` đang gọi trực tiếp hàm này khi đồng bộ ở Local/Mock Mode với chữ ký hiện tại:

```dart
Future<void> addFoodBatch({
  required String userId,
  required String foodName,
  required String categoryName,
  required String baseUnit,
  required String locationName,
  required double quantity,
  required DateTime expiryDate,
  String? barcode,
  String? note,
})
```

- Thành viên **MOD-01** khi nâng cấp `addFoodBatch` **PHẢI giữ nguyên 7 tham số `required` trên** (chỉ được thêm tham số **tùy chọn** mới như `String? locationId`, `String? foodId`, `String? unitId`).

### 2.3. Reset bộ nhớ đệm khi Đăng xuất (`AUTH-BUG-003`)
- Để tránh Git conflict, **MOD-05 KHÔNG tự sửa** vào 4 file repository của MOD-01..04.
- Thay vào đó, mỗi thành viên tự thêm 1 method public `void resetMemoryCache()` trong repository của module mình:
  - `PantryRepository.resetMemoryCache()`
  - `ShoppingRepository.resetMemoryCache()`
  - `RecipeRepository.resetMemoryCache()`
  - `MealRepository.resetMemoryCache()`
- Ở bước tích hợp cuối, MOD-05 chỉ gọi 4 hàm này khi `signOut()`.

---

## 3. Phân quyền File Dùng chung (Tránh Git Merge Conflict)

Mỗi file ngoài thư mục `lib/features/<module>/` chỉ có **1 Owner duy nhất** sửa:

| File dùng chung | Owner duy nhất | Ghi chú phối hợp |
|---|---|---|
| `lib/main.dart` | **MOD-05 (Như)** | Sửa `AuthGateScreen` & `MainNavigationShell(key: ValueKey(uid))`. MOD-04 gửi snippet listener in-app reminder (`MPL-WF-006`) cho MOD-05 gắn vào. |
| `lib/features/home/presentation/screens/home_dashboard_screen.dart` | **MOD-05 (Như)** | Sửa `DASH-BUG-001..003`, `DASH-UI-001` sau khi MOD-01/04 cung cấp `todayMealsProvider` và đồng bộ filter HSD. |
| `supabase/seed_demo_data.sql` | **MOD-04 (Khởi) / Leader** | Chỉ 1 người cập nhật dữ liệu mẫu theo chuẩn `he_so_quy_doi` ở Mục 1.1. |
| `pubspec.yaml` & `pubspec.lock` | **Thông báo nhóm trước khi sửa** | Tránh chạy `flutter pub upgrade` tự do gây conflict lớn ở `pubspec.lock`. |

---

## 4. Thứ tự Merge chuẩn cho cả nhóm

1. **Bước 0:** Merge **MOD-02** (đã xong) + file hợp đồng này vào `main`. Chạy `supabase/mod02_shopping.sql` trên Supabase.
2. **Bước 1:** **MOD-05** sửa `AUTH-BUG-001`, `AUTH-BUG-002`, chốt `currentUserIdProvider` (`AUTH-BUG-004`) → merge vào `main`.
3. **Bước 2:** **MOD-01, MOD-03, MOD-04** chạy `git pull --rebase origin main` trước khi code song song trên nhánh riêng (`mod1`, `mod3`, `mod4`).
   - MOD-01 sửa xong → merge `main`.
   - MOD-04 sửa xong (dùng chung `he_so_quy_doi` & `ma_lo`) → merge `main`.
   - MOD-03 rebase sau khi có MOD-01/02/04 → hoàn thiện tích hợp `MOD-03-06..09` → merge `main`.
4. **Bước 3:** **MOD-05** hoàn thiện `HomeDashboardScreen`, nối gọi `resetMemoryCache()` của 4 repo khi `signOut()`, và cấu hình RLS (nếu áp dụng) → chạy kiểm thử toàn hệ thống (`dart analyze lib test` & `flutter test`).
