# BÁO CÁO AUDIT MODULE 2: MOD-02 — SHOPPING (QUẢN LÝ MUA SẮM)

---

## A. Thông tin module

- **Tên module (tài liệu & code):** `MOD-02: Quản lý Mua sắm` (`lib/features/shopping/`) — Phụ trách theo `AGENTS.md`: Nguyễn Vĩnh Hưng.
- **Mục tiêu:** Quản lý danh sách/chuyến mua sắm (`danh_sach_mua`, `chi_tiet_mua`), tiếp nhận nguyên liệu thiếu từ Công thức (`MOD-03`), nhận gợi ý thực phẩm sắp hết từ Kho (`MOD-01`), ghi nhận lượng thực mua (`so_luong_da_mua`) ở chế độ đi mua, và chỉ đồng bộ nhập kho sau khi người dùng xác nhận nhận hàng (`MOD-02-08`).
- **Các chức năng chính:** Tạo/sửa/xóa danh sách mua (`MOD-02-01`), Thêm/sửa/xóa mục mua thủ công (`MOD-02-02`), Nhận lượng thiếu từ công thức (`MOD-02-03`), Nhận gợi ý thực phẩm sắp hết (`MOD-02-04`), Chế độ đi mua & đánh dấu đã mua (`MOD-02-05`), Ghi số lượng thực mua (`MOD-02-06`), Nhập hạn dùng & vị trí (`MOD-02-07`), Hoàn tất & đồng bộ kho (`MOD-02-08`).
- **Các màn hình (7 screens):** `ShoppingScreen`, `ShoppingDetailScreen`, `AddEditShoppingItemScreen`, `ShoppingModeScreen`, `ShoppingSyncScreen`, `LowStockSuggestionsScreen`, `RecipeShortageImportScreen`.
- **Các file code liên quan (24 files + 1 test):**
  - `lib/features/shopping/shopping_module.dart`
  - `lib/features/shopping/data/{shopping_mock_data.dart, shopping_repository.dart}`
  - `lib/features/shopping/data/adapters/{pantry_adapter.dart, recipe_shortage_adapter.dart}`
  - `lib/features/shopping/data/models/{shopping_list.dart, shopping_item.dart, food_shortage_item.dart, low_stock_suggestion.dart}`
  - `lib/features/shopping/domain/{shopping_service.dart, shopping_sync_service.dart}`
  - `lib/features/shopping/presentation/providers/shopping_providers.dart`
  - `lib/features/shopping/presentation/screens/*.dart` (7 files)
  - `lib/features/shopping/presentation/widgets/*.dart` (5 files)
  - `test/features/shopping/shopping_test.dart`
- **Các module phụ thuộc / liên kết:** `MOD-01 Pantry` (`SupabasePantryAdapter`), `MOD-03 Recipe` (`SupabaseRecipeShortageAdapter`), `MOD-05 Auth` *(chưa nối đúng `currentUserIdProvider` — xem `AUTH-BUG-004`)*.
- **Trạng thái triển khai tổng quan:** Giao diện và cấu trúc tầng dịch vụ được thiết kế bài bản theo đúng nghiệp vụ (tách rõ "đã mua" và "đồng bộ nhập kho"), nhưng **quá trình migrate sang Supabase bị đứt gãy nghiêm trọng**, khiến 100% thao tác CRUD & Sync trên Supabase bị crash và bộ test `shopping_test.dart` không biên dịch được.

---

## B. Tổng quan kết quả audit

| Mức độ | Số lượng | Mã lỗi |
|---|---:|---|
| **CRITICAL** | 5 *(+1 liên module)* | `SHP-DATA-001`, `SHP-DATA-002`, `SHP-WF-001`, `SHP-DATA-003`, `SHP-TEST-001` *(liên module: `AUTH-BUG-004`)* |
| **HIGH** | 6 | `SHP-DATA-004`, `SHP-WF-002`, `SHP-BUG-002`, `SHP-BUG-003`, `SHP-WF-003`, `SHP-UI-001` |
| **MEDIUM** | 6 | `SHP-UI-002`, `SHP-UI-003`, `SHP-UI-004`, `SHP-UI-005`, `SHP-BUG-004`, `SHP-BUG-005` |
| **LOW** | 3 | `SHP-UI-006`, `SHP-DATA-005`, `SHP-CODE-001` |
| **Tổng cộng** | **20** *(riêng MOD-02)* | |

