# BÁO CÁO AUDIT TỔNG THỂ DỰ ÁN SMART FOOD LIFE

> **Thời điểm audit:** 02/12/2026 | **Nhánh kiểm toán:** `main` | **Chế độ:** Read-Only Software Audit (không chỉnh sửa mã nguồn).

---

## 10.1. Executive Summary

Dự án **Smart Food Life** được tổ chức theo kiến trúc Modular Feature-First với đúng **5 phân hệ chính** khớp giữa tài liệu (`AGENTS.md`, `Bao_cao_ltm.docx`) và mã nguồn (`lib/features/`):
1. **MOD-01 — Pantry (Quản lý Kho thực phẩm):** `lib/features/pantry/`
2. **MOD-02 — Shopping (Quản lý Mua sắm):** `lib/features/shopping/`
3. **MOD-03 — Recipe (Công thức Nấu ăn):** `lib/features/recipe/`
4. **MOD-04 — Meal Plan (Kế hoạch Bữa ăn):** `lib/features/meal_plan/`
5. **MOD-05 — Auth (Tài khoản và Xác thực):** `lib/features/auth/` *(cùng Shell `lib/main.dart` & `lib/features/home/presentation/screens/home_dashboard_screen.dart`)*

**Phát hiện kiến trúc quan trọng nhất:** Mặc dù `AGENTS.md` quy định bắt buộc dùng **Cloud Firestore** (`/users/{uid}/...`) và file `firestore.rules` vẫn nằm ở thư mục gốc, toàn bộ tầng dữ liệu trong mã nguồn `main` đã chuyển sang **Supabase (PostgreSQL)** (`supabase_flutter`), trong khi tầng xác thực vẫn giữ **Firebase Auth** (`firebase_auth`). Sự chuyển đổi dang dở này tạo ra chuỗi lỗi nghiêm trọng trên cả 5 module: lệch tên cột Firestore cũ vs SQL Supabase, mất giao dịch nguyên tử ở MOD-01/02/03, thiếu cầu nối Firebase JWT ↔ Supabase RLS, và làm gãy biên dịch 2/4 bộ unit test (`meal_plan_test.dart`, `shopping_test.dart`).

### Tổng hợp số liệu audit
- **Tổng số phát hiện:** **87** *(đã loại bỏ trùng lặp liên module)*
  - **CRITICAL:** **21**
  - **HIGH:** **28**
  - **MEDIUM:** **25**
  - **LOW:** **10**
  - **INFO:** **3**
- **Workflow sai (`WORKFLOW_ERROR`):** 6 | **Workflow thiếu (`WORKFLOW_MISSING`):** 5 | **Chức năng chưa hoàn thiện / chưa triển khai (`IMPLEMENTATION_INCOMPLETE` / `NOT_IMPLEMENTED`):** 10
- **Kết quả kiểm tra tự động:**
  - `dart analyze lib test`: **FAILED** — 125 issues (**2 compile errors**, **24 warnings**, **99 infos**).
  - `flutter test --reporter compact`: **FAILED** — **14 PASS**, **2 test files FAILED TO COMPILE** (`meal_plan_test.dart`, `shopping_test.dart`), **0 test** cho MOD-05 Auth.
- **Đánh giá chất lượng hiện tại:** **CHƯA ĐỦ ĐIỀU KIỆN RELEASE / DEMO TRÊN DỮ LIỆU THẬT (FAIL)**. Cần xử lý dứt điểm các lỗi P0 (CRITICAL) trước khi nghiệm thu.

---

## 10.2. Bảng tổng hợp 5 module

| Module | CRITICAL | HIGH | MEDIUM | LOW | INFO | Workflow Error / Missing | Incomplete / Not Impl | Status |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **MOD-01 Pantry** (`pantry`) | 5 | 6 | 4 | 2 | 0 | 2 | 2 | **FAIL** |
| **MOD-02 Shopping** (`shopping`) | 5 *(+1)* | 6 | 6 | 3 | 0 | 3 | 2 | **FAIL** |
| **MOD-03 Recipe** (`recipe`) | 3 *(+1)* | 8 | 6 | 2 | 0 | 1 | 3 | **FAIL** |
| **MOD-04 Meal Plan** (`meal_plan`) | 3 *(+1)* | 3 | 3 | 0 | 0 | 2 | 0 | **FAIL** |
| **MOD-05 Auth & Dashboard** (`auth` + `home`) | 5 | 5 | 6 | 3 | 0 | 2 | 2 | **FAIL** |
| **Hệ thống (System-wide)** | 0 | 0 | 0 | 0 | 3 | 0 | 1 | **INFO** |
| **Tổng cộng (đã khử trùng lặp)** | **21** | **28** | **25** | **10** | **3** | **10** | **10** | **FAIL** |

