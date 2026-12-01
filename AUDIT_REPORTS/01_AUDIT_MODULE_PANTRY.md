# BÁO CÁO AUDIT MODULE 1: MOD-01 — PANTRY (QUẢN LÝ KHO THỰC PHẨM)

---

## A. Thông tin module

- **Tên module (tài liệu & code):** `MOD-01: Quản lý Kho thực phẩm` (`lib/features/pantry/`) — Phụ trách theo `AGENTS.md`: Nguyễn Văn Định.
- **Mục tiêu:** Theo dõi thực phẩm cá nhân theo từng lô (`lo_thuc_pham`), vị trí lưu trữ (`vi_tri_luu_tru`), hạn sử dụng (FEFO), ngưỡng tồn tối thiểu (`food_minimum_stock`) và lịch sử sổ cái biến động kho (`bien_dong_kho`: `IN`/`IMPORT`, `CONSUME`, `ADJUST`, `DISCARD`).
- **Các chức năng chính:** Nhập thực phẩm thủ công (`MOD-01-01`), Quét mã vạch (`MOD-01-02` — đang mô phỏng), Nhận diện ảnh AI (`MOD-01-03` — chưa triển khai), Quản lý vị trí lưu trữ (`MOD-01-04`), Chuyển vị trí & Điều chỉnh/Hủy lô (`MOD-01-05` — mới có hủy lô), Theo dõi hạn dùng & sắp hết (`MOD-01-06`), Đồng bộ nhập từ Mua sắm (`MOD-01-07`), Ghi nhận tiêu thụ từ Kế hoạch bữa ăn (`MOD-01-08`).
- **Các màn hình:**
  1. `PantryHomeScreen` (`lib/features/pantry/presentation/screens/pantry_home_screen.dart`)
  2. `AddBatchScreen` (`lib/features/pantry/presentation/screens/add_batch_screen.dart`)
  3. `FoodDetailScreen` (`lib/features/pantry/presentation/screens/food_detail_screen.dart`)
  4. `StockMovementHistoryScreen` (`lib/features/pantry/presentation/screens/stock_movement_screen.dart`)
  5. `StorageLocationsScreen` (`lib/features/pantry/presentation/screens/storage_locations_screen.dart`)
  6. Dialog: `BarcodeScannerDialog` (`lib/features/pantry/presentation/widgets/barcode_scanner_dialog.dart`)
- **Các file code liên quan (16 files + 1 test):**
  - `lib/features/pantry/pantry_module.dart`
  - `lib/features/pantry/shared/pantry_colors.dart`
  - `lib/features/pantry/data/models/{food_item.dart, food_batch.dart, stock_movement.dart}`
  - `lib/features/pantry/data/{pantry_mock_data.dart, pantry_repository.dart}`
  - `lib/features/pantry/presentation/providers/pantry_providers.dart`
  - `lib/features/pantry/presentation/screens/{pantry_home_screen.dart, add_batch_screen.dart, food_detail_screen.dart, stock_movement_screen.dart, storage_locations_screen.dart}`
  - `lib/features/pantry/presentation/widgets/{barcode_scanner_dialog.dart, batch_item_tile.dart, food_card.dart}`
  - `test/features/pantry/pantry_test.dart`
- **Các module phụ thuộc:** `MOD-05 Auth` (`auth_providers.dart` → `currentUserIdProvider`).
- **Các module liên kết:** `MOD-02 Shopping` (`pantry_adapter.dart`), `MOD-03 Recipe` (so khớp nguyên liệu — chưa nối), `MOD-04 Meal Plan` (`stock_deduction_service.dart`, `complete_meal_fefo`), `HomeDashboardScreen`.
- **Các thành phần database (thực tế Supabase PostgreSQL):** `thuc_pham_global`, `lo_thuc_pham`, `bien_dong_kho`, `vi_tri_luu_tru`, `food_minimum_stock`. *(Lưu ý: `AGENTS.md` và `firestore.rules` vẫn ghi Cloud Firestore — lệch kiến trúc thực tế).*
- **Trạng thái triển khai tổng quan:** Triển khai được MVP hiển thị kho/nhập/hủy lô trên Local Mock, nhưng **bị hỏng nặng trên dữ liệu thật (Supabase)** do lệch tên cột ở `FoodBatch.fromMap`, `StockMovement.fromMap`, thiếu `ma_lo` trong `bien_dong_kho`, thiếu transaction nguyên tử và thiếu nhiều nghiệp vụ CRUD cốt lõi.