- **Đánh giá tổng thể module:** **FAIL**
- **Lý do:** Toàn bộ thao tác CRUD & Sync với dữ liệu thật (Supabase) đều bị crash do lệch tên cột SQL (`SHP-DATA-001`, `SHP-DATA-002`), mất tính nguyên tử & chống nhập trùng (`SHP-WF-001`), tính tồn khả dụng luôn ra `0.0` (`SHP-DATA-003`) và bộ test không biên dịch được (`SHP-TEST-001`).

---

## C. Danh sách lỗi

| ID | Severity | Category | Tên lỗi | File | Dòng | Mô tả ngắn | Workflow hiện tại | Workflow đúng | Hậu quả | Hướng xử lý |
|---|---|---|---|---|---:|---|---|---|---|---|
| `SHP-DATA-001` | CRITICAL | `DATA_INCONSISTENCY` | Lệch toàn bộ tên cột `ShoppingList`/`ShoppingItem` vs bảng SQL Supabase | `shopping_list.dart`; `shopping_item.dart`; `shopping_repository.dart`; `shopping_sync_service.dart` | L99–135; L141–198; L91–106, 330–347, 710–718 | Model `fromMap`/`toMap` vẫn dùng key Firestore cũ (`ma_tai_khoan`, `ten_danh_sach`, `ma_danh_sach`, `so_luong_can_mua`...) không khớp SQL Supabase. | Tạo danh sách ném `FormatException`; thêm mục/sync lỗi cột không tồn tại trên Postgres. | Đồng bộ mapping 100% với cột SQL + migration bổ sung cột nghiệp vụ còn thiếu. | **100% CRUD & Sync của user thật bị crash.** | Tạo `supabase/mod02_shopping.sql` + chuẩn hóa mapper `fromRow`/`toRow`. |
| `SHP-DATA-002` | CRITICAL | `DATA_INCONSISTENCY` | `importBatches()` ghi tên danh sách mua làm `ten_thuc_pham`, `don_vi = ''`, vi phạm `CHECK` `bien_dong_kho` | `lib/features/shopping/data/adapters/pantry_adapter.dart` | 90–108, 353–393 | Ghi `b.shoppingListName` vào `lo_thuc_pham.ten_thuc_pham`, `don_vi: ''`, `loai_bien_dong: 'IN'` (vi phạm `CHECK ('IMPORT')`) và 2 cột không tồn tại (`ma_lo`, `ma_chi_tiet_mua`). | Sync chèn lô rác sai tên vào `lo_thuc_pham` rồi crash ở bước ghi `bien_dong_kho`. | Truyền đúng `foodName`, `unitName`, `locationName`; ghi `'IMPORT'` đúng schema; upsert `thuc_pham_global`. | Hỏng dữ liệu kho MOD-01 và thất bại toàn bộ luồng nhập kho. | Bổ sung trường vào `NewPantryBatchPayload` và sửa payload insert. |
| `SHP-WF-001` | CRITICAL | `WORKFLOW_ERROR` | `completeAndSyncAtomic` không nguyên tử (Non-Atomic), không chống nhập trùng khi lỗi/double-tap | `lib/features/shopping/domain/shopping_sync_service.dart` | 118–315 | Chạy 4 nhóm REST request tuần tự không có transaction hay `SELECT ... FOR UPDATE`. | Lỗi ở bước ghi `bien_dong_kho` hoặc cập nhật `da_dong_bo_kho` không rollback lô đã tạo; retry/double-tap tạo lô trùng. | Thực thi toàn bộ trong 1 PostgreSQL RPC (`sync_shopping_to_pantry`) có khóa `FOR UPDATE`. | Trùng lặp lô thực phẩm trong kho, vi phạm idempotency (TC-07). | Viết PL/pgSQL RPC transaction `sync_shopping_to_pantry`. |
| `SHP-DATA-003` | CRITICAL | `DATA_INCONSISTENCY` | `getUsableStockForFood()` luôn trả về `0.0` | `lib/features/shopping/data/adapters/pantry_adapter.dart` | 298–350 | Lọc `bien_dong_kho` theo cột `ma_lo` (không tồn tại trong bảng & không được MOD-01/04 ghi). | Mọi thực phẩm đều bị tính tồn khả dụng = `0.0`. | Tính tổng `so_luong` từ các lô còn hạn trên `lo_thuc_pham` (đồng nhất MOD-01/04) hoặc đồng bộ cột `ma_lo`. | Gợi ý sắp hết & thiếu từ công thức luôn báo thiếu 100%. | Tính tồn khả dụng trực tiếp từ `lo_thuc_pham` còn hạn (hoặc đồng bộ `ma_lo`). |
| `SHP-TEST-001` | CRITICAL | `BUG` | `shopping_test.dart` không biên dịch được & không test thật `completeAndSyncAtomic` | `test/features/shopping/shopping_test.dart` | 80–93, 638–663 | `MockPantrySyncWriter` còn override `importBatchesInTransaction` cũ; thiếu `importBatches`. | `flutter test` báo lỗi biên dịch, fail nguyên suite MOD-02. | Implement `importBatches` và viết test thật cho `completeAndSyncAtomic`. | Không chạy được regression test cho MOD-02. | Cập nhật `MockPantrySyncWriter` và bổ sung test sync thực chất. |
| `AUTH-BUG-004` *(Liên module)* | CRITICAL | `DATA_INCONSISTENCY` | `ShoppingScreen` không dùng `currentUserIdProvider` từ MOD-05 Auth | `lib/features/shopping/presentation/screens/shopping_screen.dart`; `shopping_sync_service.dart` | 35–42; 123 | Hardcode fallback `'test_user_id'` lệch với `'mock_user_nguyen_van_dinh'`; không react khi đổi tài khoản/Local Mode. | Đổi tên list mock bị `ShoppingPermissionException`; bấm Sync ở Local Mode nhảy nhầm sang Supabase thật và crash UUID. | Dùng `widget.userId ?? ref.watch(currentUserIdProvider)` từ `auth_providers.dart`. | Crash chế độ Local Mode & lệch dữ liệu với Dashboard. | Nối trực tiếp `currentUserIdProvider` từ `auth_providers.dart`. |
| `SHP-DATA-004` | HIGH | `BUG` | Quy đổi đơn vị khi gộp mục mua (`g` → `kg`) sai gấp 1000 lần | `lib/features/shopping/data/adapters/pantry_adapter.dart`; `shopping_service.dart` | 213–229; 120–151 | Bảng `don_vi` thiếu cột `he_so_quy_doi`, code fallback `1.0` cho mọi đơn vị. | Đã có `1 kg` + thêm `500 g` → gộp thành `501 kg`. | `g = 0.001` (hoặc `kg = 1000`, `g = 1`) → tổng `1.5 kg`. | Sai lệch số lượng cần mua gấp 1000 lần. | Thêm cột `he_so_quy_doi` + bảng fallback chuẩn trong `getUnits()`. |
| `SHP-WF-002` | HIGH | `WORKFLOW_ERROR` | Mâu thuẫn UI Preview vs Backend Sync khi có mục đã mua thiếu HSD/vị trí | `shopping_sync_screen.dart`; `shopping_sync_service.dart` | 216–218, 314–326; 208–260 | UI hứa "Chỉ mục đủ thông tin mới nhập kho" và bật nút Sync, nhưng backend lọc tất cả mục `isBought` rồi ném lỗi ở mục thiếu HSD. | User bấm nút Xác nhận xong bị lỗi chặn toàn bộ thay vì nhập các mục hợp lệ. | Đồng nhất điều kiện lọc `isReadyForSync` giữa Preview, UI và Backend. | Trải nghiệm mâu thuẫn, không thể nhập kho từng phần. | Lọc `it.isReadyForSync` trong `completeAndSyncAtomic` (hoặc khóa nút khi còn mục thiếu). |
| `SHP-BUG-002` | HIGH | `BUG` | Lỗi tạo `foodId` trong `AddEditShoppingItemScreen` gộp nhầm thực phẩm cùng chữ cái đầu | `lib/features/shopping/presentation/screens/add_edit_shopping_item_screen.dart` | 169–174, 308–309 | `onChanged` gán `_selectedFoodId = 'food_t'` ngay ký tự đầu tiên rồi không bao giờ cập nhật lại. | Gõ `"Thịt bò"` và `"Trứng gà"` đều ra `'food_t'` → bị gộp thành 1 mục! | Reset `_selectedFoodId = null` khi gõ sửa tên; chỉ sinh ID đầy đủ trong `_handleSubmit()`. | Gộp sai 2 thực phẩm hoàn toàn khác nhau. | Chuyển logic sinh `foodId` fallback vào `_handleSubmit()`. |
| `SHP-BUG-003` | HIGH | `BUG` | Chế độ Mock/Local dùng `Stream.value(...)` nên UI đóng băng không cập nhật | `lib/features/shopping/data/shopping_repository.dart` | 167–173, 406–408 | `watchShoppingLists`/`watchItems` phát 1 lần rồi đóng stream. | Tạo danh sách, thêm mục, tick đã mua ở Local Mode nhưng UI đứng yên. | Dùng `StreamController.broadcast()` phát snapshot mới sau mỗi mutation. | Local Mode không thể sử dụng thực tế. | Bổ sung broadcast stream cho in-memory store. |
| `SHP-WF-003` | HIGH | `WORKFLOW_MISSING` | Sync ở chế độ Mock bỏ qua validation và không ghi vào MOD-01 Pantry | `lib/features/shopping/domain/shopping_sync_service.dart` | 123–172 | Nhánh mock chỉ đánh dấu `isSynced = true`, không kiểm tra HSD/vị trí và không gọi `PantryRepository`. | Báo "Nhập kho thành công" nhưng mở tab Kho không thấy lô nào mới. | Validate đủ HSD/vị trí và gọi `PantryRepository.addFoodBatch()` ở chế độ Mock. | Đứt gãy liên kết MOD-02 → MOD-01 khi demo Local Mode. | Kết nối nhánh mock với `PantryRepository` in-memory. |
| `SHP-UI-001` | HIGH | `UI_UX_ISSUE` | Nuốt lỗi không hiện SnackBar ở `ShoppingScreen` & thiếu `try/catch` khi tick/xóa mục | `shopping_screen.dart`; `shopping_detail_screen.dart`; `shopping_mode_screen.dart` | 302–422; 260–432; 175–417 | Lỗi tạo/sửa/xóa list bị nuốt im lặng; `toggleItemBought`/`removeItem` không `try/catch`. | Bấm nút lỗi không có phản hồi hoặc phát sinh Unhandled Future Exception. | Bắt lỗi thống nhất và hiện SnackBar tiếng Việt rõ ràng. | Người dùng không biết vì sao thao tác thất bại. | Bọc `try/catch` / `ref.listen` hiển thị SnackBar lỗi. |
| `SHP-UI-002` | MEDIUM | `UI_UX_ISSUE` | "Thiếu từ công thức" bắt gõ tay mã UUID công thức (`rec_beef_pho`) | `recipe_shortage_import_screen.dart`; `recipe_shortage_adapter.dart` | 39–40, 122–134; 111–125 | Không có Dropdown chọn món ăn; `getRecipesWithShortages()` đã viết sẵn nhưng không gọi và thiếu lọc quyền `ma_tac_gia`. | User không thể biết UUID công thức để gõ tay. | Tải danh sách công thức hợp lệ (SYSTEM + của user) vào Dropdown chọn theo tên món. | Chức năng MOD-02-03 gần như không dùng được trên thực tế. | Nối Dropdown với `getRecipesWithShortages(userId)` có lọc quyền. |
| `SHP-UI-003` | MEDIUM | `UI_UX_ISSUE` | Danh sách `COMPLETED` vẫn hiện đầy đủ nút thêm mục & "Đi mua ngay" | `lib/features/shopping/presentation/screens/shopping_detail_screen.dart` | 72–102, 155–193, 315–396 | Không kiểm tra `parentList.isCompleted` trên UI. | User nhập xong form mới bị backend từ chối. | Ẩn nút sửa/thêm/đi mua và hiện banner "Đã hoàn tất (Chỉ xem)". | Gây phiền toái và hiểu nhầm trạng thái danh sách. | Guard UI theo `parentList?.isCompleted`. |
| `SHP-UI-004` | MEDIUM | `IMPLEMENTATION_INCOMPLETE` | `onActualQuantityChanged` trên `SyncItemEditorCard` là dead prop | `sync_item_editor_card.dart`; `shopping_sync_screen.dart` | 15, 22, 76–82; 288–301 | Chỉ hiện text tĩnh, không có nút/ô chỉnh số lượng thực mua trên màn hình Nhập kho. | Muốn sửa số lượng thực mua phải quay lại màn hình trước. | Thêm stepper `-`/`+` hoặc ô nhập số lượng gọi callback. | Thiếu tiện ích xác nhận số lượng thực nhận ngay trước khi nhập kho. | Bổ sung control chỉnh số lượng trên `SyncItemEditorCard`. |
| `SHP-UI-005` | MEDIUM | `VALIDATION_MISSING` | Thiếu chống double-tap, báo thành công "0 mục" khi lỗi, không xóa được ghi chú cũ | `add_edit_shopping_item_screen.dart`; `low_stock_suggestions_screen.dart`; `recipe_shortage_import_screen.dart` | 214–363; 302–323; 396–417 | Không có `_isSubmitting`; lỗi import vẫn pop báo "Đã thêm 0..."; `copyWith` thiếu `clearNote: true`; `units.first` có thể crash. | Double-tap gửi trùng request; xóa ghi chú không lưu; báo thành công giả. | Thêm `_isSubmitting`, kiểm tra lỗi trước khi pop, truyền `clearNote`, guard `units.isEmpty`. | Trải nghiệm thiếu ổn định và sai lệch thông báo. | Chuẩn hóa form submission và xử lý lỗi cho cả 3 màn hình. |
| `SHP-BUG-004` | MEDIUM | `DESIGN_ISSUE` | `ShoppingModeScreen` & `ShoppingSyncScreen` gọi thẳng Repository bỏ qua `ShoppingService` | `shopping_mode_screen.dart`; `shopping_sync_screen.dart` | 184–192, 406–416; 257–300 | Bỏ qua lớp validation domain `ShoppingService.updateItemActualDetails()`. | Không kiểm tra tập trung HSD quá khứ/vị trí ở tầng Service. | Đi qua `ShoppingService` cho mọi thao tác cập nhật chi tiết mua. | Vi phạm kiến trúc phân lớp và giảm an toàn validation. | Gọi `shoppingServiceProvider` thay vì gọi trực tiếp repo. |
| `SHP-BUG-005` | MEDIUM | `BUG` | Memory leak `TextEditingController` trong Dialog và BottomSheet | `shopping_screen.dart`; `shopping_mode_screen.dart` | 247–248, 335; 249 | Tạo controller cục bộ không gọi `.dispose()`. | Rò rỉ bộ nhớ nhẹ mỗi lần đóng dialog/sheet. | Tách thành `StatefulWidget` con có `dispose()`. | Tích lũy leak khi dùng lâu. | Refactor nội dung dialog/sheet thành `StatefulWidget`. |
| `SHP-UI-006` | LOW | `UI_UX_ISSUE` | Dialog xác nhận Sync vẫn ghi "Firestore Transaction" | `lib/features/shopping/presentation/screens/shopping_sync_screen.dart` | 376 | Text cũ không khớp backend Supabase hiện tại. | Gây nhầm lẫn kỹ thuật cho người review/kiểm thử. | Đổi thành "giao dịch nguyên tử (Database Transaction)". | Ảnh hưởng nhỏ đến tính nhất quán văn bản. | Cập nhật chuỗi thông báo. |
| `SHP-DATA-005` | LOW | `DATA_INCONSISTENCY` | `ShoppingMockData` thiếu `locationId` & dùng đơn vị lệch fallback | `lib/features/shopping/data/shopping_mock_data.dart` | 46, 54, 67, 121 | `item_1_1` thiếu `locationId`; mã đơn vị `'hu'`, `'qua'` không có trong fallback `getUnits()`. | Mục mẫu đã mua không sẵn sàng sync ngay. | Bổ sung `locationId` và đồng bộ danh sách đơn vị chuẩn. | Bất tiện khi test nhanh Local Mode. | Chuẩn hóa dữ liệu trong `ShoppingMockData`. |
| `SHP-CODE-001` | LOW | `DESIGN_ISSUE` | Dead code `ShoppingModeController` không được sử dụng | `lib/features/shopping/presentation/providers/shopping_providers.dart` | 170–263 | Khai báo provider nhưng `ShoppingModeScreen` tự dùng `setState`. | Dư thừa mã nguồn cần bảo trì. | Xóa hoặc chuyển `ShoppingModeScreen` sang dùng controller. | Tăng độ nhiễu codebase. | Dọn dẹp dead code. |

