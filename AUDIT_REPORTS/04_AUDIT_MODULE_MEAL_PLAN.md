# BÁO CÁO AUDIT MODULE 4: MOD-04 — MEAL PLAN (KẾ HOẠCH BỮA ĂN)

---

## A. Thông tin module

- **Tên module (tài liệu & code):** `MOD-04: Kế hoạch Bữa ăn` (`lib/features/meal_plan/`) — Phụ trách theo `AGENTS.md`: Hồ Nguyên Khởi.
- **Mục tiêu:** Lập lịch bữa ăn theo tuần/tháng (`meals`, `meal_items`), thêm món theo công thức hoặc thực phẩm ăn liền, sửa/dời lịch/hủy kế hoạch **không làm trừ kho**, đặt nhắc chuẩn bị bữa ăn (`thong_bao` + local notification), xác nhận lượng dùng thực tế và hoàn thành bữa ăn kèm giao dịch trừ kho nguyên tử theo FEFO (`complete_meal_fefo`).
- **Các màn hình & widget:** `MealCalendarScreen`, `MealDetailScreen`, `AddDishScreen`, `ConfirmConsumptionScreen`, `CompleteMealDialog`, `ReminderBottomSheet`.
- **Các file code liên quan (17 files + 1 test + 2 SQL):**
  - `lib/features/meal_plan/meal_plan_module.dart`
  - `lib/features/meal_plan/data/{meal_mock_data.dart, meal_repository.dart}`
  - `lib/features/meal_plan/data/models/{meal.dart, meal_item.dart, consumption_request.dart}`
  - `lib/features/meal_plan/domain/{meal_service.dart, reminder_service.dart, stock_deduction_service.dart}`
  - `lib/features/meal_plan/presentation/providers/{meal_calendar_provider.dart, meal_detail_provider.dart}`
  - `lib/features/meal_plan/presentation/screens/{meal_calendar_screen.dart, meal_detail_screen.dart, add_dish_screen.dart, confirm_consumption_screen.dart}`
  - `lib/features/meal_plan/presentation/widgets/{complete_meal_dialog.dart, reminder_bottom_sheet.dart}`
  - `test/features/meal_plan/meal_plan_test.dart`, `supabase/mod04_meal_plan.sql`, `supabase/seed_demo_data.sql`
- **Kiểm chứng các bất biến nghiệp vụ trọng yếu:**
  - Lập kế hoạch / sửa / dời lịch / hủy bữa **KHÔNG BAO GIỜ** trừ kho: **PASS** ✅
  - Hoàn thành bữa ăn nguyên tử All-or-nothing (TC-09) ở server-side PL/pgSQL `complete_meal_fefo`: **PASS** ✅
  - Thứ tự FEFO & loại trừ lô hết hạn (TC-11) ở server-side SQL: **PASS** ✅
  - Chống trừ trùng / Idempotency (TC-10) bằng `SELECT ... FOR UPDATE` trên `meals`: **PASS** ✅
- **Trạng thái triển khai tổng quan:** Là module có phần backend transaction tốt nhất trong dự án (có PL/pgSQL RPC `complete_meal_fefo` nguyên tử thật sự), nhưng **bị hỏng nặng ở lớp quy đổi đơn vị (`toBaseFactor` luôn = `1.0` → lệch 1000 lần)**, bộ test không biên dịch được, rò rỉ static `_memoryMeals` giữa các user, và đứt gãy luồng hủy/cập nhật nhắc nhở OS.

---

## B. Tổng quan kết quả audit

| Mức độ | Số lượng | Mã lỗi |
|---|---:|---|
| **CRITICAL** | 3 *(+1 liên module)* | `MPL-BUG-001`, `MPL-DATA-003`, `MPL-DATA-004` *(liên module: `AUTH-BUG-004`)* |
| **HIGH** | 3 | `MPL-DATA-005`, `MPL-WF-006`, `MPL-WF-007` |
| **MEDIUM** | 3 | `MPL-BUG-008`, `MPL-DATA-009`, `MPL-WF-010` |
| **LOW** | 0 | |
| **Tổng cộng** | **9** *(riêng MOD-04)* | |