---

## B. Tổng quan kết quả audit

| Mức độ | Số lượng | Mã lỗi |
|---|---:|---|
| **CRITICAL** | 5 | `PAN-DATA-001`, `PAN-DATA-002`, `PAN-DATA-003`, `PAN-DATA-004`, `PAN-BUG-005` |
| **HIGH** | 6 | `PAN-BUG-006`, `PAN-VAL-007`, `PAN-WF-008`, `PAN-WF-009`, `PAN-SEC-010`, `PAN-INC-011` |
| **MEDIUM** | 4 | `PAN-UI-012`, `PAN-BUG-013`, `PAN-BUG-014`, `PAN-UI-015` |
| **LOW** | 2 | `PAN-TEST-016`, `PAN-UI-017` |
| **INFO** | 0 | *(Xem lỗi liên module `AUTH-SEC-001` tại báo cáo tổng thể)* |
| **Tổng cộng** | **17** | |

- **Đánh giá tổng thể module:** **FAIL**
- **Lý do:** Tồn tại 5 lỗi `CRITICAL` làm hỏng trực tiếp hiển thị hạn sử dụng/FEFO (`PAN-DATA-001`), phá vỡ tính tồn khả dụng của MOD-02 (`PAN-DATA-002`), làm hỏng bộ lọc danh mục & cảnh báo sắp hết (`PAN-DATA-003`), ghi đè bảng danh mục toàn cục (`PAN-DATA-004`) và thiếu giao dịch nguyên tử khi nhập/hủy lô (`PAN-BUG-005`).

---

## C. Danh sách lỗi