---

## D. Phân tích chi tiết các lỗi trọng tâm

### `SHP-DATA-001` — Lệch hoàn toàn schema cột SQL Supabase vs `ShoppingList`/`ShoppingItem`
- **Severity:** `CRITICAL` | **Category:** `DATA_INCONSISTENCY`
- **File:** `lib/features/shopping/data/models/shopping_list.dart` (L99–135), `shopping_item.dart` (L141–198), `shopping_repository.dart` (L91–106, 330–347, 710–718), `shopping_sync_service.dart` (L270–305).
- **Nguyên nhân:** Migrate sang Supabase chỉ sửa câu query `danh_sach_mua` một phần mà giữ nguyên key Firestore cũ trong `fromMap`/`toMap` và thiếu cột `da_dong_bo_kho`, `han_su_dung`, `ma_vi_tri`, `ngay_hoan_tat` trong bảng SQL.
- **Tác động:** Mọi thao tác tạo danh sách, thêm mục, đồng bộ của tài khoản thật đều crash ngay lập tức.

### `SHP-DATA-002` — `SupabasePantryAdapter.importBatches()` ghi sai dữ liệu vào `lo_thuc_pham` & vi phạm `CHECK` `bien_dong_kho`
- **Severity:** `CRITICAL` | **Category:** `DATA_INCONSISTENCY`
- **File:** `lib/features/shopping/data/adapters/pantry_adapter.dart` (`NewPantryBatchPayload` L90–108, `importBatches` L353–393).
- **Workflow hiện tại:** Ghi `b.shoppingListName` (tên chuyến đi chợ) vào `lo_thuc_pham.ten_thuc_pham`, ghi `''` vào `don_vi`, ghi `'IN'` vào `bien_dong_kho.loai_bien_dong` (vi phạm `CHECK` `'IMPORT'`), và gửi 2 cột không tồn tại (`ma_lo`, `ma_chi_tiet_mua`).
- **Tác động:** Hỏng tên thực phẩm/đơn vị hiển thị ở MOD-01 và crash giao dịch nhập kho.

