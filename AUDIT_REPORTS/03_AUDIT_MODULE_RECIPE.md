# BÁO CÁO AUDIT MODULE 3: MOD-03 — RECIPE (CÔNG THỨC NẤU ĂN)

---

## A. Thông tin module

- **Tên module (tài liệu & code):** `MOD-03: Công thức Nấu ăn` (`lib/features/recipe/`) — Phụ trách theo `AGENTS.md`: Nguyễn Khang Hy.
- **Mục tiêu:** Quản lý thư viện công thức mẫu và công thức cá nhân (`cong_thuc`, `nguyen_lieu_cong_thuc`), lưu công thức yêu thích (`cong_thuc_da_luu`), quy đổi định lượng theo khẩu phần (`so_luong * servings / khau_phan`), so khớp nguyên liệu với kho (`MOD-03-06`, `MOD-03-07`), đẩy lượng thiếu sang Mua sắm (`MOD-03-08`) và đưa món vào Kế hoạch bữa ăn (`MOD-03-09`).
- **Các màn hình:** `RecipeListScreen`, `RecipeDetailScreen`, `RecipeEditorScreen`, cùng các widget `IngredientScalingView`, `RecipeCard`, `RecipeFilterSheet`.
- **Các file code liên quan (14 files + 1 test):**
  - `lib/features/recipe/recipe_module.dart`
  - `lib/features/recipe/data/{recipe_mock_data.dart, recipe_repository.dart}`
  - `lib/features/recipe/data/models/{recipe.dart, recipe_ingredient.dart}`
  - `lib/features/recipe/domain/recipe_service.dart`
  - `lib/features/recipe/presentation/providers/{recipe_list_provider.dart, recipe_detail_provider.dart}`
  - `lib/features/recipe/presentation/screens/{recipe_list_screen.dart, recipe_detail_screen.dart, recipe_editor_screen.dart}`
  - `lib/features/recipe/presentation/widgets/{ingredient_scaling_view.dart, recipe_card.dart, recipe_filter_sheet.dart}`
  - `test/features/recipe/recipe_test.dart`
- **Các module liên kết:** `MOD-01 Pantry` *(chưa nối)*, `MOD-02 Shopping` *(chưa nối từ phía MOD-03)*, `MOD-04 Meal Plan` *(chưa nối từ phía MOD-03; MOD-04 đọc `cong_thuc`/`nguyen_lieu_cong_thuc`)*, `MOD-05 Auth` *(chưa nối `currentUserIdProvider` — xem `AUTH-BUG-004`)*.
- **Xác nhận an toàn tồn kho:** Xem chi tiết hoặc lưu/bỏ lưu công thức **KHÔNG** trừ kho (`lo_thuc_pham` / `bien_dong_kho`). ✅
- **Trạng thái triển khai tổng quan:** Hoàn thiện phần CRUD cơ bản và quy đổi khẩu phần trên UI/Mock, nhưng **chưa triển khai toàn bộ 4 chức năng tích hợp liên phân hệ (`MOD-03-06` đến `MOD-03-09`)**, có lỗ hổng vượt quyền sửa/xóa công thức `SYSTEM`, sinh `foodId` giả gãy khớp kho và mất dữ liệu `description`/`visibility` khi lưu Supabase.

---

## B. Tổng quan kết quả audit

| Mức độ | Số lượng | Mã lỗi |
|---|---:|---|
| **CRITICAL** | 3 *(+1 liên module)* | `RCP-SEC-001`, `RCP-DATA-003`, `RCP-FEAT-001` *(liên module: `AUTH-BUG-004`)* |
| **HIGH** | 8 | `RCP-DATA-001`, `RCP-DATA-002`, `RCP-DATA-004`, `RCP-DATA-005`, `RCP-FEAT-002`, `RCP-FEAT-003`, `RCP-BUG-001`, `RCP-BUG-002` |
| **MEDIUM** | 6 | `RCP-DATA-006`, `RCP-WF-001`, `RCP-UI-001`, `RCP-UI-002`, `RCP-UI-003`, `RCP-UI-004` |
| **LOW** | 2 | `RCP-TEST-001`, `RCP-CODE-001` |
| **Tổng cộng** | **19** *(riêng MOD-03)* | |