| ID | Severity | Category | Tên lỗi | File | Dòng | Mô tả ngắn | Workflow hiện tại | Workflow đúng | Hậu quả | Hướng xử lý |
|---|---|---|---|---|---:|---|---|---|---|---|
| `PAN-DATA-001` | CRITICAL | `DATA_INCONSISTENCY` | `FoodBatch.fromMap` đọc sai toàn bộ tên cột Supabase | `lib/features/pantry/data/models/food_batch.dart` | 58–75 | Đọc `ma_thuc_pham`, `ten_vi_tri`, `ngay_nhap`, `han_su_dung` thay vì cột Supabase `thuc_pham_id`, `vi_tri`, `created_at`, `ngay_het_han`. | Mọi lô từ Supabase có `expiryDate = DateTime.now()`, `locationName = 'Ngăn mát'`, `foodId = ''`. | Đọc đúng cột Supabase (có fallback key cũ). | 100% lô báo "Hết hạn hôm nay", FEFO vô hiệu. | Cập nhật `FoodBatch.fromMap` đọc cả key Supabase & fallback. |
| `PAN-DATA-002` | CRITICAL | `DATA_INCONSISTENCY` | Không ghi `ma_lo` vào `bien_dong_kho` & `StockMovement.fromMap` đọc sai cột `thoi_diem` | `lib/features/pantry/data/pantry_repository.dart`; `stock_movement.dart` | 258–270, 333–342; 50–69 | `addFoodBatch`/`discardBatch` bỏ quên biến `batchId`, không ghi `ma_lo`; `StockMovement.fromMap` đọc `thoi_diem` thay vì `created_at`. | `bien_dong_kho` không gắn lô; mọi lịch sử có `timestamp = DateTime.now()`. | Ghi đầy đủ `ma_lo`, đọc `created_at ?? thoi_diem`. | Phá vỡ `getUsableStockForFood` của MOD-02 (luôn trả `0.0`), sai giờ lịch sử kho. | Thêm `ma_lo` (đồng bộ SQL + MOD-04) và sửa `StockMovement.fromMap`. |
| `PAN-DATA-003` | CRITICAL | `DATA_INCONSISTENCY` | `watchFoodItems` không join `thuc_pham_global` & `food_minimum_stock` | `lib/features/pantry/data/pantry_repository.dart` | 31–80 | Gán cứng `categoryName: ''`, mặc định `minimumStock: 1.0`, lô tồn = 0 vẫn hiện badge "Còn hạn". | Chỉ stream `lo_thuc_pham` không lấy danh mục và ngưỡng tối thiểu. | Kết hợp metadata từ `thuc_pham_global` & `food_minimum_stock`, xử lý `totalStock <= 0`. | Bấm bất kỳ chip danh mục nào đều ra rỗng; sửa ngưỡng tối thiểu vô tác dụng. | Join/combine `thuc_pham_global` + `food_minimum_stock`; thêm trạng thái hết hàng. |
| `PAN-DATA-004` | CRITICAL | `SECURITY_ISSUE` | Ghi đè bảng `thuc_pham_global` dùng chung & lệch kiến trúc Firestore/Supabase | `lib/features/pantry/data/pantry_repository.dart` | 219–243 | `addFoodBatch` chạy `UPDATE thuc_pham_global` với `don_vi_co_so` chuỗi tự do (`'kg'`, `'bó'`). | User nhập trùng tên → ghi đè `don_vi_co_so = 'unit_g'` của toàn hệ thống. | Không update bảng global từ client; chuẩn hóa `don_vi_co_so` theo bảng `don_vi`. | Làm hỏng quy đổi đơn vị của MOD-02/03/04 cho mọi người dùng khác. | Bỏ `UPDATE thuc_pham_global`; chuẩn hóa unit ID; áp dụng RLS. |
| `PAN-BUG-005` | CRITICAL | `BUG` | `addFoodBatch` & `discardBatch` không nguyên tử (Non-Atomic), dễ double-discard | `lib/features/pantry/data/pantry_repository.dart` | 190–271, 278–343 | Chạy 3 request HTTP tuần tự không có transaction; `discardBatch` không kiểm tra `qty <= 0`. | Rớt mạng giữa chừng tạo lô mồ côi thiếu log; bấm 2 lần ghi 2 dòng `DISCARD`. | Thực thi trong PostgreSQL RPC với `FOR UPDATE` và guard `qty > 0`. | Lệch tồn kho giữa `lo_thuc_pham` và sổ cái `bien_dong_kho`, sổ cái có thể âm. | Tạo RPC `add_pantry_batch` & `discard_pantry_batch` (ACID). |
| `PAN-BUG-006` | HIGH | `BUG` | `FoodDetailScreen` bị Stale UI, hủy lô không `await`, không `try/catch`, không xác nhận | `lib/features/pantry/presentation/screens/food_detail_screen.dart` | 10–16, 59–87, 128–137 | Nhận `FoodItem` tĩnh; bấm thùng rác là hủy ngay không confirm, không await, leak `TextEditingController`. | Hủy hết lô hoặc sửa ngưỡng xong UI vẫn hiện số cũ; báo "Đã hủy" giả khi mất mạng. | Watch stream reactive theo `foodId`; hiện dialog xác nhận hủy; `await` trong `try/catch`. | Mất dữ liệu do bấm nhầm; hiển thị sai tổng tồn & ngưỡng cảnh báo. | Chuyển sang đọc reactive từ `pantryFoodsStreamProvider` + dialog xác nhận. |
| `PAN-VAL-007` | HIGH | `VALIDATION_MISSING` | Thiếu validation tầng Repository & nuốt lỗi `updateFoodMinimumStock` | `lib/features/pantry/data/pantry_repository.dart`; `add_batch_screen.dart` | 190–204, 425–440; 56 | Không chặn `quantity <= 0`/`NaN`/`Infinity` hay `minimumStock < 0` ở Repo; `catch (_) {}` nuốt lỗi. | Có thể ghi số lượng không hợp lệ nếu gọi từ service khác; lỗi lưu ngưỡng bị che giấu. | Validate đầy đủ ở Repository và rethrow lỗi ra UI. | Nguy cơ tồn âm/dữ liệu rác và UI báo thành công giả. | Thêm guard `ArgumentError` ở Repo và bỏ `catch (_) {}`. |
| `PAN-WF-008` | HIGH | `WORKFLOW_MISSING` | Thiếu các nghiệp vụ CRUD cốt lõi (Sửa/Xóa thực phẩm, `ADJUST`, Chuyển vị trí lô, Sửa/Xóa vị trí) | `pantry_repository.dart`; `food_detail_screen.dart`; `storage_locations_screen.dart` | Toàn file | Chỉ có Thêm lô và Hủy toàn bộ lô; chưa có Sửa/Xóa thực phẩm, Điều chỉnh `ADJUST`, Chuyển vị trí, Sửa/Xóa vị trí. | Nhập sai số lượng hoặc đổi ngăn tủ không sửa được, phải hủy cả lô nhập lại. | Bổ sung đầy đủ Sửa/Xóa (có kiểm tra tham chiếu), `ADJUST` (chặn < 0), Move (giữ nguyên tồn). | Không đáp ứng `MOD-01-04`, `MOD-01-05` và BR-02, BR-13. | Triển khai RPC + UI cho Adjust, Transfer Location, Edit/Delete có guard. |
| `PAN-WF-009` | HIGH | `WORKFLOW_ERROR` | Vị trí lưu trữ & Danh mục trên `AddBatchScreen` bị hardcode lệch DB | `lib/features/pantry/presentation/screens/add_batch_screen.dart`; `pantry_home_screen.dart` | 24–42; 22–29 | `AddBatchScreen` hardcode `_locations` (không đọc `vi_tri_luu_tru`) và có 8 danh mục, `PantryHomeScreen` chỉ có 6 chip. | Vị trí user tự tạo trong `StorageLocationsScreen` không hiện khi nhập kho. | Load vị trí động từ `storageLocationsProvider`; dùng chung hằng danh mục. | Tính năng thêm vị trí trở nên vô dụng; không lọc được Trái cây/Đồ khô/Khác. | Tạo `storageLocationsProvider` dùng chung và đồng bộ danh mục. |
| `PAN-SEC-010` | HIGH | `SECURITY_ISSUE` | Rò rỉ Mock data khi Auth loading & dùng `static` mutable lists | `lib/features/auth/presentation/providers/auth_providers.dart`; `pantry_repository.dart` | 18–23; 18–23, 426–429 | Khi `authStateProvider` đang loading, fallback về `mock_user_nguyen_van_dinh`; `updateFoodMinimumStock` mutate `_memoryFoods` kể cả với user thật. | User thật thoáng thấy kho giả khi khởi động; các test bị nhiễm state lẫn nhau. | Chỉ dùng mock khi `isLocalModeProvider == true`; tách instance state. | Rò rỉ dữ liệu mẫu và bất ổn định state. | Tách `AsyncLoading` khỏi mock mode; bỏ `static` mutable list. |
| `PAN-INC-011` | HIGH | `IMPLEMENTATION_INCOMPLETE` | Quét mã vạch là UI giả lập (5 mã hardcode) & AI nhận diện ảnh chưa triển khai | `lib/features/pantry/presentation/widgets/barcode_scanner_dialog.dart` | 28–208 | Không dùng camera thật, không tra `ma_vach` trong DB, không gắn vào `AddBatchScreen`; AI chưa có code. | Chỉ bấm chọn 1 trong 5 mã mẫu trên ô tìm kiếm. | Camera barcode scanner thật + tra DB `ma_vach` + gắn vào `AddBatchScreen`; ghi rõ phạm vi AI. | Không quét được sản phẩm thật để nhập kho nhanh. | Tích hợp `mobile_scanner` (hoặc đánh dấu demo) và gắn nút quét vào `AddBatchScreen`. |
| `PAN-UI-012` | MEDIUM | `UI_UX_ISSUE` | Thiếu Error/Loading states & `selectedExpiryFilterProvider` không có UI | `pantry_home_screen.dart`; `food_detail_screen.dart`; `storage_locations_screen.dart` | 43, 193–255; 35–39; 114–126 | `PantryHomeScreen` bỏ qua `hasError` (hiện nhầm "Kho trống"); không có nút lọc HSD; `StorageLocationsScreen` tạo Future trong `build()`. | Khi mất mạng app báo "Kho thực phẩm trống"; không bấm lọc được đồ sắp/đã hết hạn. | Dùng `.when(data, loading, error)`; thêm chip lọc HSD; chuyển `getStorageLocations` sang Riverpod. | Người dùng tưởng mất hết dữ liệu khi rớt mạng. | Xử lý đầy đủ `AsyncError`, bổ sung UI lọc HSD & Riverpod provider cho vị trí. |
| `PAN-BUG-013` | MEDIUM | `BUG` | Chế độ Mock/Local dùng `Stream.value(...)` không tự cập nhật UI | `lib/features/pantry/data/pantry_repository.dart` | 32–34, 142–146, 165–169, 351–355 | Stream in-memory phát 1 lần rồi đóng. | Ở Local mode, thêm/hủy lô xong UI không tự cập nhật. | Dùng `StreamController.broadcast()` phát sự kiện mỗi khi mutate memory store. | Chế độ Local/Guest bị đơ UI sau thao tác ghi. | Thêm broadcast controller cho nhánh in-memory. |
| `PAN-BUG-014` | MEDIUM | `BUG` | Không nhất quán `pantryUserIdProvider` vs `currentUserIdProvider` & tìm tên phân biệt hoa/thường | `food_detail_screen.dart`; `storage_locations_screen.dart`; `pantry_repository.dart` | 21; 92; 222 | `addFoodBatch` dùng `.eq('ten', trimmedName)` phân biệt hoa/thường trên Postgres. | Nhập `"Thịt bò"` và `"thịt bò"` tạo ra 2 thực phẩm trùng lặp. | Dùng `.ilike('ten', trimmedName)` và thống nhất `pantryUserIdProvider`. | Phân mảnh tồn kho cùng một thực phẩm. | Đổi `.eq` sang `.ilike` và chuẩn hóa provider UID. |
| `PAN-UI-015` | MEDIUM | `UI_UX_ISSUE` | `StockMovementHistoryScreen` thiếu đơn vị tính, thiếu năm, sai format giờ | `lib/features/pantry/presentation/screens/stock_movement_screen.dart` | 40–42, 81, 88 | Hiển thị `+3.0` không có đơn vị, giờ dạng `9:05 ngày 2/12`. | Khó biết số lượng là gam hay hộp, không rõ năm giao dịch. | Hiển thị kèm đơn vị và định dạng `HH:mm dd/MM/yyyy`. | Giảm khả năng đối chiếu lịch sử sổ cái. | Thêm trường `unit` và format ngày giờ chuẩn. |
| `PAN-TEST-016` | LOW | `DESIGN_ISSUE` | Unit test quá mỏng — chỉ test mock, bỏ lọt toàn bộ lỗi mapping Supabase | `test/features/pantry/pantry_test.dart` | 1–107 | 4 test chỉ chạy trên `mock_test_user`, không test `fromMap`/`toMap` hay validation biên. | `flutter test` báo pass 4/4 nhưng thực tế app hỏng nặng trên Supabase. | Bổ sung test `fromMap`/`toMap` theo JSON Supabase thật và test biên. | Không phát hiện được regression khi đổi schema. | Viết thêm unit test serialization và negative cases. |
| `PAN-UI-017` | LOW | `UI_UX_ISSUE` | Code thừa (`onAddBatch`, unused imports) & dialog không báo lỗi khi nhập sai | `food_card.dart`; `food_detail_screen.dart`; `storage_locations_screen.dart` | 3, 11, 16; 184–194; 67–81 | Bấm "Lưu" trong dialog sửa ngưỡng/thêm vị trí với input âm hoặc rỗng thì im lặng. | Không có phản hồi lỗi trường nhập trong dialog. | Gắn `Form`/`TextFormField` validator và dọn code thừa. | Trải nghiệm nhập liệu kém rõ ràng. | Thêm validator trong dialog và xóa unused symbols. |

