# DANH SÁCH TỔNG HỢP TOÀN BỘ LỖI DỰ ÁN SMART FOOD LIFE (MASTER BUG LIST)

> **Ngày audit:** 02/12/2026 | **Nhánh:** `main` | **Chế độ:** Read-Only Audit (không sửa mã nguồn).
> **Quy ước:** Các lỗi liên module (như `AUTH-BUG-004`) chỉ được đánh **1 mã ID duy nhất** để không đếm trùng. Tổng cộng có **87 phát hiện** (**21 CRITICAL**, **28 HIGH**, **25 MEDIUM**, **10 LOW**, **3 INFO**).

---

## 1. Bảng tổng hợp theo Severity

| Severity | MOD-01 Pantry | MOD-02 Shopping | MOD-03 Recipe | MOD-04 Meal Plan | MOD-05 Auth & Dashboard | Hệ thống (INFO) | Tổng |
|---|---:|---:|---:|---:|---:|---:|---:|
| **CRITICAL** | 5 | 5 | 3 | 3 | 5 | 0 | **21** |
| **HIGH** | 6 | 6 | 8 | 3 | 5 | 0 | **28** |
| **MEDIUM** | 4 | 6 | 6 | 3 | 6 | 0 | **25** |
| **LOW** | 2 | 3 | 2 | 0 | 3 | 0 | **10** |
| **INFO** | 0 | 0 | 0 | 0 | 0 | 3 | **3** |
| **Tổng cộng** | **17** | **20** | **19** | **9** | **19** | **3** | **87** |

---

## 2. Danh sách đầy đủ 87 phát hiện (Sắp xếp theo Priority & Module)

### P0 — CRITICAL (21 lỗi — Phải sửa ngay)

