# BÁO CÁO AUDIT WORKFLOW TOÀN HỆ THỐNG & LIÊN MODULE

> **Phạm vi:** Đối chiếu luồng xử lý thực tế trong mã nguồn (`main`) với quy tắc nghiệp vụ cốt lõi của Smart Food Life trên cả 5 phân hệ (`MOD-01`–`MOD-05`) và Dashboard.

---

## 1. Bảng đánh giá Workflow liên module

| Module nguồn | Module đích | Sự kiện kích hoạt | Workflow hiện tại (Code thực tế) | Workflow đúng theo nghiệp vụ | Kết quả | Mã lỗi liên quan |
|---|---|---|---|---|---|---|
| **MOD-05 Auth** | **Toàn bộ 5 module** | Đăng nhập / Đăng ký | Gọi `pushAndRemoveUntil(const AuthGateScreen())` không có `authenticatedBuilder` → kẹt ở `ProfileScreen`; không reset `isLocalModeProvider`; 3 module không watch `authStateProvider`. | Reset `isLocalModeProvider = false`, điều hướng vào `MainNavigationShell(key: ValueKey(uid))`, cả 5 module dùng chung 1 `currentUserIdProvider`. | **FAIL (CRITICAL)** | `AUTH-BUG-001`, `AUTH-BUG-004` |
| **MOD-05 Auth** | **Toàn bộ 5 module** | Đăng xuất / Đổi tài khoản A → B | Chỉ invalidate `authStateProvider`; nút dưới trên `ProfileScreen` không pop; static caches (`_memory*`) không reset; MOD-03/04 giữ UID A. | Thu hồi phiên, invalidate toàn bộ user providers, reset static memory caches, recreate `MainNavigationShell` theo UID mới. | **FAIL (CRITICAL)** | `AUTH-BUG-002`, `AUTH-BUG-003`, `AUTH-BUG-004` |
| **MOD-02 Shopping** | **MOD-01 Pantry** | Xác nhận nhận hàng & Đồng bộ kho (`MOD-02-08`) | Không tự nhập khi thêm/đánh dấu đã mua ✅; dùng `actualQuantity` ✅; **NHƯNG** chạy tuần tự không transaction, ghi `shoppingListName` vào `ten_thuc_pham`, `don_vi = ''`, `'IN'` vi phạm `CHECK` `'IMPORT'`, crash khi ghi `bien_dong_kho` và không rollback lô rác; nhánh Mock không ghi vào Kho. | Chạy 1 PostgreSQL RPC `sync_shopping_to_pantry` (`FOR UPDATE`, ACID, idempotent), ghi đúng `ten_thuc_pham`/`don_vi`/`vi_tri`, `loai_bien_dong = 'IMPORT'`, có `ma_lo`, đánh dấu `da_dong_bo_kho = true`. | **FAIL (CRITICAL)** | `SHP-DATA-001`, `SHP-DATA-002`, `SHP-WF-001`, `SHP-WF-002`, `SHP-WF-003` |
| **MOD-01 Pantry** | **MOD-02 Shopping** | Gợi ý thực phẩm sắp hết (`MOD-02-04`) | `SupabasePantryAdapter.getUsableStockForFood()` lọc `bien_dong_kho.ma_lo` (cột không tồn tại và MOD-01/04 không ghi) → luôn trả về `0.0`. | Tính tổng tồn còn hạn chính xác từ `lo_thuc_pham` (hoặc sổ cái có `ma_lo` đồng bộ) rồi so với `nguong_sap_het`. | **FAIL (CRITICAL)** | `PAN-DATA-002`, `SHP-DATA-003` |
| **MOD-03 Recipe** | **MOD-01 Pantry** | Hôm nay nấu gì & So khớp tồn kho (`MOD-03-06/07`) | **Chưa triển khai** trong `lib/features/recipe/`; công thức user tạo sinh `foodId` giả (`'food_thịt_bò'`) không khớp `thuc_pham_global`. | Chọn nguyên liệu từ `thuc_pham_global`/`don_vi`, đọc tồn khả dụng từ MOD-01, quy đổi đơn vị và hiển thị Đủ/Thiếu. | **NOT_IMPLEMENTED / FAIL** | `RCP-FEAT-001`, `RCP-DATA-003` |
| **MOD-03 Recipe** | **MOD-02 Shopping** | Đẩy lượng thiếu vào mua sắm (`MOD-03-08`, `MOD-02-03`) | MOD-03 không có nút đẩy sang MOD-02; bên MOD-02 có `RecipeShortageImportScreen` nhưng bắt user gõ tay mã UUID công thức và tồn kho luôn ra `0.0`. | Nút 1 chạm trên `RecipeDetailScreen` đẩy đúng các nguyên liệu có `shortage > 0` sang danh sách mua đích; bên MOD-02 có Dropdown chọn tên món. | **FAIL (HIGH)** | `RCP-FEAT-002`, `SHP-UI-002`, `SHP-DATA-003` |
| **MOD-03 Recipe** | **MOD-04 Meal Plan** | Thêm món vào kế hoạch (`MOD-03-09`, `MOD-04-03`) | Bên MOD-04 thêm được công thức từ `AddDishScreen` và không trừ kho ✅; nhưng MOD-03 chưa có nút "Thêm vào kế hoạch"; sửa/xóa công thức không check `meal_items` (vi phạm BR-10). | Có CTA từ `RecipeDetailScreen` sang MOD-04; chặn xóa/sửa hồi tố công thức đã dùng trong bữa `COMPLETED`. | **PARTIAL FAIL** | `RCP-FEAT-003`, `RCP-DATA-001`, `RCP-DATA-002` |
| **MOD-04 Meal Plan** | **MOD-01 Pantry** | Lập, sửa, dời, hủy kế hoạch bữa ăn (`MOD-04-01..05`) | Hoàn toàn **không trừ kho** ✅; tuy nhiên bấm xem ô trống tự tạo `PLANNED` rỗng; dời lịch 4 bước không atomic và không cập nhật/hủy nhắc nhở OS. | Chỉ tạo `Meal` khi có món; dời lịch bằng 1 RPC transaction và đồng bộ hủy/đặt lại `ReminderService`. | **PASS WITH ISSUES** | `MPL-BUG-008`, `MPL-WF-006`, `MPL-WF-010` |
| **MOD-04 Meal Plan** | **MOD-01 Pantry** | Hoàn thành bữa ăn & Trừ kho FEFO (`MOD-04-07/08`) | RPC `complete_meal_fefo` chạy ACID, FEFO, khóa `FOR UPDATE`, rollback khi thiếu tồn, idempotent ✅; **NHƯNG** client quy đổi `toBaseFactor = 1.0` sai 1000 lần (`kg↔g`), SQL thiếu `ma_lo`/`thoi_diem`, và client không hủy OS notification. | Quy đổi chuẩn theo `don_vi.he_so_quy_doi`, RPC ghi đủ `ma_lo`/`thoi_diem`, hủy OS notification sau commit. | **FAIL (CRITICAL)** | `MPL-DATA-003`, `MPL-DATA-005`, `MPL-WF-006` |
| **Dashboard** | **MOD-01 / 02 / 04 / 05** | Hiển thị tổng quan & điều hướng | "Bữa ăn hôm nay" đọc nhầm `mealsInRangeProvider` (ra `0` khi đổi tuần); "Sắp hết hạn" đếm cả đã hết hạn nhưng bấm vào lọc ẩn hết hạn; nút Thông báo là dead button; tên không refresh khi sửa hồ sơ. | Dùng `todayMealsProvider` độc lập, đồng bộ bộ lọc HSD, nối `NotificationsScreen`, đọc tên từ `userProfileProvider`. | **FAIL (HIGH)** | `DASH-BUG-001`, `DASH-BUG-002`, `DASH-BUG-003`, `DASH-UI-001`, `AUTH-BUG-005` |