### `SHP-WF-001` — `completeAndSyncAtomic` mất tính nguyên tử & chống lặp
- **Severity:** `CRITICAL` | **Category:** `WORKFLOW_ERROR`
- **File:** `lib/features/shopping/domain/shopping_sync_service.dart` (L118–315).
- **Tác động:** Không có transaction/lock `FOR UPDATE` nên lỗi giữa chừng để lại lô rác không rollback được; bấm lặp hoặc đồng bộ từ 2 thiết bị tạo nhân đôi lô trong kho.

---

## E. Workflow hiện tại của module (truy vết từ code)

1. **Lập danh sách & thêm mục:** `ShoppingScreen` → `ShoppingListController.createList` → `ShoppingRepository.createShoppingList` (lỗi `SHP-DATA-001` trên Supabase) → `ShoppingDetailScreen` → `AddEditShoppingItemScreen` (lỗi `SHP-BUG-002` gộp nhầm tên) → `ShoppingService.addItemManual` (không tự nhập kho ✅).
2. **Chế độ đi mua:** `ShoppingModeScreen` → tick `isBought` & nhập `actualQuantity` (chưa nhập kho ✅) → ghi trực tiếp qua `ShoppingRepository` (bỏ qua `ShoppingService`, thiếu `try/catch`).
3. **Xác nhận nhận hàng & Đồng bộ kho:** `ShoppingSyncScreen` → `previewSync()` → bấm "Xác nhận Nhập kho" → `ShoppingSyncService.completeAndSyncAtomic()` → chạy tuần tự không transaction (lỗi `SHP-WF-001`, `SHP-WF-002`, `SHP-DATA-002`, `SHP-WF-003`).