- **Đánh giá tổng thể module:** **FAIL**
- **Lý do:** Còn thiếu hoàn toàn các chức năng liên kết cốt lõi (`MOD-03-06/07/08/09`), sinh `foodId` giả làm đứt gãy hoàn toàn với Kho & Kế hoạch (`RCP-DATA-003`), có lỗ hổng vượt quyền sửa/xóa công thức mẫu (`RCP-SEC-001`) và tách rời `currentUserIdProvider` (`AUTH-BUG-004`).

---

## C. Danh sách lỗi

| ID | Severity | Category | Tên lỗi | File | Dòng | Mô tả ngắn | Workflow hiện tại | Workflow đúng | Hậu quả | Hướng xử lý |
|---|---|---|---|---|---:|---|---|---|---|---|
| `RCP-SEC-001` | CRITICAL | `SECURITY_ISSUE` | Vượt qua kiểm tra quyền sở hữu khi sửa/xóa công thức `SYSTEM` hoặc của user khác | `recipe_repository.dart`; `recipe_editor_screen.dart` | 429–507; 78–114, 351–363 | Mutate `_memoryRecipes` trước khi check `isAuthor`; mock/non-UUID return sớm bỏ qua check quyền; dropdown cho phép chọn `SYSTEM`. | Có thể sửa/xóa công thức `SYSTEM` ở Local Mode; làm bẩn cache công thức user khác; query DB thiếu `.eq('ma_tac_gia', userId)`. | Kiểm tra `isAuthor` & chặn sửa `SYSTEM` trước mọi mutation; thêm `.eq('ma_tac_gia', userId)` + RLS. | Vi phạm quyền sở hữu dữ liệu và hỏng công thức mẫu. | Đưa check quyền lên đầu hàm cho cả 2 nhánh; ẩn `SYSTEM` ở dropdown. |
| `RCP-DATA-003` | CRITICAL | `DATA_INCONSISTENCY` | Sinh `foodId`/`unitId` giả từ text tự do, không chọn từ danh mục chuẩn, không check nhóm đơn vị | `recipe_editor_screen.dart`; `recipe_mock_data.dart` | 204–219, 401–425; 77–214 | Tự tạo `foodId = 'food_thịt_bò'`, `unitId = 'unit_quả'`; không chọn từ `thuc_pham_global`/`don_vi`; cho phép trùng `foodId`. | Công thức user tự tạo không bao giờ khớp `thuc_pham_id` với kho. | Selector từ `thuc_pham_global` & `don_vi` lọc theo `nhom_do_luong`, chặn trùng nguyên liệu. | MOD-04 báo thiếu hàng 100% và MOD-02 tính sai thiếu nguyên liệu. | Dùng picker danh mục chuẩn & kiểm tra tương thích `nhom_do_luong`. |
| `RCP-FEAT-001` | CRITICAL | `NOT_IMPLEMENTED` | Chưa triển khai "Hôm nay nấu gì" (`MOD-03-06`) & So khớp tồn kho (`MOD-03-07`) | Toàn bộ `lib/features/recipe/` | — | Không có bất kỳ code/UI nào đọc `lo_thuc_pham` hay tính lượng đủ/thiếu. | Chỉ xem danh sách công thức tĩnh, không biết đủ/thiếu nguyên liệu gì. | Đọc tồn khả dụng theo `userId`, so khớp sau quy đổi đơn vị, hiển thị badge Đủ/Thiếu và gợi ý món. | Thiếu nghiệp vụ cốt lõi liên kết Công thức ↔ Kho. | Triển khai `RecipeStockMatcher` đọc tồn khả dụng từ MOD-01 + UI badge/tab. |
| `AUTH-BUG-004` *(Liên module)* | CRITICAL | `DATA_INCONSISTENCY` | Định nghĩa `currentUserIdProvider` riêng, bỏ qua `authStateProvider` & `isLocalModeProvider` | `lib/features/recipe/presentation/providers/recipe_list_provider.dart` | 20–27 | Đọc đồng bộ `FirebaseAuth.instance.currentUser?.uid ?? 'guest_user'` 1 lần duy nhất. | Đổi tài khoản hoặc bật Local Mode thì MOD-03 không đổi UID. | Dùng chung `currentUserIdProvider` từ `auth_providers.dart`. | Ghi/đọc nhầm công thức sang UID cũ hoặc lệch Guest UID. | Xóa provider cục bộ, import từ `auth_providers.dart`. |
| `RCP-DATA-001` | HIGH | `WORKFLOW_MISSING` | Sửa/xóa công thức không kiểm tra tham chiếu bữa ăn (vi phạm BR-10) | `recipe_repository.dart`; `recipe_service.dart` | 429–507; 163–185 | Ghi đè trực tiếp hoặc xóa hẳn công thức dù `meal_items` của bữa `COMPLETED`/`PLANNED` đang trỏ tới. | Thay đổi hồi tố định lượng bữa đã hoàn thành; gây orphan reference khi xóa. | Kiểm tra tham chiếu `meal_items`: chặn xóa (hoặc soft-delete) và versioning/snapshot khi đã dùng. | Sai lệch lịch sử bữa ăn so với sổ cái `bien_dong_kho`. | Thêm check `meal_items` trước xóa và cơ chế soft-delete/versioning. |
| `RCP-DATA-002` | HIGH | `BUG` | Làm tròn `khau_phan` sang `INTEGER` làm sai tỷ lệ quy đổi nguyên liệu | `recipe_repository.dart`; `recipe_editor_screen.dart` | 72; 309–315 | UI cho nhập `1.5` khẩu phần nhưng `recipeToRow` gọi `.round()` thành `2`. | Quy đổi `so_luong * servings / khau_phan` bị lệch tới 33%. | Lưu `khau_phan` kiểu `NUMERIC(12,3)` (khớp `schema.sql`) và bỏ `.round()`. | Sai lệch định lượng nấu ăn và tính lượng thiếu. | Đổi kiểu cột DB sang `NUMERIC(12,3)` và bỏ `.round()`. |
| `RCP-DATA-004` | HIGH | `DESIGN_ISSUE` | Thiếu file SQL RLS/Realtime cho MOD-03 & lệch tên subcollection trong `firestore.rules` | `firestore.rules`; `recipe_repository.dart` | 64–74; 31–37 | `firestore.rules` ghi `nguyen_lieu` thay vì `nguyen_lieu_cong_thuc`; thiếu `supabase/mod03_recipe.sql` bật Realtime & CHECK constraints. | Stream realtime có thể không hoạt động; không có constraint DB chặn `khau_phan <= 0`. | Bổ sung `supabase/mod03_recipe.sql` (Realtime + CHECK + UNIQUE + RLS). | Thiếu lớp bảo vệ toàn vẹn ở tầng DB. | Tạo migration SQL chuẩn cho 3 bảng MOD-03. |
| `RCP-DATA-005` | HIGH | `BUG` | Ghi đè `mo_ta` bằng `instructions` làm mất `description` & hiển thị trùng 2 lần | `recipe_repository.dart`; `recipe_detail_screen.dart` | 70, 101–102; 274–322 | Bảng `cong_thuc` thiếu cột `cach_lam`; `recipeToRow` ghi `instructions` đè vào `mo_ta`. | Mất mô tả ngắn người dùng nhập; `RecipeDetailScreen` hiện lặp nguyên văn cách làm 2 lần. | Thêm cột `cach_lam` riêng biệt với `mo_ta`. | Mất dữ liệu nhập liệu và lỗi hiển thị. | Bổ sung cột `cach_lam` trên DB và tách mapping. |
| `RCP-FEAT-002` | HIGH | `NOT_IMPLEMENTED` | Thiếu nút/luồng "Thêm lượng thiếu vào mua sắm" (`MOD-03-08`) | `lib/features/recipe/presentation/screens/recipe_detail_screen.dart` | Toàn file | Không có nút đẩy nguyên liệu thiếu sang MOD-02 từ màn hình chi tiết công thức. | Người dùng phải tự rời màn hình Công thức sang tab Mua sắm nhập lại. | Thêm CTA đẩy lượng thiếu > 0 sang danh sách mua đích ở MOD-02. | Đứt gãy workflow Công thức → Mua sắm. | Nối CTA trên `RecipeDetailScreen` với `ShoppingService`. |
| `RCP-FEAT-003` | HIGH | `NOT_IMPLEMENTED` | Thiếu nút/luồng "Thêm món vào kế hoạch" (`MOD-03-09`) | `lib/features/recipe/presentation/screens/recipe_detail_screen.dart` | Toàn file | Không có nút đưa công thức + khẩu phần đang chọn vào lịch bữa ăn MOD-04. | Phải sang tab Kế hoạch rồi tìm lại món ăn từ đầu. | Thêm CTA chọn ngày/khung bữa gọi `MealService.addRecipeDish`. | Đứt gãy workflow Công thức → Kế hoạch bữa ăn. | Bổ sung bottom sheet chọn ngày/bữa trên `RecipeDetailScreen`. |
| `RCP-BUG-001` | HIGH | `BUG` | Nuốt toàn bộ Exception (`catch (_)`) & rò rỉ Mock data khi Supabase trả rỗng | `lib/features/recipe/data/recipe_repository.dart` | 187–203, 239–291, 413–556 | Lỗi mạng/DB khi tạo/sửa/xóa bị nuốt rồi fallback vào `static _memoryRecipes`; DB rỗng tự đổ 5 công thức mock cho user thật. | UI báo "Đã tạo công thức mới" giả dù không lưu được lên DB; mất sạch khi mở lại app. | Chỉ dùng in-memory khi `_isMockUser`; rethrow `RecipeException` cho user thật. | Mất dữ liệu người dùng âm thầm và rò rỉ mock. | Tách nhánh mock và nhánh Supabase, bỏ `catch (_)` nuốt lỗi. |
| `RCP-BUG-002` | HIGH | `BUG` | `createRecipe` & `updateRecipe` không nguyên tử (DELETE rồi INSERT vòng lặp) | `lib/features/recipe/data/recipe_repository.dart` | 388–408, 450–468 | `updateRecipe` xóa sạch `nguyen_lieu_cong_thuc` trước rồi lặp insert từng dòng. | Rớt mạng ở dòng nguyên liệu thứ 2 làm mất vĩnh viễn toàn bộ nguyên liệu cũ. | Gói tạo/cập nhật công thức + nguyên liệu trong 1 PostgreSQL RPC transaction. | Nguy cơ hỏng/mất nguyên liệu công thức. | Tạo RPC `upsert_recipe_with_ingredients`. |
| `RCP-DATA-006` | MEDIUM | `DATA_INCONSISTENCY` | Mất trường `visibility`, `COMMUNITY` source và `updatedAt` khi lưu Supabase | `lib/features/recipe/data/recipe_repository.dart` | 66–110, 184 | Không lưu `pham_vi_hien_thi`; ép `COMMUNITY` thành `'USER'`. | Lọc `Cộng đồng` trong `RecipeFilterSheet` luôn trả về rỗng; công thức `PUBLIC` của người khác không hiện. | Bổ sung cột `pham_vi_hien_thi` và mở rộng truy vấn `.or(...)`. | Mất thông tin phân loại & quyền hiển thị công thức. | Cập nhật schema và mapper `recipeToRow`/`recipeFromRow`. |
| `RCP-WF-001` | MEDIUM | `VALIDATION_MISSING` | `RecipeIngredient.calculateScaledQuantity` không từ chối `<= 0` | `lib/features/recipe/data/models/recipe_ingredient.dart` | 60–67 | Âm thầm trả về `baseQuantity` hoặc `0` thay vì ném `ArgumentError`. | Caller gọi trực tiếp model nhận số lượng sai thay vì lỗi. | Ném `ArgumentError` khi `baseServings <= 0` hoặc `targetServings <= 0`. | Giảm an toàn bất biến định lượng. | Thêm guard `ArgumentError` ngay trong model. |
| `RCP-UI-001` | MEDIUM | `BUG` | Lưu đường dẫn file cục bộ lên DB & dùng `Image.file` gây crash trên Flutter Web | `recipe_editor_screen.dart`; `recipe_detail_screen.dart`; `recipe_card.dart` | 127–153; 158–169; 72–80 | Lưu `pickedFile.path` lên cột `hinh_anh`; hiển thị bằng `dart:io` `Image.file`. | Crash trên Flutter Web; ảnh không hiển thị trên thiết bị khác. | Upload bytes lên Supabase Storage và lưu public URL; dùng `Image.network`. | Hỏng ảnh công thức và không chạy được trên Web. | Tích hợp Supabase Storage upload và bỏ `Image.file`. |
| `RCP-UI-002` | MEDIUM | `UI_UX_ISSUE` | Xóa dòng nguyên liệu trong `RecipeEditorScreen` hiển thị sai dữ liệu các dòng còn lại | `lib/features/recipe/presentation/screens/recipe_editor_screen.dart` | 391–435 | Dùng `initialValue` không có `Key` trên danh sách `TextFormField`. | Xóa dòng đầu tiên nhưng UI vẫn giữ chữ dòng đã xóa, biến mất dòng cuối. | Gắn `key: ObjectKey(draft)` hoặc quản lý `TextEditingController`. | Người dùng lưu nhầm nguyên liệu sai sau khi xóa dòng. | Gắn `ObjectKey(draft)` cho mỗi dòng nguyên liệu. |
| `RCP-UI-003` | MEDIUM | `UI_UX_ISSUE` | Nút `X` ô tìm kiếm không xóa text hiển thị & không tìm theo nguyên liệu | `recipe_list_screen.dart`; `recipe_repository.dart` | 98–113; 618, 641 | Không có `TextEditingController`; lọc chỉ kiểm tra `recipe.name`. | Bấm `X` chữ vẫn nằm nguyên trong ô; tìm theo tên nguyên liệu ra rỗng dù placeholder gợi ý. | Dùng `TextEditingController` và tìm cả theo nguyên liệu (hoặc sửa hint). | UX gây khó hiểu. | Chuyển sang `ConsumerStatefulWidget` có controller + sửa logic lọc. |
| `RCP-UI-004` | MEDIUM | `UI_UX_ISSUE` | Chế độ Local/Mock không tự cập nhật UI sau tạo/sửa/xóa/lưu | `recipe_repository.dart`; `recipe_list_screen.dart`; `recipe_editor_screen.dart` | 227, 579; 275–281; 221–234 | Dùng `Stream.value(...)` phát 1 lần rồi đóng. | Bấm tim bookmark hoặc tạo món mới không thấy cập nhật ngay trên Local Mode. | Dùng `StreamController.broadcast()` hoặc invalidate stream providers. | UI đơ ở chế độ Local/Guest. | Dùng broadcast stream cho in-memory store. |
| `RCP-TEST-001` | LOW | `DESIGN_ISSUE` | Bộ test chỉ chạy trên `FakeRecipeRepository`, bỏ sót lỗi của `RecipeRepository` thật | `test/features/recipe/recipe_test.dart` | 12–127 | 9/9 test pass nhưng hoàn toàn không test `RecipeRepository`, `recipeToRow`/`recipeFromRow` hay auth guard thật. | Không phát hiện được `RCP-SEC-001`, `RCP-DATA-002`, `RCP-DATA-005`. | Viết unit test cho `RecipeRepository` và widget test cho `RecipeEditorScreen`. | Che giấu lỗi nghiêm trọng ở lớp data. | Mở rộng test suite cho repository thật. |
| `RCP-CODE-001` | LOW | `DESIGN_ISSUE` | Dead code `RecipeModule.repository` & `seedInitialRecipesIfEmpty` | `recipe_module.dart`; `recipe_repository.dart` | 12; 590–603 | Tạo instance thừa không dùng bởi Riverpod; hàm seed không được gọi. | Dư thừa mã nguồn. | Xóa dead code. | Tăng độ nhiễu bảo trì. | Dọn dẹp `RecipeModule.repository` và hàm seed thừa. |