*(Ghi chú: `(+1)` là lỗi liên module `AUTH-BUG-004` được đếm 1 lần ở MOD-05 để không trùng lặp).*

---

## 10.3. Những workflow sai nghiêm trọng nhất

1. **Đăng nhập / Đăng ký nhốt người dùng tại `ProfileScreen` (`AUTH-BUG-001`):** `SignInScreen` và `SignUpScreen` gọi `pushAndRemoveUntil(const AuthGateScreen())` không có `authenticatedBuilder`, làm mất `MainNavigationShell` và không reset `isLocalModeProvider`.
2. **Đồng bộ Mua sắm → Kho thực phẩm (`SHP-DATA-001`, `SHP-DATA-002`, `SHP-WF-001`):** Chạy 4 nhóm REST rời rạc không transaction; ghi tên chuyến mua vào `lo_thuc_pham.ten_thuc_pham`, ghi `don_vi = ''`, ghi `'IN'` vi phạm `CHECK` `'IMPORT'` của `bien_dong_kho`, gây crash và để lại lô rác không rollback.
3. **Quy đổi đơn vị sai 1000 lần khi Hoàn thành bữa ăn (`MPL-DATA-003`) & Gộp mua sắm (`SHP-DATA-004`):** Bảng `don_vi` thiếu cột `he_so_quy_doi`, khiến `toBaseFactor` luôn bằng `1.0` (`500 g` gạo bị trừ `500 kg`, `1 kg` thịt chỉ trừ `1 g`).
4. **Hỏng HSD/FEFO & Sổ cái Kho (`PAN-DATA-001`, `PAN-DATA-002`, `PAN-BUG-005`):** `FoodBatch.fromMap` đọc sai tên cột Supabase khiến 100% lô thật báo hết hạn hôm nay; `PantryRepository` và `complete_meal_fefo` không ghi `ma_lo` vào `bien_dong_kho`, khiến `getUsableStockForFood` của MOD-02 luôn trả `0.0`; `discardBatch` không có transaction/guard dễ gây double-discard.
5. **Cô lập tài khoản & Bảo mật dữ liệu (`AUTH-SEC-001`, `AUTH-BUG-003`, `AUTH-BUG-004`):** 4 `currentUserIdProvider` tách rời, static cache không reset khi đăng xuất, và Supabase `anonKey` công khai không có RLS gắn với Firebase JWT.

**Điểm sáng nghiệp vụ đã được xác minh ĐẠT:**
- Lập kế hoạch / sửa / dời / hủy bữa ăn (MOD-04) **KHÔNG** trừ kho (`PASS`).
- Thêm mục mua sắm / đánh dấu "Đã mua" (MOD-02) **KHÔNG** tự nhập kho (`PASS`).
- Xem / lưu công thức nấu ăn (MOD-03) **KHÔNG** trừ kho (`PASS`).
- Hàm PL/pgSQL `complete_meal_fefo` (MOD-04) thực thi đúng **ACID + FEFO + loại trừ lô hết hạn + khóa `FOR UPDATE` + Idempotency** ở tầng server SQL (`PASS`).

---

## 10.4. Ma trận liên kết 5 module