---

## D. Phân tích chi tiết các lỗi trọng tâm

### `PAN-DATA-001` — `FoodBatch.fromMap` đọc sai toàn bộ tên cột Supabase
- **Severity:** `CRITICAL` | **Category:** `DATA_INCONSISTENCY`
- **File:** `lib/features/pantry/data/models/food_batch.dart` (`FoodBatch.fromMap`, dòng 58–75) & `lib/features/pantry/data/pantry_repository.dart` (dòng 148–183, 246–256).
- **Workflow hiện tại:** `PantryRepository.addFoodBatch` ghi `thuc_pham_id`, `vi_tri`, `created_at`, `ngay_het_han` lên bảng `lo_thuc_pham`, nhưng `FoodBatch.fromMap` lại đọc `ma_thuc_pham`, `ten_vi_tri`, `ngay_nhap`, `han_su_dung` (tất cả đều `null` → fallback `DateTime.now()`, `'Ngăn mát'`, `''`).
- **Workflow đúng:** Đọc chuẩn cột Supabase (`thuc_pham_id`, `vi_tri`, `created_at`, `ngay_het_han`) kèm fallback tương thích ngược.
- **Nguyên nhân:** Migrate từ Firestore sang Supabase nhưng quên cập nhật model `FoodBatch`.
- **Tác động:** Mọi lô hàng của user thật đều báo **"Hết hạn hôm nay!"**, làm sai lệch 100% cảnh báo trên `PantryHomeScreen` & `HomeDashboardScreen` và phá hỏng thứ tự FEFO.
- **Cách tái hiện:** Đăng nhập Firebase thật → Nhập 1 lô HSD +10 ngày ở `'Ngăn đông tủ lạnh'` → Mở chi tiết thực phẩm sẽ thấy HSD = hôm nay và vị trí = `'Ngăn mát'`.
- **Ảnh hưởng module khác:** Có — ảnh hưởng trực tiếp `HomeDashboardScreen` (thẻ "Sắp hết hạn").
- **Cần test lại:** `FoodBatch.fromMap` với JSON thật từ Supabase, thứ tự FEFO, đếm `urgentCount`.