| ID | Module | Category | Tên lỗi | File chính | Dòng | Tác động chính |
|---|---|---|---|---|---:|---|
| `AUTH-BUG-001` | MOD-05 | `WORKFLOW_ERROR` | Đăng nhập/Đăng ký nhốt user vĩnh viễn tại `ProfileScreen`, mất `MainNavigationShell` | `lib/features/auth/presentation/screens/sign_in_screen.dart` | 41–44 | Không vào được ứng dụng sau khi đăng nhập/đăng ký. |
| `AUTH-SEC-001` | MOD-05 / Toàn app | `SECURITY_ISSUE` | Firebase Auth tách rời Supabase `anonKey` công khai không có RLS; `complete_meal_fefo` cấp quyền `anon` | `lib/main.dart`; `supabase/mod04_meal_plan.sql` | 25–28; 142 | Bất kỳ ai có `anonKey` đều đọc/sửa/xóa/trừ kho mọi user. |
| `AUTH-BUG-003` | MOD-05 / Toàn app | `DATA_INCONSISTENCY` | Rò rỉ cache & static memory state liên tài khoản khi đăng xuất/đổi user | `lib/features/auth/presentation/screens/profile_screen.dart`; `main.dart` | 138–149; 81–135 | User B thấy cache/filter/static data cũ của User A. |
| `AUTH-BUG-004` | MOD-05 / 02 / 03 / 04 | `DATA_INCONSISTENCY` | 4 `currentUserIdProvider` rời rạc, 4 mock UID khác nhau, 3 module không react Auth/Local Mode | `auth_providers.dart`; `meal_calendar_provider.dart`; `recipe_list_provider.dart`; `shopping_screen.dart` | 18–23; 109–117; 20–27; 35–38 | Ghi nhầm UID cũ khi đổi tài khoản; crash Local Mode ở MOD-02. |
| `AUTH-SEC-002` | MOD-05 / Toàn app | `SECURITY_ISSUE` | `firestore.rules` lỗi thời, thiếu 7 bảng thực tế đang truy cập trong code | `firestore.rules` | 1–77 | Vô hiệu trên Supabase; gây `permission-denied` hàng loạt nếu chạy Firestore. |
| `PAN-DATA-001` | MOD-01 | `DATA_INCONSISTENCY` | `FoodBatch.fromMap` đọc sai toàn bộ tên cột Supabase (`han_su_dung` vs `ngay_het_han`, `ten_vi_tri` vs `vi_tri`) | `lib/features/pantry/data/models/food_batch.dart` | 58–75 | 100% lô thật báo "Hết hạn hôm nay", FEFO vô hiệu. |
| `PAN-DATA-002` | MOD-01 | `DATA_INCONSISTENCY` | Không ghi `ma_lo` vào `bien_dong_kho` & `StockMovement.fromMap` đọc sai `thoi_diem` | `lib/features/pantry/data/pantry_repository.dart`; `stock_movement.dart` | 258–270; 50–69 | Phá vỡ `getUsableStockForFood` MOD-02 (luôn `0.0`); sai giờ lịch sử kho. |
| `PAN-DATA-003` | MOD-01 | `DATA_INCONSISTENCY` | `watchFoodItems` không join `thuc_pham_global` & `food_minimum_stock` | `lib/features/pantry/data/pantry_repository.dart` | 31–80 | Chip lọc danh mục luôn ra rỗng; sửa ngưỡng tối thiểu vô tác dụng. |
| `PAN-DATA-004` | MOD-01 | `SECURITY_ISSUE` | `addFoodBatch` ghi đè bảng `thuc_pham_global` dùng chung bằng đơn vị tự do | `lib/features/pantry/data/pantry_repository.dart` | 219–243 | Phá hỏng `don_vi_co_so` chuẩn của mọi người dùng khác. |
| `PAN-BUG-005` | MOD-01 | `BUG` | `addFoodBatch` & `discardBatch` không nguyên tử (3 REST calls rời rạc), dễ double-discard | `lib/features/pantry/data/pantry_repository.dart` | 190–271, 278–343 | Lệch `lo_thuc_pham` vs `bien_dong_kho`; double-tap gây âm sổ cái. |
| `SHP-DATA-001` | MOD-02 | `DATA_INCONSISTENCY` | Lệch toàn bộ tên cột `ShoppingList`/`ShoppingItem` (Firestore cũ) vs SQL Supabase | `shopping_list.dart`; `shopping_item.dart`; `shopping_repository.dart` | 99–135; 141–198; 91–347 | 100% CRUD & Sync của user thật trên Supabase crash ngay lập tức. |
| `SHP-DATA-002` | MOD-02 | `DATA_INCONSISTENCY` | `importBatches()` ghi tên danh sách mua làm `ten_thuc_pham`, `don_vi = ''`, vi phạm `CHECK` `'IMPORT'` | `lib/features/shopping/data/adapters/pantry_adapter.dart` | 90–108, 353–393 | Hỏng dữ liệu kho MOD-01 và crash bước ghi `bien_dong_kho`. |
| `SHP-WF-001` | MOD-02 | `WORKFLOW_ERROR` | `completeAndSyncAtomic` không nguyên tử (Non-Atomic), không chống nhập trùng | `lib/features/shopping/domain/shopping_sync_service.dart` | 118–315 | Lỗi giữa chừng để lại lô rác; double-tap/retry nhân đôi lô trong kho. |
| `SHP-DATA-003` | MOD-02 | `DATA_INCONSISTENCY` | `getUsableStockForFood()` luôn trả về `0.0` do lọc cột `ma_lo` không tồn tại | `lib/features/shopping/data/adapters/pantry_adapter.dart` | 298–350 | Gợi ý sắp hết & thiếu từ công thức luôn báo thiếu 100%. |
| `SHP-TEST-001` | MOD-02 | `BUG` | `shopping_test.dart` không biên dịch được & không test thật `completeAndSyncAtomic` | `test/features/shopping/shopping_test.dart` | 80–93, 638–663 | `flutter test` fail biên dịch nguyên suite MOD-02. |
| `RCP-SEC-001` | MOD-03 | `SECURITY_ISSUE` | Vượt qua kiểm tra quyền sở hữu khi sửa/xóa công thức `SYSTEM` hoặc của user khác | `lib/features/recipe/data/recipe_repository.dart` | 429–507 | Cho phép sửa/xóa công thức mẫu và làm bẩn cache công thức user khác. |
| `RCP-DATA-003` | MOD-03 | `DATA_INCONSISTENCY` | Sinh `foodId`/`unitId` giả từ text tự do, không chọn từ danh mục chuẩn & không check nhóm đơn vị | `lib/features/recipe/presentation/screens/recipe_editor_screen.dart` | 204–219 | Công thức user tạo không khớp được kho ở MOD-01/02/04. |
| `RCP-FEAT-001` | MOD-03 | `NOT_IMPLEMENTED` | Chưa triển khai "Hôm nay nấu gì" (`MOD-03-06`) & So khớp tồn kho (`MOD-03-07`) | `lib/features/recipe/` | — | Thiếu nghiệp vụ cốt lõi liên kết Công thức ↔ Kho. |
| `MPL-BUG-001` | MOD-04 | `BUG` | `meal_plan_test.dart` không biên dịch được (`super(firestore: null)`) | `test/features/meal_plan/meal_plan_test.dart` | 295–297 | `flutter test` fail biên dịch nguyên suite MOD-04. |
| `MPL-DATA-003` | MOD-04 | `DATA_INCONSISTENCY` | `toBaseFactor` luôn mặc định `1.0` → quy đổi đơn vị & trừ kho sai lệch 1000 lần | `lib/features/meal_plan/domain/meal_service.dart` | 316–328, 355–362 | 500g gạo bị trừ 500kg; 1kg thịt chỉ trừ 1g. |
| `MPL-DATA-004` | MOD-04 | `DATA_INCONSISTENCY` | Rò rỉ static `_memoryMeals`/`_memoryMealItems` giữa các user & nuốt lỗi DB | `lib/features/meal_plan/data/meal_repository.dart` | 56–60, 245–249, 387–564 | Lộ dữ liệu user khác; báo "Thành công" giả dù mất mạng không lưu DB. |