---

## D. Phân tích chi tiết các lỗi trọng tâm

### `RCP-SEC-001` — Vượt qua kiểm tra quyền sở hữu khi sửa/xóa công thức `SYSTEM`
- **File:** `lib/features/recipe/data/recipe_repository.dart` (`updateRecipe` L429–472, `deleteRecipe` L475–507), `recipe_editor_screen.dart` (L78–114, 351–363).
- **Nguyên nhân:** Thực hiện sửa/xóa `_memoryRecipes` trước khi kiểm tra `existing.isAuthor(userId)`, và đặt early-return cho `_isMockUser(userId) || !_isValidUuid(recipe.id)` khiến toàn bộ 5 công thức mẫu (`recipe_pho_bo`...) bị sửa/xóa tự do.
- **Hướng xử lý:** Đưa kiểm tra quyền sở hữu và chặn sửa/xóa `RecipeSource.system` lên đầu hàm cho cả 2 nhánh; thêm `.eq('ma_tac_gia', userId)` vào query Supabase.

### `RCP-DATA-003` — Tự sinh `foodId`/`unitId` giả từ text tự do
- **File:** `lib/features/recipe/presentation/screens/recipe_editor_screen.dart` (L204–219).
- **Nguyên nhân & Tác động:** Không cho chọn từ `thuc_pham_global` & `don_vi` mà tự ghép `'food_${draft.foodName...}'` (VD: `'food_thịt_bò'`), hoàn toàn không khớp `'food_thit_bo'` trong kho, khiến mọi công thức user tự tạo gãy liên kết với MOD-01, MOD-02 và MOD-04.