### `PAN-DATA-002` — Thiếu `ma_lo` trong `bien_dong_kho` & `StockMovement.fromMap` đọc sai cột `thoi_diem`
- **Severity:** `CRITICAL` | **Category:** `DATA_INCONSISTENCY`
- **File:** `lib/features/pantry/data/pantry_repository.dart` (`addFoodBatch` dòng 258–270, `discardBatch` dòng 333–342), `lib/features/pantry/data/models/stock_movement.dart` (dòng 50–69).
- **Workflow hiện tại:** Biến `batchId` lấy được sau khi insert `lo_thuc_pham` (dòng 258) bị bỏ quên (`dart analyze` cũng cảnh báo `unused_local_variable`). `bien_dong_kho` ghi `created_at` nhưng `StockMovement.fromMap` đọc `thoi_diem`.
- **Tác động:** Phá vỡ hợp đồng sổ cái với MOD-02 (`SupabasePantryAdapter.getUsableStockForFood` lọc theo `ma_lo` → luôn trả `0.0`); mọi lịch sử biến động kho hiển thị thời gian hiện tại.
- **Ảnh hưởng module khác:** Rất lớn — trực tiếp gây ra `SHP-DATA-003` (MOD-02) và tương đồng với `MPL-DATA-005` (MOD-04).