---

### P1 — HIGH (28 lỗi — Sửa trước khi hoàn thiện dự án)

| ID | Module | Category | Tên lỗi | File chính | Dòng |
|---|---|---|---|---|---:|
| `PAN-BUG-006` | MOD-01 | `BUG` | `FoodDetailScreen` stale UI, hủy lô không `await`/`try-catch`/confirm | `lib/features/pantry/presentation/screens/food_detail_screen.dart` | 10–16, 128–137 |
| `PAN-VAL-007` | MOD-01 | `VALIDATION_MISSING` | Thiếu validation tầng Repository (`quantity <= 0`) & nuốt lỗi `updateFoodMinimumStock` | `lib/features/pantry/data/pantry_repository.dart` | 190–204, 425–440 |
| `PAN-WF-008` | MOD-01 | `WORKFLOW_MISSING` | Thiếu CRUD cốt lõi: Sửa/Xóa thực phẩm, `ADJUST`, Chuyển vị trí lô, Sửa/Xóa vị trí | `lib/features/pantry/data/pantry_repository.dart` | Toàn file |
| `PAN-WF-009` | MOD-01 | `WORKFLOW_ERROR` | Vị trí lưu trữ & danh mục trên `AddBatchScreen` hardcode lệch DB | `lib/features/pantry/presentation/screens/add_batch_screen.dart` | 24–42 |
| `PAN-SEC-010` | MOD-01 | `SECURITY_ISSUE` | Rò rỉ Mock data khi Auth đang loading & dùng `static` mutable lists | `lib/features/pantry/data/pantry_repository.dart` | 18–23, 426–429 |
| `PAN-INC-011` | MOD-01 | `IMPLEMENTATION_INCOMPLETE` | Quét mã vạch là UI giả lập (5 mã cố định) & AI nhận diện ảnh chưa triển khai | `lib/features/pantry/presentation/widgets/barcode_scanner_dialog.dart` | 28–208 |
| `SHP-DATA-004` | MOD-02 | `BUG` | Quy đổi đơn vị khi gộp mục mua (`g` → `kg`) sai gấp 1000 lần | `lib/features/shopping/data/adapters/pantry_adapter.dart` | 213–229 |
| `SHP-WF-002` | MOD-02 | `WORKFLOW_ERROR` | Mâu thuẫn UI Preview vs Backend Sync khi có mục đã mua thiếu HSD/vị trí | `lib/features/shopping/domain/shopping_sync_service.dart` | 208–260 |
| `SHP-BUG-002` | MOD-02 | `BUG` | Lỗi sinh `foodId` trong `AddEditShoppingItemScreen` gộp nhầm món cùng chữ cái đầu | `lib/features/shopping/presentation/screens/add_edit_shopping_item_screen.dart` | 169–174 |
| `SHP-BUG-003` | MOD-02 | `BUG` | Mock/Local mode dùng `Stream.value(...)` nên UI đóng băng không cập nhật | `lib/features/shopping/data/shopping_repository.dart` | 167–173, 406–408 |
| `SHP-WF-003` | MOD-02 | `WORKFLOW_MISSING` | Sync ở chế độ Mock bỏ qua validation & không ghi lô sang MOD-01 Pantry | `lib/features/shopping/domain/shopping_sync_service.dart` | 123–172 |
| `SHP-UI-001` | MOD-02 | `UI_UX_ISSUE` | Không hiện thông báo lỗi ở `ShoppingScreen` & thiếu `try/catch` khi tick/xóa mục | `lib/features/shopping/presentation/screens/shopping_screen.dart` | 302–422 |
| `RCP-DATA-001` | MOD-03 | `WORKFLOW_MISSING` | Sửa/xóa công thức không kiểm tra tham chiếu `meal_items` (vi phạm BR-10) | `lib/features/recipe/data/recipe_repository.dart` | 429–507 |
| `RCP-DATA-002` | MOD-03 | `BUG` | Làm tròn `khau_phan` sang `INTEGER` làm sai tỷ lệ quy đổi nguyên liệu | `lib/features/recipe/data/recipe_repository.dart` | 72 |
| `RCP-DATA-004` | MOD-03 | `DESIGN_ISSUE` | Thiếu SQL RLS/Realtime cho MOD-03 & lệch tên `nguyen_lieu` trong `firestore.rules` | `firestore.rules`; `recipe_repository.dart` | 64–74; 31–37 |
| `RCP-DATA-005` | MOD-03 | `BUG` | Ghi đè `mo_ta` bằng `instructions` làm mất `description` & hiển thị trùng 2 lần | `lib/features/recipe/data/recipe_repository.dart` | 70, 101–102 |
| `RCP-FEAT-002` | MOD-03 | `NOT_IMPLEMENTED` | Thiếu nút/luồng "Thêm lượng thiếu vào mua sắm" (`MOD-03-08`) | `lib/features/recipe/presentation/screens/recipe_detail_screen.dart` | Toàn file |
| `RCP-FEAT-003` | MOD-03 | `NOT_IMPLEMENTED` | Thiếu nút/luồng "Thêm món vào kế hoạch" (`MOD-03-09`) | `lib/features/recipe/presentation/screens/recipe_detail_screen.dart` | Toàn file |
| `RCP-BUG-001` | MOD-03 | `BUG` | Nuốt toàn bộ Exception (`catch (_)`) & rò rỉ Mock data khi Supabase rỗng | `lib/features/recipe/data/recipe_repository.dart` | 187–556 |
| `RCP-BUG-002` | MOD-03 | `BUG` | `createRecipe` & `updateRecipe` không nguyên tử (DELETE rồi INSERT vòng lặp) | `lib/features/recipe/data/recipe_repository.dart` | 388–468 |
| `MPL-DATA-005` | MOD-04 | `DATA_INCONSISTENCY` | `complete_meal_fefo` thiếu `ma_lo`/`thoi_diem`, không hủy OS notification, lỗi `.contains()` mock | `supabase/mod04_meal_plan.sql`; `stock_deduction_service.dart` | 36–142; 173–196 |
| `MPL-WF-006` | MOD-04 | `WORKFLOW_ERROR` | `ReminderService` đứt gãy khi Dời/Hủy bữa & In-app reminder là dead code | `meal_detail_screen.dart`; `reminder_service.dart` | 145, 208; 223–289 |
| `MPL-WF-007` | MOD-04 | `UI_UX_ISSUE` | Hiển thị UUID/ID thô thay vì tên món & Mock Meal ID sai định dạng gây tạo bữa rỗng | `meal_detail_screen.dart`; `meal_mock_data.dart` | 712, 768; 13–39 |
| `AUTH-BUG-002` | MOD-05 | `BUG` | Nút "Đăng xuất" dưới cùng trên `ProfileScreen` gây kẹt màn hình & không reset Local Mode | `lib/features/auth/presentation/screens/profile_screen.dart` | 274–282 |
| `AUTH-WF-001` | MOD-05 | `WORKFLOW_MISSING` | `VerifyEmailScreen` là dead code, không có lối vào xác thực/gửi lại email | `lib/features/auth/presentation/screens/verify_email_screen.dart` | 1–108 |
| `AUTH-SEC-003` | MOD-05 | `SECURITY_ISSUE` | `firestore.rules` cho phép user bất kỳ sửa `cong_thuc` khác & sửa/xóa `bien_dong_kho` | `firestore.rules` | 16–29, 64–75 |
| `AUTH-INC-001` | MOD-05 | `IMPLEMENTATION_INCOMPLETE` | Đổi ảnh đại diện (`MOD-05-07`) bị stub, ghi cứng `via.placeholder.com` | `lib/features/auth/data/auth_repository.dart` | 228–272 |
| `DASH-BUG-002` | Dashboard | `BUG` | Dashboard "Bữa ăn hôm nay" hiển thị bằng `0` khi đổi tuần/tháng ở tab Kế hoạch | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 51–55 |