| Module A | Module B | Mức độ liên kết | Workflow liên kết | Kết quả audit | Lỗi liên quan |
|---|---|---|---|---|---|
| **MOD-05 Auth** | **MOD-01, 02, 03, 04** | Rất chặt (UID & Session) | Cung cấp `currentUserIdProvider`, Local Mode, dọn session khi đổi user | **FAIL** | `AUTH-BUG-001`, `AUTH-BUG-003`, `AUTH-BUG-004`, `AUTH-SEC-001` |
| **MOD-02 Shopping** | **MOD-01 Pantry** | Rất chặt (Ghi kho) | Xác nhận nhận hàng → tạo `lo_thuc_pham` + ghi `bien_dong_kho` | **FAIL** | `SHP-DATA-002`, `SHP-WF-001`, `SHP-WF-003` |
| **MOD-01 Pantry** | **MOD-02 Shopping** | Chặt (Đọc tồn) | Gợi ý sắp hết & tính thiếu nguyên liệu đọc `getUsableStockForFood` | **FAIL** | `PAN-DATA-002`, `SHP-DATA-003` |
| **MOD-03 Recipe** | **MOD-01 Pantry** | Chặt (So khớp) | "Hôm nay nấu gì" & so khớp nguyên liệu với tồn kho khả dụng | **FAIL / CHƯA LÀM** | `RCP-FEAT-001`, `RCP-DATA-003`, `PAN-DATA-004` |
| **MOD-03 Recipe** | **MOD-02 Shopping** | Trung bình | Đẩy nguyên liệu thiếu từ công thức sang danh sách mua | **FAIL** | `RCP-FEAT-002`, `SHP-UI-002`, `SHP-DATA-003` |
| **MOD-03 Recipe** | **MOD-04 Meal Plan** | Chặt | Thêm món công thức vào bữa ăn & bảo vệ định lượng lịch sử (BR-10) | **PARTIAL FAIL** | `RCP-FEAT-003`, `RCP-DATA-001`, `RCP-DATA-002` |
| **MOD-04 Meal Plan** | **MOD-01 Pantry** | Rất chặt (Xuất kho) | Hoàn thành bữa ăn → RPC `complete_meal_fefo` trừ lô FEFO & ghi `CONSUME` | **FAIL (do 1000x unit & cột `ma_lo`)** | `MPL-DATA-003`, `MPL-DATA-005` |
| **Dashboard** | **MOD-01, 02, 04, 05** | Tổng hợp đọc | Thống kê tồn, sắp hết hạn, mua sắm, bữa ăn hôm nay, hồ sơ, thông báo | **FAIL** | `DASH-BUG-001`, `DASH-BUG-002`, `DASH-BUG-003`, `DASH-UI-001`, `AUTH-BUG-005` |

---

## 10.5. Phân tích Data Integrity (Toàn vẹn dữ liệu)

- **Kho (`lo_thuc_pham`, `thuc_pham_global`, `bien_dong_kho`):** Đang tồn tại **2 nguồn sự thật song song** (MOD-01/04 dùng `lo_thuc_pham.so_luong`, MOD-02 tính tổng từ `bien_dong_kho.ma_lo`), nhưng cột `ma_lo` không tồn tại trên DB và không được ghi; `addFoodBatch` ghi đè trực tiếp bảng global; `addFoodBatch`/`discardBatch` không có transaction nên dễ lệch tồn và double-discard.
- **Mua sắm (`danh_sach_mua`, `chi_tiet_mua`):** Schema model lệch hoàn toàn so với bảng SQL Supabase; thiếu các cột `da_dong_bo_kho`, `han_su_dung`, `ma_vi_tri`, `ngay_hoan_tat`; sync không có transaction hay khóa `FOR UPDATE`.
- **Công thức (`cong_thuc`, `nguyen_lieu_cong_thuc`):** Mất cột `cach_lam` (ghi đè `mo_ta`), làm tròn `khau_phan` sang `INTEGER`, tự chế `foodId` text tự do, không nguyên tử khi sửa nguyên liệu, và không chặn sửa/xóa công thức đã hoàn thành (vi phạm BR-10).
- **Kế hoạch bữa ăn (`meals`, `meal_items`):** Tầng SQL `complete_meal_fefo` rất tốt, nhưng tầng Dart làm sai hệ số quy đổi đơn vị 1000 lần và rò rỉ static cache `_memoryMeals`.
- **Người dùng (`user_profiles`):** Thiếu RLS gắn Firebase JWT; `upsert` thiếu cột bắt buộc ở 2 hàm cập nhật từng phần.

---

## 10.6. Danh sách ưu tiên sửa lỗi & Roadmap 7 giai đoạn