### `PAN-DATA-003` — `watchFoodItems` không join `thuc_pham_global` và `food_minimum_stock`
- **Severity:** `CRITICAL` | **Category:** `DATA_INCONSISTENCY`
- **File:** `lib/features/pantry/data/pantry_repository.dart` (`watchFoodItems`, dòng 31–80).
- **Nguyên nhân & Tác động:** Stream trực tiếp bảng `lo_thuc_pham` và gán cứng `categoryName: ''`, `minimumStock: 1.0`. Khiến chip lọc danh mục ở `PantryHomeScreen` luôn trả danh sách trống trên dữ liệu thật và thay đổi ngưỡng tồn tối thiểu không có tác dụng hiển thị.

### `PAN-DATA-004` — Ghi đè bảng `thuc_pham_global` dùng chung
- **Severity:** `CRITICAL` | **Category:** `SECURITY_ISSUE`
- **File:** `lib/features/pantry/data/pantry_repository.dart` (`addFoodBatch`, dòng 219–243).
- **Nguyên nhân & Tác động:** Khi tìm thấy tên thực phẩm trong `thuc_pham_global`, client chạy `UPDATE thuc_pham_global SET don_vi_co_so = baseUnit`. Nếu user nhập `"Thịt bò tươi"` với đơn vị `"miếng"`, cột chuẩn `'unit_g'` bị ghi đè, làm hỏng quy đổi đơn vị của MOD-02, MOD-03, MOD-04 cho toàn bộ người dùng.