- **Đánh giá tổng thể module:** **FAIL**
- **Lý do:** Dù bất biến "lập kế hoạch không trừ kho" và RPC `complete_meal_fefo` hoạt động đúng ở tầng SQL, lỗi `MPL-DATA-003` (sai hệ số quy đổi đơn vị 1000 lần), `MPL-DATA-004` (rò rỉ static cache & nuốt lỗi DB), `MPL-BUG-001` (unit test không biên dịch) và `AUTH-BUG-004` (provider UID riêng) là các blocker nghiêm trọng.

---

## C. Danh sách lỗi

| ID | Severity | Category | Tên lỗi | File | Dòng | Mô tả ngắn | Workflow hiện tại | Workflow đúng | Hậu quả | Hướng xử lý |
|---|---|---|---|---|---:|---|---|---|---|---|
| `MPL-BUG-001` | CRITICAL | `BUG` | Bộ Unit Test `meal_plan_test.dart` không biên dịch được | `test/features/meal_plan/meal_plan_test.dart` | 295–297 | `_DummyMealRepository() : super(firestore: null);` gọi tham số `firestore` đã bị xóa sau khi đổi sang Supabase. | `flutter test` và `dart analyze` báo lỗi biên dịch, fail nguyên file test. | Sửa sang `super(supabase: null)` và mở rộng test cho `MealService`, `ConsumptionEstimator`, `completeMealAtomic`. | Không chạy được regression test cho MOD-04. | Đổi tham số constructor và bổ sung bộ unit test đầy đủ. |
| `MPL-DATA-003` | CRITICAL | `DATA_INCONSISTENCY` | `toBaseFactor` luôn mặc định `1.0` → quy đổi đơn vị & trừ kho sai lệch **1000 lần** | `meal_service.dart`; `consumption_request.dart`; `seed_demo_data.sql` | 316–328, 355–362; 197–198; 9–17 | `_mapUnit` & `_fallbackUnit` không truyền `toBaseFactor`; bảng `don_vi` không có cột `he_so_quy_doi`. | Dùng `500 g` gạo (cơ sở `kg`) bị đòi trừ **500 kg**; dùng `1 kg` thịt (cơ sở `g`) chỉ trừ **1 g**! | `kg=1000, g=1, mg=0.001, l=1000, ml=1` lưu trong `don_vi.he_so_quy_doi` và map vào `UnitInfo`. | Báo thiếu kho giả hoặc trừ sai kho gấp 1000 lần. | Thêm cột `he_so_quy_doi` vào `don_vi` và map chuẩn trong `_mapUnit`/`_fallbackUnit`. |
| `MPL-DATA-004` | CRITICAL | `DATA_INCONSISTENCY` | Rò rỉ bộ nhớ tĩnh `_memoryMeals`/`_memoryMealItems` giữa các user & nuốt lỗi DB âm thầm | `lib/features/meal_plan/data/meal_repository.dart` | 56–60, 171–173, 245–249, 278–280, 387–564 | `getMealById` fallback `_memoryMeal(mealId)` kể cả khi user thật chưa có bữa; các hàm write mutate static list trước và `catch (_)` nuốt hết `PostgrestException`. | User A thấy bữa/món của User B hoặc mock; UI báo "Thành công" giả dù mất mạng không lưu được DB. | User thật tuyệt đối không đụng `_memory*`; ném lỗi `PostgrestException` ra UI; cô lập mock theo `userId`. | Rò rỉ dữ liệu liên tài khoản và mất dữ liệu âm thầm. | Tách hẳn nhánh mock và Supabase; bỏ `catch (_)` nuốt lỗi write. |
| `AUTH-BUG-004` *(Liên module)* | CRITICAL | `DATA_INCONSISTENCY` | Định nghĩa `currentUserIdProvider` riêng không react Auth / Local Mode | `lib/features/meal_plan/presentation/providers/meal_calendar_provider.dart` | 109–117 | Đọc đồng bộ `FirebaseAuth.instance.currentUser?.uid ?? 'guest_demo'` 1 lần duy nhất. | Đổi tài khoản hoặc bật Local Mode → MOD-04 vẫn giữ UID cũ hoặc `'guest_demo'`. | Import chung `currentUserIdProvider` từ `auth_providers.dart`. | Ghi/đọc nhầm bữa ăn sang tài khoản cũ. | Xóa provider cục bộ, dùng `auth_providers.dart`. |
| `MPL-DATA-005` | HIGH | `DATA_INCONSISTENCY` | `complete_meal_fefo` thiếu cột `ma_lo`, `thoi_diem` trên `bien_dong_kho`, không hủy OS notification & lỗi substring `_getMemoryBatches` | `supabase/mod04_meal_plan.sql`; `stock_deduction_service.dart` | 36–142; 173–196, 282–364 | SQL không ghi `ma_lo`/`thoi_diem`; không gọi `ReminderService.cancelMealReminder` sau complete; `GRANT EXECUTE TO anon`; `_getMemoryBatches` dùng `.contains()` khớp nhầm `food_10` với `food_1`. | Lịch sử kho MOD-01 mất `batchId` và sai giờ; thông báo OS vẫn reo sau khi hoàn thành bữa; AI/client dùng anon key gọi được RPC của user khác. | Đồng nhất cột `ma_lo`/`thoi_diem`, gọi hủy OS notification sau complete, đổi `.contains` thành `==`, gộp `GROUP BY food_id` trong SQL. | Lệch hiển thị sổ cái MOD-01, thông báo thừa, rủi ro bảo mật RPC. | Đồng bộ schema `bien_dong_kho`, nối `cancelMealReminder`, sửa `_getMemoryBatches`. |
| `MPL-WF-006` | HIGH | `WORKFLOW_ERROR` | `ReminderService` bị đứt gãy khi Dời lịch / Hủy bữa & In-app reminder là dead code | `meal_detail_screen.dart`; `reminder_service.dart` | 145, 208; 64–72, 223–234, 267–289 | `onReminderRescheduled` & `onCancelReminders` luôn là `null`; `watchDueInAppReminders` không có UI lắng nghe; thiếu `tz.setLocalLocation` & không hủy `oldMealId` khi dời ngày. | Dời lịch hoặc hủy bữa thì thông báo OS cũ vẫn reo; chế độ không cấp quyền thông báo không bao giờ hiện nhắc trong app. | Mặc định nối `reminderServiceProvider` trong `MealDetailScreen`; hủy `oldMealId` khi dời ngày; gắn listener in-app ở `MainNavigationShell`. | Thông báo nhắc bữa ăn sai lịch hoặc bị mất hoàn toàn. | Nối mặc định `reminderServiceProvider`, hủy `oldMealId`, gắn UI in-app reminder. |
| `MPL-WF-007` | HIGH | `UI_UX_ISSUE` | Hiển thị mã UUID/ID thô thay vì tên món & Mock Meal ID sai định dạng gây tạo bữa rỗng trùng lặp | `meal_detail_screen.dart`; `meal_repository.dart`; `meal_mock_data.dart` | 712, 768–773; 114–115; 13–39 | `itemToRow` ghi `ten = recipeId ?? foodId` (UUID thô); `MealPlanMockData` dùng `'meal_today_lunch'` thay vì `'YYYY-MM-DD_LUNCH'`. | UI hiện `"Món theo công thức (a1b2c3d4-...)"`; ở Local Mode bấm bữa trưa hôm nay tạo bữa mới rỗng làm ẩn hết món mẫu. | Lưu & hiển thị tên món thật + ký hiệu đơn vị; dùng `Meal.buildDeterministicId` cho mock data. | UX rất khó đọc; toàn bộ món mẫu ở Local Mode bị ẩn. | Resolve & lưu tên thật vào `MealItem`; sửa ID trong `MealPlanMockData`. |
| `MPL-BUG-008` | MEDIUM | `BUG` | `rescheduleMeal` ghi 4 bước không nguyên tử & lỗi font UTF-8 (Mojibake) trong thông báo | `meal_repository.dart`; `meal_service.dart` | 479–491; 227–513 | `rescheduleMeal` chạy 4 HTTP request rời rạc; 11 chuỗi thông báo tiếng Việt trong `meal_service.dart` bị lỗi Mojibake (`'KhÃ´ng tÃ¬m tháº¥y...'`). | Rớt mạng giữa bước 3–4 làm mất món hoặc tạo bữa trùng; người dùng thấy thông báo lỗi bể font. | Chuyển `rescheduleMeal` thành PostgreSQL RPC 1 transaction; sửa lại UTF-8 toàn bộ thông báo. | Nguy cơ mất món khi dời lịch và lỗi hiển thị chữ tiếng Việt. | Tạo RPC `reschedule_meal` và fix encoding `meal_service.dart`. |
| `MPL-DATA-009` | MEDIUM | `DATA_INCONSISTENCY` | Reader danh mục fallback mock cho user thật, `getCompatibleUnits` trả rỗng khi offline, giới hạn `.limit(100)` | `lib/features/meal_plan/domain/meal_service.dart` | 125–236, 248–344 | Khi DB rỗng/lỗi mạng, trả về `RecipeMockData`/`PantryMockData` cho user thật; `getCompatibleUnits` trả `[]` chặn thêm thực phẩm ăn liền; tìm kiếm `.limit(100)` lọc client-side. | User thật chọn nhầm ID mock không tồn tại trong DB; không thêm được thực phẩm ăn liền khi mất bảng `don_vi`. | Chỉ fallback mock ở Local Mode; `getCompatibleUnits` trả `[baseUnit]` khi fallback; dùng `.ilike` server-side. | Chặn luồng thêm món ăn liền hoặc thêm nhầm ID giả. | Sửa 2 reader phân biệt mock/real và trả `[baseUnit]` làm fallback tối thiểu. |
| `MPL-WF-010` | MEDIUM | `WORKFLOW_ERROR` | Tự tạo bữa `PLANNED` rỗng khi chỉ bấm xem & Stream Mock không tự cập nhật UI | `meal_detail_provider.dart`; `meal_repository.dart` | 32–44; 183–186, 330 | Chạm vào ô bữa trống rồi Back ngay vẫn tạo 1 dòng `meals` rỗng (`PLANNED`); nhánh mock dùng `Stream.value(...)`. | Lịch hiển thị badge `"Đã lên lịch"` dù có 0 món; ở Local Mode thêm/xóa món UI không tự refresh. | Chỉ tạo `Meal` khi thêm món đầu tiên (lazy create) hoặc ẩn badge nếu 0 món; dùng `StreamController.broadcast()`. | Lịch bị rác bởi các bữa trống; Local Mode đơ UI. | Chuyển sang lazy-create `Meal` và broadcast stream cho mock store. |