### `RCP-FEAT-001` / `RCP-FEAT-002` / `RCP-FEAT-003` — Chưa triển khai chuỗi liên kết Kho ↔ Công thức ↔ Mua sắm ↔ Kế hoạch
- **File:** `lib/features/recipe/presentation/screens/{recipe_list_screen.dart, recipe_detail_screen.dart}`.
- **Tác động:** MOD-03 hiện hoạt động như một sổ tay công thức độc lập, chưa hoàn thành các chức năng tích hợp `MOD-03-06` ("Hôm nay nấu gì"), `MOD-03-07` (so khớp kho), `MOD-03-08` (đẩy lượng thiếu sang mua sắm) và `MOD-03-09` (thêm món vào kế hoạch bữa ăn).

---

## E. Workflow hiện tại & F. Workflow đúng đề xuất

- **Workflow hiện tại:** `RecipeListScreen` (dùng `currentUserIdProvider` riêng) → chọn công thức → `RecipeDetailScreen` (đổi khẩu phần, lưu yêu thích; không thấy tồn kho, không có nút đẩy sang Mua sắm/Kế hoạch) hoặc `RecipeEditorScreen` (nhập text tự do sinh `foodId` giả, lưu không nguyên tử, nuốt lỗi DB).
- **Workflow đúng đề xuất:** Dùng `currentUserIdProvider` từ MOD-05 → chọn nguyên liệu từ `thuc_pham_global` & `don_vi` tương thích → lưu công thức + nguyên liệu trong 1 RPC transaction → tại `RecipeDetailScreen` đối chiếu tồn kho khả dụng (`lo_thuc_pham`), hiển thị Đủ/Thiếu, cho phép 1 chạm đẩy phần thiếu > 0 sang MOD-02 hoặc đưa công thức + khẩu phần sang MOD-04 (không trừ kho).