---

## 2. Những Workflow sai nghiêm trọng nhất cần ưu tiên khắc phục

1. **Workflow Đăng nhập / Đăng ký bị khóa chết (`AUTH-BUG-001`):** Người dùng đăng nhập/đăng ký thành công bị `pushAndRemoveUntil(const AuthGateScreen())` đẩy vào `ProfileScreen` không có thanh điều hướng 5 tab.
2. **Workflow Đồng bộ Mua sắm → Kho thực phẩm (`SHP-DATA-001`, `SHP-DATA-002`, `SHP-WF-001`):** Trên Supabase thật bị crash 100%, chèn lô sai tên (`ten_thuc_pham = tên danh sách mua`) không rollback được và không chống nhập trùng khi bấm lặp.
3. **Workflow Hoàn thành bữa ăn → Trừ kho FEFO khi khác đơn vị (`MPL-DATA-003`):** Do `toBaseFactor` luôn bằng `1.0`, dùng `500 g` gạo (cơ sở `kg`) bị đòi trừ `500 kg` (báo thiếu kho giả) hoặc dùng `1 kg` thịt (cơ sở `g`) chỉ trừ `1 g`.
4. **Workflow Xem & Sắp xếp FEFO trong Kho (`PAN-DATA-001`, `PAN-DATA-002`, `PAN-DATA-003`):** `FoodBatch.fromMap` đọc sai tên cột khiến 100% lô thật báo "Hết hạn hôm nay", `StockMovement.fromMap` sai thời gian, lọc danh mục luôn trả rỗng.
5. **Workflow Đổi tài khoản / Chế độ Local Mode (`AUTH-BUG-003`, `AUTH-BUG-004`):** 4 provider UID tách rời khiến dữ liệu bị ghi/đọc chéo tài khoản và Local Mode bị đóng băng UI (`PAN-BUG-013`, `SHP-BUG-003`, `RCP-UI-004`, `MPL-WF-010`).

---

## 3. Những Workflow bị thiếu bước (WORKFLOW_MISSING)

- **MOD-01:** Thiếu Điều chỉnh kiểm kê (`ADJUST`), Chuyển vị trí lưu trữ lô (giữ nguyên tồn), Sửa/Xóa thực phẩm có kiểm tra tham chiếu, Sửa/Xóa vị trí lưu trữ có kiểm tra lô tồn, Dialog xác nhận trước khi Hủy lô.
- **MOD-03:** Thiếu toàn bộ 4 workflow liên kết: Hôm nay nấu gì (`MOD-03-06`), So khớp tồn kho (`MOD-03-07`), Đẩy lượng thiếu sang Mua sắm (`MOD-03-08`), Thêm món vào Kế hoạch (`MOD-03-09`); thiếu kiểm tra tham chiếu `meal_items` (BR-10) trước khi sửa/xóa công thức.
- **MOD-04:** Thiếu bước hủy/cập nhật OS Notification khi Dời lịch / Hủy bữa / Hoàn thành bữa; thiếu UI hiển thị In-app Reminder (`watchDueInAppReminders`).
- **MOD-05 & Dashboard:** Thiếu lối vào `VerifyEmailScreen` (`MOD-05-03`), thiếu upload ảnh thật (`MOD-05-07`), thiếu màn hình Trung tâm Thông báo (`DASH-UI-001`).