---

## F. Workflow đúng đề xuất

1. Dùng `currentUserIdProvider` từ `auth_providers.dart`.
2. Đánh dấu đã mua & nhập lượng thực mua + HSD + vị trí qua `ShoppingService` (vẫn chưa nhập kho).
3. Tại `ShoppingSyncScreen`, nhấn "Xác nhận Nhập kho" gọi 1 PostgreSQL RPC `sync_shopping_to_pantry`: khóa `FOR UPDATE` các dòng `chi_tiet_mua` thỏa `da_mua = true AND da_dong_bo_kho = false AND so_luong_da_mua > 0 AND han_su_dung IS NOT NULL` → tạo lô `lo_thuc_pham` với đúng `ten_thuc_pham`/`don_vi`/`vi_tri` → ghi `bien_dong_kho` (`IMPORT`, có `ma_lo`) → cập nhật `da_dong_bo_kho = true` & trạng thái `danh_sach_mua` → COMMIT nguyên tử.

---

## G. Những chức năng chưa triển khai hoặc chưa hoàn thiện

| Chức năng | Trạng thái | File liên quan | Mức độ | Giải thích |
|---|---|---|---|---|
| Giao dịch nguyên tử đồng bộ kho (Supabase RPC) | `IMPLEMENTATION_INCOMPLETE` | `shopping_sync_service.dart` | CRITICAL | Đang chạy REST tuần tự không có transaction. |
| Chọn công thức trực quan khi nhập thiếu (MOD-02-03) | `IMPLEMENTATION_INCOMPLETE` | `recipe_shortage_import_screen.dart` | MEDIUM | Đang bắt user gõ tay mã UUID công thức. |
| Chỉnh số lượng thực mua trên `ShoppingSyncScreen` | `IMPLEMENTATION_INCOMPLETE` | `sync_item_editor_card.dart` | MEDIUM | Callback `onActualQuantityChanged` chưa gắn input. |
| Đồng bộ kho ở chế độ Local/Mock | `IMPLEMENTATION_INCOMPLETE` | `shopping_sync_service.dart` | HIGH | Không đẩy lô sang MOD-01 in-memory. |