### `PAN-BUG-005` — Thiếu giao dịch nguyên tử (ACID) khi nhập/hủy lô
- **Severity:** `CRITICAL` | **Category:** `BUG`
- **File:** `lib/features/pantry/data/pantry_repository.dart` (`addFoodBatch` dòng 190–271, `discardBatch` dòng 278–343).
- **Nguyên nhân & Tác động:** 3 lời gọi REST tách biệt không có transaction/lock `FOR UPDATE`; `discardBatch` không kiểm tra `qty <= 0` nên double-tap ghi trùng 2 dòng `DISCARD`, làm âm số dư sổ cái `bien_dong_kho`.

*(Chi tiết đầy đủ các lỗi `PAN-BUG-006` đến `PAN-UI-017` được tổng hợp nhất quán trong Bảng C ở trên và file `06_BUG_LIST.md`).*

---

## E. Workflow hiện tại của module (truy vết từ code)

1. **Xem kho & lọc (`PantryHomeScreen`):** `PantryHomeScreen` watch `pantryFoodsStreamProvider` → `PantryRepository.watchFoodItems` (stream `lo_thuc_pham` → group thành `FoodItem` với `categoryName = ''`, `minimumStock = 1.0`) và `expiringBatchesStreamProvider` (parse qua `FoodBatch.fromMap` lỗi ngày HSD) → `filteredFoodsProvider` lọc theo từ khóa và danh mục.
2. **Nhập kho (`AddBatchScreen`):** Người dùng nhập form (vị trí lấy từ mảng hardcode `_locations`) → `AddBatchScreen._submit()` → `PantryRepository.addFoodBatch()` → chạy 3 request tuần tự: tìm/cập nhật `thuc_pham_global` → insert `lo_thuc_pham` → insert `bien_dong_kho` (thiếu `ma_lo`).
3. **Xem chi tiết & Hủy lô (`FoodDetailScreen`):** Nhận `FoodItem` tĩnh → `StreamBuilder` gọi `watchBatchesForFood` → bấm thùng rác gọi ngay `repo.discardBatch` (không confirm, không await, không try/catch) → cập nhật `lo_thuc_pham.so_luong = 0` và insert `bien_dong_kho` (`DISCARD`, thiếu `ma_lo`).

---

## F. Workflow đúng đề xuất

- **Nhập kho (ACID):** UI chọn thực phẩm từ danh mục chuẩn + chọn vị trí động từ `vi_tri_luu_tru` → gọi PostgreSQL RPC `add_pantry_batch` trong 1 transaction: không ghi đè `thuc_pham_global`, tạo `lo_thuc_pham`, ghi `bien_dong_kho` (`IMPORT`, có `ma_lo`, `so_luong_nhap > 0`).
- **Điều chỉnh (`ADJUST`) / Chuyển vị trí / Hủy lô (`DISCARD`):** Hiện dialog xác nhận có lý do → gọi RPC có `SELECT ... FOR UPDATE`: chuyển vị trí chỉ sửa `vi_tri` (giữ nguyên tồn, không sinh biến động); điều chỉnh/hủy kiểm tra `qty > 0` và tồn sau điều chỉnh `>= 0` rồi mới ghi `bien_dong_kho`.

---

## G. Những chức năng chưa triển khai hoặc chưa hoàn thiện