- **Priority 0 (Phải sửa ngay — 21 CRITICAL):** Xem mục P0 trong [06_BUG_LIST.md](./06_BUG_LIST.md).
- **Priority 1 (Sửa trước khi hoàn thiện — 28 HIGH):** Xem mục P1 trong [06_BUG_LIST.md](./06_BUG_LIST.md).
- **Priority 2 (Giai đoạn hoàn thiện — 25 MEDIUM):** Xem mục P2 trong [06_BUG_LIST.md](./06_BUG_LIST.md).
- **Priority 3 (Cải tiến — 10 LOW + 3 INFO):** Xem mục P3 trong [06_BUG_LIST.md](./06_BUG_LIST.md).

### Roadmap sửa lỗi đề xuất (không thực hiện trong giai đoạn audit)
1. **Phase 1 — Bảo vệ dữ liệu, Auth & Bảo mật (CRITICAL):** Sửa `AUTH-BUG-001` (thoát kẹt `ProfileScreen`), hợp nhất 1 `currentUserIdProvider` duy nhất (`AUTH-BUG-004`), dọn session/static cache (`AUTH-BUG-003`), thống nhất kiến trúc DB & thiết lập RLS + thu hồi quyền `anon` (`AUTH-SEC-001`, `AUTH-SEC-002`, `AUTH-SEC-003`).
2. **Phase 2 — Đồng bộ Schema SQL & Quy đổi đơn vị (CRITICAL):** Bổ sung `don_vi.he_so_quy_doi` (`MPL-DATA-003`, `SHP-DATA-004`), sửa `FoodBatch.fromMap`/`StockMovement.fromMap` (`PAN-DATA-001`, `PAN-DATA-002`), đồng bộ cột `ma_lo` & `thoi_diem` trên `bien_dong_kho`, tạo migration `mod02_shopping.sql` & `mod03_recipe.sql`, sửa `SHP-DATA-001`, `SHP-DATA-002`, `SHP-DATA-003`, `PAN-DATA-003`, `PAN-DATA-004`.
3. **Phase 3 — Giao dịch nguyên tử & Workflow nghiệp vụ:** Viết PostgreSQL RPC cho `add_pantry_batch`, `discard_pantry_batch`, `adjust_pantry_batch`, `sync_shopping_to_pantry`, `reschedule_meal`, `upsert_recipe_with_ingredients` (`PAN-BUG-005`, `SHP-WF-001`, `RCP-BUG-002`, `MPL-BUG-008`); vá vượt quyền `RCP-SEC-001` và bỏ `catch (_)` nuốt lỗi (`MPL-DATA-004`, `RCP-BUG-001`).
4. **Phase 4 — Sửa lỗi liên module & Hoàn thiện chức năng:** Triển khai `MOD-03-06..09` (`RCP-FEAT-001..003`), chọn nguyên liệu từ danh mục chuẩn (`RCP-DATA-003`), bổ sung CRUD kho còn thiếu (`PAN-WF-008`, `PAN-WF-009`), nối `ReminderService` (`MPL-WF-006`), nối `VerifyEmailScreen` & upload avatar thật (`AUTH-WF-001`, `AUTH-INC-001`), sửa Dashboard (`DASH-BUG-001..003`, `DASH-UI-001`).
5. **Phase 5 — Hoàn thiện UI/UX & Local Mode:** Dùng `StreamController.broadcast()` cho Local Mode, sửa `FoodDetailScreen` reactive, sửa `AddEditShoppingItemScreen` foodId, sửa `RecipeEditorScreen` row key, fix Mojibake UTF-8 & dọn 24 warning `dart analyze`.
6. **Phase 6 — Kiểm thử Regression:** Sửa `meal_plan_test.dart` & `shopping_test.dart` biên dịch xanh, thêm `test/features/auth/auth_test.dart`, chạy đủ bộ 13 kịch bản trong [08_TEST_PLAN.md](./08_TEST_PLAN.md).
7. **Phase 7 — Đánh giá Release:** Kiểm tra `dart analyze` (0 errors, 0 warnings), `flutter test` (100% pass), chạy thử APK thật với 2 tài khoản độc lập và đánh giá nghiệm thu cuối cùng.