---

## D. Phân tích chi tiết các lỗi trọng tâm

### `MPL-DATA-003` — Sai hệ số quy đổi đơn vị (`toBaseFactor` luôn = `1.0`) → Trừ kho sai lệch 1000 lần
- **File:** `lib/features/meal_plan/domain/meal_service.dart` (`_mapUnit` L355–362, `_fallbackUnit` L316–328), `consumption_request.dart` (L197–198), `supabase/seed_demo_data.sql` (L9–17).
- **Workflow hiện tại:** Công thức `rawQuantity * (unit.toBaseFactor / baseUnit.toBaseFactor)` luôn tính với `1.0 / 1.0 = 1.0`. Ví dụ: `food_gao_st25` có `don_vi_co_so = 'unit_kg'`, khi món ăn dùng `500 g` (`unit_g`), hệ thống yêu cầu trừ **`500 kg`** gạo khỏi kho (gây báo thiếu kho giả), còn khi dùng `1 kg` thịt bò (`don_vi_co_so = 'unit_g'`), hệ thống chỉ trừ **`1 g`**!
- **Hướng xử lý:** Thêm cột `he_so_quy_doi NUMERIC DEFAULT 1.0` vào bảng `don_vi` (seed `kg=1000, g=1, mg=0.001, l=1000, ml=1`) và truyền đầy đủ `toBaseFactor` trong `_mapUnit` và `_fallbackUnit`.