| Chức năng | Trạng thái | File liên quan | Mức độ | Giải thích |
|---|---|---|---|---|
| Sửa / Xóa thực phẩm (kèm check tham chiếu) | `NOT_IMPLEMENTED` | `pantry_repository.dart`, `food_detail_screen.dart` | HIGH | Chưa có hàm repo và UI. |
| Điều chỉnh số lượng lô (`ADJUST`) | `NOT_IMPLEMENTED` | `pantry_repository.dart`, `batch_item_tile.dart` | HIGH | Mới có enum `StockMovementType.adjust`. |
| Chuyển vị trí lưu trữ lô (giữ nguyên tồn) | `NOT_IMPLEMENTED` | `pantry_repository.dart`, `batch_item_tile.dart` | HIGH | Chưa có nghiệp vụ & UI. |
| Sửa / Xóa vị trí lưu trữ (chặn xóa khi còn lô) | `NOT_IMPLEMENTED` | `storage_locations_screen.dart` | HIGH | Chỉ có Xem & Thêm. |
| Quét mã vạch thật (Camera + DB `ma_vach`) | `IMPLEMENTATION_INCOMPLETE` | `barcode_scanner_dialog.dart` | HIGH | Chỉ là dialog mô phỏng 5 mã cố định. |
| Nhận diện ảnh thực phẩm bằng AI | `NOT_IMPLEMENTED` | — | MEDIUM | Chưa có code/service. |
| Lọc trạng thái HSD trên UI | `IMPLEMENTATION_INCOMPLETE` | `pantry_home_screen.dart` | MEDIUM | Đã có `selectedExpiryFilterProvider` nhưng chưa có nút lọc. |

---

## H. Những rủi ro tiềm ẩn

1. **Sai lệch tồn kho đa phân hệ:** MOD-01/04 dùng `lo_thuc_pham.so_luong` còn MOD-02 tính từ `bien_dong_kho.ma_lo` → một khi mất đồng bộ (do thiếu transaction hoặc thiếu `ma_lo`), toàn bộ gợi ý mua sắm và trừ kho bị sai.
2. **Hỏng dữ liệu toàn hệ thống:** Bất kỳ người dùng nào cũng có thể ghi đè `don_vi_co_so` trên `thuc_pham_global`.
3. **Mất kiểm soát bảo mật:** Không có Supabase RLS gắn với Firebase Auth JWT (liên kết `AUTH-SEC-001`).

---

## I. Checklist kiểm thử đề xuất

| Test ID | Test case | Input | Expected result | Priority |
|---|---|---|---|---|
| `TC-PAN-01` | Parse `FoodBatch.fromMap` từ JSON Supabase | Row có `thuc_pham_id`, `vi_tri: 'Ngăn đông'`, `ngay_het_han: +10d` | `foodId`, `locationName`, `expiryDate` khớp 100%, `daysRemaining == 10` | P0 |
| `TC-PAN-02` | Ghi `ma_lo` & parse `StockMovement` | Thêm 1 lô mới qua `addFoodBatch` | `bien_dong_kho.ma_lo == lo_thuc_pham.id`; `timestamp` khớp `created_at` | P0 |
| `TC-PAN-03` | Lọc danh mục & ngưỡng tồn tối thiểu | User thật nhập 1 món `'Rau củ'`, đặt `minimumStock = 5` | Bấm chip `'Rau củ'` thấy món đó; `FoodDetailScreen` & badge `Sắp hết` cập nhật tức thì | P0 |
| `TC-PAN-04` | Chống double-discard & validation âm | Gọi `discardBatch` 2 lần liên tiếp; gọi `addFoodBatch(quantity: -1)` | Chỉ ghi 1 dòng `DISCARD`; `quantity <= 0` bị ném `ArgumentError` | P0 |
| `TC-PAN-05` | Chuyển vị trí & Điều chỉnh `ADJUST` | Chuyển lô sang `'Ngăn đông'`; giảm kiểm kê 100g | Chuyển vị trí giữ nguyên tồn (0 movement); `ADJUST` chặn kết quả `< 0` | P1 |

---

## J. Kết luận module

- **Đã hoạt động đúng:** Cấu trúc tách lô theo HSD trên Local Mock, thiết kế màu sắc chuẩn `AGENTS.md`, 4/4 unit test mock hiện có pass.
- **Cần sửa ngay (Blocker):** `PAN-DATA-001`, `PAN-DATA-002`, `PAN-DATA-003`, `PAN-DATA-004`, `PAN-BUG-005`.
- **Điều kiện đạt PASS:** Khắc phục toàn bộ 5 lỗi CRITICAL và 6 lỗi HIGH, bổ sung RPC transaction nguyên tử cho nhập/hủy/điều chỉnh/chuyển vị trí và đạt 100% pass bộ test mapping Supabase thật.