---

## H. Những rủi ro tiềm ẩn

1. **Tạo lô rác không rollback được** khi sync lỗi ở bước ghi `bien_dong_kho`.
2. **Mua dư thừa gấp 1000 lần** do thiếu hệ số quy đổi `he_so_quy_doi` ở bảng `don_vi` (`SHP-DATA-004`).
3. **Đứt gãy demo cả 2 chế độ** (Supabase crash schema, Local Mode crash `test_user_id` & đơ UI).

---

## I. Checklist kiểm thử đề xuất

| Test ID | Test case | Input | Expected result | Priority |
|---|---|---|---|---|
| `TC-SHP-01` | CRUD danh sách & mục mua trên Supabase thật | Tạo list, thêm 2 mục, sửa, xóa | Lưu và đọc lại 100% không `FormatException` hay lỗi cột SQL | P0 |
| `TC-SHP-02` | Sync chỉ nhập lượng thực mua, đúng tên & đơn vị | Dự kiến 300g, thực mua 200g Thịt bò | `lo_thuc_pham` có `ten_thuc_pham='Thịt bò'`, `so_luong=200`, `don_vi='g'`; `bien_dong_kho` ghi `'IMPORT'` | P0 |
| `TC-SHP-03` | Idempotency khi bấm Sync 2 lần / song song | Gọi `completeAndSyncAtomic` 2 lần đồng thời | Chỉ tạo đúng 1 lô và 1 dòng `IMPORT` cho mỗi mục hợp lệ | P0 |
| `TC-SHP-04` | Gộp mục khác đơn vị (`kg` + `g`) | Đã có `1 kg`, thêm `500 g` cùng thực phẩm | Tổng cần mua = `1.5 kg` (không phải `501 kg`) | P1 |
| `TC-SHP-05` | Thêm tay 2 món cùng chữ cái đầu | Thêm `"Thịt bò"`, rồi thêm `"Trứng gà"` | Sinh 2 `foodId` riêng biệt, hiển thị 2 dòng tách biệt | P1 |
| `TC-SHP-06` | Tính tồn khả dụng cho Gợi ý sắp hết & Thiếu công thức | Kho có 1 lô còn hạn 200g, 1 lô quá hạn 500g | `getUsableStockForFood` trả đúng `200.0` | P0 |

---

## J. Kết luận module

- **Đã hoạt động đúng:** Tách biệt rõ nghiệp vụ giữa thêm mục / đánh dấu đã mua (không nhập kho) và bước xác nhận nhận hàng (`ShoppingSyncScreen`), sử dụng `actualQuantity` thay vì `plannedQuantity` trong logic domain.
- **Cần sửa ngay:** Toàn bộ 5 lỗi CRITICAL (`SHP-DATA-001..003`, `SHP-WF-001`, `SHP-TEST-001`) + `AUTH-BUG-004`.
- **Điều kiện đạt PASS:** Hoàn tất SQL migration + RPC `sync_shopping_to_pantry`, sửa mapping/adapter, sửa `shopping_test.dart` biên dịch & pass 100% cùng bộ test thực tế.