### `MPL-DATA-004` — Rò rỉ `_memoryMeals` tĩnh giữa các tài khoản & nuốt lỗi DB
- **File:** `lib/features/meal_plan/data/meal_repository.dart` (L56–60, L245–249, L387–564).
- **Nguyên nhân & Tác động:** `_memoryMeals` và `_memoryMealItems` là `static final` không phân tách theo `userId`. Mọi thao tác ghi đều nuốt `PostgrestException` rồi lưu vào RAM tĩnh, đánh lừa người dùng rằng thao tác đã lưu thành công.

---

## E. Workflow hiện tại & F. Workflow đúng đề xuất

- **Workflow hiện tại (Hoàn thành bữa ăn):** `MealDetailScreen` → `ConfirmConsumptionScreen` → `ConsumptionEstimator.buildExpectedItems` *(sai quy đổi 1000x nếu khác đơn vị)* → `CompleteMealDialog` → `StockDeductionService.previewPlan` → User xác nhận → `StockDeductionService.completeMealAtomic` → RPC `complete_meal_fefo` *(ACID, FEFO, `FOR UPDATE`, idempotent ✅; nhưng thiếu `ma_lo`/`thoi_diem` và chưa hủy OS notification ❌)*.
- **Workflow đúng đề xuất:** Hợp nhất `currentUserIdProvider` từ MOD-05; chuẩn hóa `he_so_quy_doi` trong `don_vi`; RPC `complete_meal_fefo` ghi đủ `ma_lo` + `thoi_diem` và `GROUP BY food_id` trước khi kiểm tra đủ tồn; client gọi `ReminderService.cancelMealReminder` ngay sau khi complete/cancel/reschedule; không nuốt lỗi DB và không rò rỉ static cache cho user thật.