---

### P2 — MEDIUM (25 lỗi — Sửa trong giai đoạn hoàn thiện)

| ID | Module | Category | Tên lỗi | File chính | Dòng |
|---|---|---|---|---|---:|
| `PAN-UI-012` | MOD-01 | `UI_UX_ISSUE` | Thiếu Error/Loading states & `selectedExpiryFilterProvider` không có UI | `pantry_home_screen.dart`; `storage_locations_screen.dart` | 43, 193–255; 114–126 |
| `PAN-BUG-013` | MOD-01 | `BUG` | Chế độ Mock/Local dùng `Stream.value(...)` không tự cập nhật UI | `lib/features/pantry/data/pantry_repository.dart` | 32–34, 142–169 |
| `PAN-BUG-014` | MOD-01 | `BUG` | Không nhất quán `pantryUserIdProvider` & tìm tên phân biệt hoa/thường `.eq` | `lib/features/pantry/data/pantry_repository.dart` | 222 |
| `PAN-UI-015` | MOD-01 | `UI_UX_ISSUE` | `StockMovementHistoryScreen` thiếu đơn vị tính, thiếu năm, sai format giờ | `lib/features/pantry/presentation/screens/stock_movement_screen.dart` | 40–42, 81, 88 |
| `SHP-UI-002` | MOD-02 | `UI_UX_ISSUE` | "Thiếu từ công thức" bắt gõ tay mã UUID (`rec_beef_pho`) thay vì chọn từ list | `lib/features/shopping/presentation/screens/recipe_shortage_import_screen.dart` | 39–40, 122–134 |
| `SHP-UI-003` | MOD-02 | `UI_UX_ISSUE` | Danh sách `COMPLETED` vẫn hiện nút thêm mục & "Đi mua ngay" | `lib/features/shopping/presentation/screens/shopping_detail_screen.dart` | 72–102, 315–396 |
| `SHP-UI-004` | MOD-02 | `IMPLEMENTATION_INCOMPLETE` | `onActualQuantityChanged` trên `SyncItemEditorCard` là dead prop | `lib/features/shopping/presentation/widgets/sync_item_editor_card.dart` | 15, 22, 76–82 |
| `SHP-UI-005` | MOD-02 | `VALIDATION_MISSING` | Thiếu chống double-tap, báo "Đã thêm 0..." khi lỗi, không xóa được ghi chú cũ | `add_edit_shopping_item_screen.dart`; `low_stock_suggestions_screen.dart` | 214–363; 302–323 |
| `SHP-BUG-004` | MOD-02 | `DESIGN_ISSUE` | `ShoppingModeScreen` & `ShoppingSyncScreen` gọi thẳng Repo bỏ qua `ShoppingService` | `shopping_mode_screen.dart`; `shopping_sync_screen.dart` | 184–192; 257–300 |
| `SHP-BUG-005` | MOD-02 | `BUG` | Memory leak `TextEditingController` trong Dialog và BottomSheet | `shopping_screen.dart`; `shopping_mode_screen.dart` | 247–248, 335; 249 |
| `RCP-DATA-006` | MOD-03 | `DATA_INCONSISTENCY` | Mất `visibility`, `COMMUNITY` source và `updatedAt` khi lưu Supabase | `lib/features/recipe/data/recipe_repository.dart` | 66–110, 184 |
| `RCP-WF-001` | MOD-03 | `VALIDATION_MISSING` | `RecipeIngredient.calculateScaledQuantity` không từ chối `<= 0` | `lib/features/recipe/data/models/recipe_ingredient.dart` | 60–67 |
| `RCP-UI-001` | MOD-03 | `BUG` | Lưu file path cục bộ & dùng `Image.file` gây crash trên Flutter Web | `recipe_editor_screen.dart`; `recipe_detail_screen.dart`; `recipe_card.dart` | 127–153; 158–169 |
| `RCP-UI-002` | MOD-03 | `UI_UX_ISSUE` | Xóa dòng nguyên liệu trong `RecipeEditorScreen` hiển thị sai dữ liệu các dòng còn lại | `lib/features/recipe/presentation/screens/recipe_editor_screen.dart` | 391–435 |
| `RCP-UI-003` | MOD-03 | `UI_UX_ISSUE` | Nút `X` ô tìm kiếm không xóa text hiển thị & không tìm theo nguyên liệu | `lib/features/recipe/presentation/screens/recipe_list_screen.dart` | 98–113 |
| `RCP-UI-004` | MOD-03 | `UI_UX_ISSUE` | Local/Mock mode dùng `Stream.value` không tự cập nhật UI sau tạo/sửa/xóa/lưu | `lib/features/recipe/data/recipe_repository.dart` | 227, 579 |
| `MPL-BUG-008` | MOD-04 | `BUG` | `rescheduleMeal` ghi 4 bước không nguyên tử & lỗi font UTF-8 (Mojibake) | `meal_repository.dart`; `meal_service.dart` | 479–491; 227–513 |
| `MPL-DATA-009` | MOD-04 | `DATA_INCONSISTENCY` | Reader fallback mock cho user thật, `getCompatibleUnits` trả `[]` khi offline, `.limit(100)` | `lib/features/meal_plan/domain/meal_service.dart` | 125–344 |
| `MPL-WF-010` | MOD-04 | `WORKFLOW_ERROR` | Tự tạo bữa `PLANNED` rỗng khi chỉ bấm xem & Stream Mock không tự refresh | `meal_detail_provider.dart`; `meal_repository.dart` | 32–44; 183–186 |
| `AUTH-SEC-004` | MOD-05 | `SECURITY_ISSUE` | Quên mật khẩu có nguy cơ lộ email tồn tại & báo lỗi sai ngữ cảnh | `lib/features/auth/data/auth_repository.dart` | 177–183, 298–301 |
| `AUTH-WF-002` | MOD-05 | `DATA_INCONSISTENCY` | `upsert` thiếu cột bắt buộc trong `refreshEmailVerification` & `chooseAndUploadAvatar` | `lib/features/auth/data/auth_repository.dart` | 168–172, 262–266 |
| `AUTH-BUG-005` | MOD-05 | `BUG` | Tên hiển thị trên Dashboard không cập nhật sau khi sửa hồ sơ | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 33–37 |
| `DASH-BUG-001` | Dashboard | `DATA_INCONSISTENCY` | Card "Sắp hết hạn" đếm cả lô đã hết hạn nhưng bấm vào lại lọc ẩn lô đã hết hạn | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 46, 293–303 |
| `DASH-BUG-003` | Dashboard | `UI_UX_ISSUE` | Số liệu Mua sắm đếm cả list đã xong; thẻ Bữa ăn thiếu tên món; `RefreshIndicator` tắt ngay | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 48–49, 116–121 |
| `DASH-UI-001` | Dashboard | `NOT_IMPLEMENTED` | Nút Thông báo trên AppBar Dashboard là nút giả (chỉ hiện SnackBar) | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 85–93 |