---

## G. Chức năng chưa triển khai hoặc chưa hoàn thiện

| Chức năng | Trạng thái | File liên quan | Mức độ | Giải thích |
|---|---|---|---|---|
| Hôm nay nấu gì (`MOD-03-06`) | `NOT_IMPLEMENTED` | `recipe_list_screen.dart` | CRITICAL | Chưa có thuật toán xếp hạng món theo tồn kho & HSD. |
| So khớp nguyên liệu với kho (`MOD-03-07`) | `NOT_IMPLEMENTED` | `recipe_detail_screen.dart`, `ingredient_scaling_view.dart` | CRITICAL | Chưa đọc tồn khả dụng và tính lượng thiếu. |
| Thêm lượng thiếu vào mua sắm (`MOD-03-08`) | `NOT_IMPLEMENTED` | `recipe_detail_screen.dart` | HIGH | Chưa nối nút sang MOD-02. |
| Thêm món vào kế hoạch (`MOD-03-09`) | `NOT_IMPLEMENTED` | `recipe_detail_screen.dart` | HIGH | Chưa nối nút sang MOD-04. |
| Upload ảnh công thức lên Cloud | `IMPLEMENTATION_INCOMPLETE` | `recipe_editor_screen.dart` | MEDIUM | Đang lưu path cục bộ, crash Web. |