---

## G. Chức năng chưa triển khai / chưa hoàn thiện

| Chức năng | Trạng thái | File liên quan | Mức độ | Giải thích |
|---|---|---|---|---|
| In-app reminder khi tắt quyền thông báo OS | `IMPLEMENTATION_INCOMPLETE` | `reminder_service.dart` (L267) | HIGH | Hàm `watchDueInAppReminders` là dead code chưa gắn UI. |
| Hủy / cập nhật nhắc nhở OS khi dời/hủy/hoàn thành bữa | `IMPLEMENTATION_INCOMPLETE` | `meal_detail_screen.dart` (L145, 208) | HIGH | Callback luôn là `null`. |
| Hiển thị tên món & ký hiệu đơn vị thật trên chi tiết bữa | `IMPLEMENTATION_INCOMPLETE` | `meal_detail_screen.dart` (L712, 768) | HIGH | Hiện UUID/ID thô. |
| Timezone địa phương & iOS settings cho Local Notification | `IMPLEMENTATION_INCOMPLETE` | `reminder_service.dart` (L64–72) | MEDIUM | `tz.local` mặc định UTC, thiếu `DarwinInitializationSettings`. |

---

## H. Rủi ro tiềm ẩn & I. Checklist kiểm thử đề xuất

- **Rủi ro:** Gọi `complete_meal_fefo` bằng `anonKey` công khai cho bất kỳ `p_user_id` nào (`AUTH-SEC-001`); dời lịch 4 bước rời rạc có thể làm mất món khi mạng yếu (`MPL-BUG-008`).

| Test ID | Test case | Input | Expected result | Priority |
|---|---|---|---|---|
| `TC-MPL-01` | Quy đổi đơn vị `kg ↔ g` và `l ↔ ml` | Công thức cần `0.5 kg` thịt (kho `g`) & `500 g` gạo (kho `kg`) | Quy đổi đúng `500 g` thịt và `0.5 kg` gạo | P0 |
| `TC-MPL-02` | Không nuốt lỗi DB & không rò rỉ mock | Giả lập `PostgrestException` khi `addMealItem` cho user thật | Ném exception ra UI, không ghi vào `_memoryMealItems` | P0 |
| `TC-MPL-03` | RPC `complete_meal_fefo` nguyên tử, FEFO, idempotent | 2 nguyên liệu (1 thiếu tồn → rollback; đủ tồn → trừ lô gần hạn; gọi lần 2) | Thiếu tồn rollback 0 dòng; đủ tồn trừ đúng FEFO + ghi đủ `ma_lo`/`thoi_diem`; gọi lần 2 trả `ALREADY_COMPLETED` | P0 |
| `TC-MPL-04` | Vòng đời Reminder khi Dời / Hủy / Hoàn thành | Đặt nhắc 11:30 → dời sang ngày mai / hủy / hoàn thành | Hủy OS notification cũ, cập nhật/xóa bản ghi `thong_bao` | P1 |

---

## J. Kết luận module

- **Đã hoạt động đúng:** Bất biến cốt lõi **lập kế hoạch KHÔNG trừ kho** và hàm PostgreSQL `complete_meal_fefo` (FEFO, khóa `FOR UPDATE`, all-or-nothing, idempotent) được thiết kế rất chuẩn xác.
- **Điều kiện đạt PASS:** Sửa `MPL-BUG-001`, `MPL-DATA-003`, `MPL-DATA-004`, `AUTH-BUG-004`, đồng bộ cột `bien_dong_kho`, nối đầy đủ `ReminderService` và hiển thị tên món thật.