---

### P3 — LOW & INFO (13 mục — Cải tiến)

| ID | Severity | Module | Category | Mô tả ngắn | File chính |
|---|---|---|---|---|---|
| `PAN-TEST-016` | LOW | MOD-01 | `DESIGN_ISSUE` | Unit test quá mỏng, chỉ test mock | `test/features/pantry/pantry_test.dart` |
| `PAN-UI-017` | LOW | MOD-01 | `UI_UX_ISSUE` | Code thừa (`onAddBatch`, unused vars) & dialog không báo lỗi input | `food_card.dart`; `food_detail_screen.dart` |
| `SHP-UI-006` | LOW | MOD-02 | `UI_UX_ISSUE` | Dialog xác nhận Sync vẫn ghi "Firestore Transaction" | `shopping_sync_screen.dart` (L376) |
| `SHP-DATA-005` | LOW | MOD-02 | `DATA_INCONSISTENCY` | `ShoppingMockData` thiếu `locationId` & dùng mã đơn vị lệch fallback | `shopping_mock_data.dart` (L46–121) |
| `SHP-CODE-001` | LOW | MOD-02 | `DESIGN_ISSUE` | Dead code `ShoppingModeController` & `getRecipesWithShortages` | `shopping_providers.dart` (L170–263) |
| `RCP-TEST-001` | LOW | MOD-03 | `DESIGN_ISSUE` | Test chỉ chạy trên `FakeRecipeRepository`, bỏ sót lỗi repo thật | `test/features/recipe/recipe_test.dart` |
| `RCP-CODE-001` | LOW | MOD-03 | `DESIGN_ISSUE` | Dead code `RecipeModule.repository` & `seedInitialRecipesIfEmpty` | `recipe_module.dart`; `recipe_repository.dart` |
| `AUTH-UX-001` | LOW | MOD-05 | `UI_UX_ISSUE` | Gọi `pop()` trước `showAuthMessage`, thiếu nút ẩn/hiện mật khẩu | `change_password_screen.dart`; `edit_profile_screen.dart` |
| `DASH-UX-001` | LOW | Dashboard | `UI_UX_ISSUE` | Thanh tìm kiếm Dashboard ghi tìm công thức nhưng chỉ mở tab Kho | `home_dashboard_screen.dart` (L203–212) |
| `DASH-CODE-001` | LOW | Dashboard | `DESIGN_ISSUE` | Import thừa `firebase_auth` (và 23 warning `dart analyze` khác) | `home_dashboard_screen.dart` (L1) |
| `SYS-INFO-001` | INFO | Toàn app | `DESIGN_ISSUE` | 99 deprecation infos từ Flutter 3.47+ (`withOpacity`, `material_ui`, `DropdownButtonFormField.value`) | Toàn bộ `lib/` |
| `SYS-INFO-002` | INFO | MOD-05 | `NOT_IMPLEMENTED` | Chưa có bất kỳ unit/widget test nào cho MOD-05 Auth (`test/features/auth/` không tồn tại) | `test/features/` |
| `SYS-INFO-003` | INFO | Toàn app | `POTENTIAL_ISSUE` | Chưa có cơ chế Offline Queue / xử lý xung đột khi mất mạng (`NFR-05`) | Toàn bộ `lib/features/` |