---

## H. Rủi ro tiềm ẩn & I. Checklist kiểm thử đề xuất

- **Rủi ro:** Vi phạm BR-10 khi sửa/xóa công thức đã dùng trong bữa ăn `COMPLETED`; mất toàn bộ nguyên liệu khi rớt mạng lúc `updateRecipe` không nguyên tử.

| Test ID | Test case | Input | Expected result | Priority |
|---|---|---|---|---|
| `TC-RCP-01` | Chặn sửa/xóa công thức `SYSTEM` & của user khác | Gọi `updateRecipe`/`deleteRecipe` trên `recipe_pho_bo` | Ném `RecipePermissionDeniedException`, không đổi memory/DB | P0 |
| `TC-RCP-02` | Tạo công thức chọn từ danh mục chuẩn | Chọn `food_thit_bo` + `unit_g`, thử chọn sai nhóm `unit_ml` | Chấp nhận `unit_g`, từ chối `unit_ml` khác `nhom_do_luong` | P0 |
| `TC-RCP-03` | Quy đổi khẩu phần thập phân & biên `<= 0` | `baseServings = 1.5` lưu & đọc lại; `targetServings = 0` | Giữ nguyên `1.5` (không tròn thành `2`); `<= 0` ném `ArgumentError` | P1 |
| `TC-RCP-04` | Chặn xóa công thức đang tham chiếu bởi `meal_items` | Xóa công thức có trong bữa `COMPLETED` | Từ chối xóa vật lý (hoặc soft-delete), lịch sử bữa giữ nguyên | P1 |
| `TC-RCP-05` | So khớp kho → Đẩy thiếu sang MOD-02 & Thêm vào MOD-04 | Kho 200g cà rốt, công thức cần 300g | Hiện thiếu 100g; đẩy đúng 100g sang MOD-02; thêm vào MOD-04 không trừ kho | P0 |

---

## J. Kết luận module

- **Đã hoạt động đúng:** Công thức nhân tỷ lệ khẩu phần ở UI, không trừ kho khi xem/lưu công thức, 9/9 unit test trên fake repo pass.
- **Điều kiện đạt PASS:** Khắc phục 3 lỗi CRITICAL (`RCP-SEC-001`, `RCP-DATA-003`, `RCP-FEAT-001`) + `AUTH-BUG-004`, bổ sung `MOD-03-06..09`, tách cột `cach_lam`, bọc transaction RPC và ngăn vi phạm BR-10.
