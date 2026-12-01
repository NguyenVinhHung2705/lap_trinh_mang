# BÁO CÁO AUDIT MODULE 5: MOD-05 — AUTH (TÀI KHOẢN, XÁC THỰC) & CROSS-CUTTING SHELL/DASHBOARD

---

## A. Thông tin module

- **Tên module (tài liệu & code):** `MOD-05: Tài khoản và Xác thực` (`lib/features/auth/`) — Phụ trách theo `AGENTS.md`: Bùi Thị Quỳnh Như.
- **Phạm vi kiểm toán mở rộng (Cross-Cutting):** `lib/main.dart`, `lib/features/home/presentation/screens/home_dashboard_screen.dart`, `firestore.rules`, `pubspec.yaml`.
- **Mục tiêu:** Cung cấp luồng Đăng ký (`MOD-05-01/02`), Xác thực email (`MOD-05-03`), Đăng nhập & duy trì phiên (`MOD-05-04`), Đổi & khôi phục mật khẩu (`MOD-05-05`), Xem/cập nhật hồ sơ (`MOD-05-06`), Đổi ảnh đại diện (`MOD-05-07`), Đăng xuất & thu hồi phiên (`MOD-05-08`), chế độ Local Mode, phân lập dữ liệu người dùng theo UID và cổng điều hướng chính (`MainNavigationShell` + `HomeDashboardScreen`).
- **Các file code liên quan (13 files Auth + 3 files Cross-Cutting):**
  - `lib/features/auth/auth_module.dart`
  - `lib/features/auth/data/{auth_repository.dart, models/user_profile.dart}`
  - `lib/features/auth/presentation/providers/auth_providers.dart`
  - `lib/features/auth/presentation/screens/{auth_gate_screen.dart, sign_in_screen.dart, sign_up_screen.dart, verify_email_screen.dart, forgot_password_screen.dart, change_password_screen.dart, profile_screen.dart, edit_profile_screen.dart}`
  - `lib/features/auth/presentation/widgets/auth_scaffold.dart`
  - `lib/main.dart`, `lib/features/home/presentation/screens/home_dashboard_screen.dart`, `firestore.rules`
  - **Lưu ý kiểm thử:** **KHÔNG có thư mục `test/features/auth/`** (`SYS-INFO-002`).
- **Trạng thái triển khai tổng quan:** Có đầy đủ màn hình giao diện, nhưng mắc **lỗi điều hướng khóa chết người dùng sau khi đăng nhập/đăng ký (`AUTH-BUG-001`)**, **lỗ hổng bảo mật kiến trúc nghiêm trọng (Firebase Auth tách rời khỏi Supabase `anonKey` công khai không có RLS — `AUTH-SEC-001`)**, **4 provider `currentUserIdProvider` rời rạc (`AUTH-BUG-004`)**, rò rỉ cache liên tài khoản khi đăng xuất (`AUTH-BUG-003`), và 2 chức năng bị dead-code/stub (`VerifyEmailScreen`, Đổi ảnh đại diện).

---

## B. Tổng quan kết quả audit

| Mức độ | Số lượng | Mã lỗi |
|---|---:|---|
| **CRITICAL** | 5 | `AUTH-BUG-001`, `AUTH-SEC-001`, `AUTH-BUG-003`, `AUTH-BUG-004`, `AUTH-SEC-002` |
| **HIGH** | 5 | `AUTH-BUG-002`, `AUTH-WF-001`, `AUTH-SEC-003`, `AUTH-INC-001`, `DASH-BUG-002` |
| **MEDIUM** | 6 | `AUTH-SEC-004`, `AUTH-WF-002`, `AUTH-BUG-005`, `DASH-BUG-001`, `DASH-BUG-003`, `DASH-UI-001` |
| **LOW** | 3 | `AUTH-UX-001`, `DASH-UX-001`, `DASH-CODE-001` |
| **Tổng cộng** | **19** | |

- **Đánh giá tổng thể module:** **FAIL**
- **Lý do:** Tồn tại 5 lỗi `CRITICAL` ảnh hưởng toàn bộ ứng dụng: đăng nhập/đăng ký xong bị nhốt ở `ProfileScreen` không vào được app, lỗ hổng bảo mật `anonKey` không RLS cho phép đọc/sửa/trừ kho mọi user, 4 `currentUserIdProvider` rời rạc và rò rỉ state khi đổi tài khoản.

---

## C. Danh sách lỗi

| ID | Severity | Category | Tên lỗi | File | Dòng | Mô tả ngắn | Workflow hiện tại | Workflow đúng | Hậu quả | Hướng xử lý |
|---|---|---|---|---|---:|---|---|---|---|---|
| `AUTH-BUG-001` | CRITICAL | `WORKFLOW_ERROR` | Đăng nhập / Đăng ký nhốt người dùng vĩnh viễn tại `ProfileScreen`, mất `MainNavigationShell` | `sign_in_screen.dart`; `sign_up_screen.dart`; `auth_gate_screen.dart`; `main.dart` | 41–44; 46–49; 46–49; 81–97 | Gọi `pushAndRemoveUntil(const AuthGateScreen())` không truyền `authenticatedBuilder` (fallback `ProfileScreen`) và không reset `isLocalModeProvider = false`. | Đăng nhập/đăng ký xong mất thanh điều hướng 5 tab, kẹt ở `ProfileScreen`. | Reset `isLocalModeProvider = false` và `popUntil((r) => r.isFirst)` để `SmartFoodLifeApp` render `MainNavigationShell`. | Người dùng không thể vào app sau khi đăng nhập nếu không tắt app mở lại. | Sửa navigation sau signIn/register & reset `isLocalModeProvider`. |
| `AUTH-SEC-001` | CRITICAL | `SECURITY_ISSUE` | Vi phạm kiến trúc Firestore & lỗ hổng bảo mật: Firebase Auth tách rời Supabase `anonKey` công khai không RLS | `pubspec.yaml`; `main.dart`; `auth_repository.dart`; `mod04_meal_plan.sql` | 12–14; 25–28; 35–92; 142 | Hardcode `anonKey` Supabase; dùng Firebase Auth UID nhưng không trao đổi JWT sang Supabase RLS; `complete_meal_fefo` cấp quyền cho `anon`. | Bất kỳ ai có `anonKey` đều đọc/sửa/xóa/trừ kho mọi `user_id`; client tự ghi `email_verified: true`. | Thống nhất 1 backend có xác thực JWT ở server (Cloud Firestore theo `AGENTS.md` hoặc Supabase Third-Party Auth + RLS). | Lộ/sửa toàn bộ dữ liệu cá nhân của mọi người dùng. | Bật Firebase JWT trên Supabase + viết RLS cho mọi bảng (hoặc quay lại Firestore). |
| `AUTH-BUG-003` | CRITICAL | `DATA_INCONSISTENCY` | Rò rỉ cache & state liên tài khoản khi Đăng xuất / Đổi tài khoản | `profile_screen.dart`; `main.dart`; 4 repo có `static` cache | 138–149, 278–281; 81–135 | `signOut()` chỉ invalidate `authStateProvider`, không reset providers/filters/static caches; `MainNavigationShell` thiếu `ValueKey(userId)`. | Tài khoản B nhìn thấy state/filter/static memory cũ của Tài khoản A. | Gắn `ValueKey(userId)` cho `MainNavigationShell`, invalidate toàn bộ user providers & reset static caches. | Nhiễm dữ liệu chéo giữa các tài khoản trên cùng thiết bị. | Tạo `AuthSessionManager.signOutAndReset()` + `ValueKey(userId)`. |
| `AUTH-BUG-004` | CRITICAL | `DATA_INCONSISTENCY` | 4 định nghĩa `currentUserIdProvider` rời rạc, 4 mock UID khác nhau, 3 module không react Auth/Local Mode | `auth_providers.dart`; `meal_calendar_provider.dart`; `recipe_list_provider.dart`; `shopping_screen.dart`; `profile_screen.dart` | 18–23; 109–117; 20–27; 35–38; 17 | 4 mock UID: `mock_user_nguyen_van_dinh`, `guest_demo`, `guest_user`, `test_user_id`; MOD-02/03/04 không watch `authStateProvider` & `isLocalModeProvider`. | Đổi tài khoản A → B nhưng MOD-03/04 vẫn dùng UID A; Local Mode lệch dữ liệu giữa Dashboard và Mua sắm. | Toàn bộ 5 module chỉ import duy nhất `currentUserIdProvider` từ `auth_providers.dart`. | Sai lệch dữ liệu nghiêm trọng & ghi nhầm UID tài khoản cũ. | Xóa 3 định nghĩa thừa, thống nhất 1 nguồn `auth_providers.dart`. |
| `AUTH-SEC-002` | CRITICAL | `SECURITY_ISSUE` | `firestore.rules` lỗi thời, thiếu 7 bảng thực tế đang dùng trong code | `firestore.rules` | 1–77 | Thiếu `user_profiles`, `thuc_pham_global`, `don_vi`, `food_minimum_stock`, `nguyen_lieu_cong_thuc`, `meal_items`, `thong_bao`. | Không có tác dụng ở runtime Supabase; nếu chạy Firestore sẽ bị `permission-denied` hàng loạt. | Đồng bộ rules bảo mật đúng với backend và danh sách bảng thực tế. | Thiếu lớp bảo vệ server-side nhất quán. | Cập nhật `firestore.rules` hoặc thay bằng migration SQL RLS. |
| `AUTH-BUG-002` | HIGH | `BUG` | Hai nút "Đăng xuất" trên `ProfileScreen` hành xử không nhất quán — nút dưới gây kẹt màn hình | `lib/features/auth/presentation/screens/profile_screen.dart` | 136–151 vs 274–282 | Nút dưới cùng thiếu `try/catch`, thiếu reset `isLocalModeProvider = false`, thiếu `Navigator.popUntil`. | Bấm "Đăng xuất" ở danh sách dưới bị kẹt trên `ProfileScreen`. | Dùng chung 1 hàm `_handleSignOut()` cho cả hai nút. | Không quay về màn hình đăng nhập. | Hợp nhất logic đăng xuất vào 1 method dùng chung. |
| `AUTH-WF-001` | HIGH | `WORKFLOW_MISSING` | `VerifyEmailScreen` là dead code; không có lối vào để xác thực/gửi lại email | `verify_email_screen.dart`; `auth_gate_screen.dart`; `profile_screen.dart` | 1–108; 8, 46–49; 230–247 | Không chỗ nào mở `VerifyEmailScreen`; chip `'Email chưa xác thực'` trên `ProfileScreen` không bấm được. | User đăng ký xong không thể bấm gửi lại email xác thực hoặc refresh trạng thái. | Nối `VerifyEmailScreen` vào Auth Gate hoặc nút "Xác thực ngay" trên `ProfileScreen`. | Không hoàn thiện `MOD-05-03`. | Nối luồng mở `VerifyEmailScreen` từ `ProfileScreen` / Auth Gate. |
| `AUTH-SEC-003` | HIGH | `SECURITY_ISSUE` | `firestore.rules` cho phép user bất kỳ sửa `cong_thuc`/`nguyen_lieu` của người khác & cho phép sửa/xóa `bien_dong_kho` | `firestore.rules` | 16–29, 64–75 | `cong_thuc` `allow update: if isAuthenticated()`; `bien_dong_kho` `allow write` (cho phép `update`/`delete`, vi phạm BR-09/BR-13). | Ai cũng sửa được công thức người khác; lịch sử sổ cái có thể bị sửa/xóa. | Khóa `update/delete` `cong_thuc` theo `ma_tac_gia == uid`; `bien_dong_kho` chỉ `read, create`, cấm `update, delete`. | Vi phạm nghiêm trọng quyền sở hữu và tính bất biến sổ cái. | Sửa rules & áp dụng tương đương bằng PostgreSQL RLS + `REVOKE`. |
| `AUTH-INC-001` | HIGH | `IMPLEMENTATION_INCOMPLETE` | Đổi ảnh đại diện (`MOD-05-07`) bị stub — không upload ảnh, ghi cứng `via.placeholder.com` | `auth_repository.dart`; `profile_screen.dart` | 228–272; 182–216 | Chọn ảnh xong vứt bỏ file, ghi `'https://via.placeholder.com/150'`; `NetworkImage` không có `onBackgroundImageError`. | Ảnh đại diện không bao giờ đổi được; dễ văng lỗi mạng do `via.placeholder.com`. | Upload bytes thật lên Firebase/Supabase Storage bucket `avatars/{uid}` + lưu URL thật. | Tính năng `MOD-05-07` chỉ là vỏ UI. | Triển khai upload Storage thật và xử lý lỗi tải ảnh. |
| `DASH-BUG-002` | HIGH | `BUG` | Dashboard "Bữa ăn hôm nay" hiển thị bằng `0` khi đổi tuần/tháng ở tab Kế hoạch | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 51–55, 142, 157 | Watch chung `mealsInRangeProvider` (phụ thuộc tuần/tháng đang xem ở tab MOD-04) rồi lọc theo `todayKey`. | Xem lịch tuần sau ở tab Kế hoạch rồi về Trang chủ → Dashboard báo 0 bữa hôm nay. | Tạo `todayMealsProvider` độc lập luôn truy vấn đúng ngày hôm nay. | Sai lệch số liệu tổng quan Trang chủ. | Tạo `todayMealsProvider` riêng cho Dashboard. |
| `AUTH-SEC-004` | MEDIUM | `SECURITY_ISSUE` | Quên mật khẩu có nguy cơ lộ email tồn tại & báo lỗi sai ngữ cảnh | `auth_repository.dart`; `forgot_password_screen.dart` | 177–183, 298–301; 26–43 | Nếu Firebase tắt Enumeration Protection, `user-not-found` ném `'Email hoặc mật khẩu chưa chính xác.'`. | Lộ email chưa đăng ký & hiển thị chữ "mật khẩu" trên form Quên mật khẩu. | Bắt `user-not-found` trong `sendPasswordReset()` và trả về thông báo trung tính. | Rủi ro dò quét email & UX khó hiểu. | Xử lý riêng `user-not-found` trong `sendPasswordReset()`. |
| `AUTH-WF-002` | MEDIUM | `DATA_INCONSISTENCY` | `upsert` thiếu cột bắt buộc trong `refreshEmailVerification` và `chooseAndUploadAvatar` | `lib/features/auth/data/auth_repository.dart` | 168–172, 262–266 | `upsert` chỉ truyền `id` + 1 trường mà thiếu `email`/`display_name`. | Lỗi `NOT NULL` hoặc tạo row rỗng nếu chưa có hồ sơ. | Dùng `.update({...}).eq('id', uid)` khi cập nhật từng phần. | Nguy cơ lỗi DB hoặc hồ sơ thiếu dữ liệu. | Đổi `.upsert` sang `.update().eq('id', uid)`. |
| `AUTH-BUG-005` | MEDIUM | `BUG` | Tên hiển thị trên Dashboard không cập nhật sau khi sửa hồ sơ | `home_dashboard_screen.dart`; `auth_repository.dart` | 33–37; 45–51, 212 | Đọc `displayName` từ `authStateChanges()` (Firebase không emit khi `updateDisplayName`). | Đổi tên xong quay lại Trang chủ vẫn hiện tên cũ. | Đọc tên từ `userProfileProvider(user.uid)` hoặc dùng `userChanges()`. | Giao diện Trang chủ bị stale. | Watch `userProfileProvider` trên `HomeDashboardScreen`. |
| `DASH-BUG-001` | MEDIUM | `DATA_INCONSISTENCY` | Card "Sắp hết hạn" trên Dashboard đếm cả lô ĐÃ HẾT HẠN nhưng bấm vào lại lọc ẩn lô đã hết hạn | `home_dashboard_screen.dart`; `pantry_providers.dart` | 46, 293–303; 52–57 | `daysRemaining <= 3` gồm cả `< 0`; sang tab Kho lọc `ExpiryStatus.warning` loại `< 0`. | Số đếm trên Dashboard không khớp danh sách sau khi bấm vào. | Đồng bộ điều kiện (`0 <= daysRemaining <= 3`) hoặc thêm bộ lọc "Cần xử lý (Sắp/Đã hết hạn)". | Gây hoang mang lệch số liệu giữa Dashboard và Kho. | Đồng bộ tiêu chí lọc giữa Dashboard và `filteredFoodsProvider`. |
| `DASH-BUG-003` | MEDIUM | `UI_UX_ISSUE` | Số liệu Mua sắm đếm cả list đã hoàn tất; thẻ Bữa ăn không hiện tên món; `RefreshIndicator` tắt ngay | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 48–49, 116–121, 305–312, 672–685 | Đếm `shoppingLists.length` thay vì list `OPEN`; `onRefresh` không `await`. | Số danh sách mua không phản ánh việc cần mua; pull-to-refresh tắt tức thì. | Lọc `shoppingLists.where((l) => !l.isCompleted)`; `await` khi refresh. | Thông tin Dashboard kém chính xác. | Lọc danh sách mở và `await` future khi refresh. |
| `DASH-UI-001` | MEDIUM | `NOT_IMPLEMENTED` | Nút Thông báo trên AppBar Dashboard là nút giả (Dead Button) | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 85–93 | Chỉ hiện `SnackBar('Chức năng thông báo đang được kích hoạt.')`. | Không có màn hình xem danh sách thông báo (`thong_bao`). | Xây dựng `NotificationsScreen` hiển thị cảnh báo hạn & nhắc bữa ăn. | Thiếu trung tâm thông báo theo thiết kế. | Triển khai màn hình Notifications nối với `thong_bao`. |
| `AUTH-UX-001` | LOW | `UI_UX_ISSUE` | `ChangePasswordScreen` & `EditProfileScreen` gọi `pop()` trước `showAuthMessage`, thiếu toggle ẩn/hiện mật khẩu | `change_password_screen.dart`; `edit_profile_screen.dart` | 38–41, 60–88; 49–50 | Dùng `context` của route vừa pop; không có icon mắt xem mật khẩu. | Tiềm ẩn lỗi context unmount và khó nhập mật khẩu. | Lấy `ScaffoldMessenger.of(context)` trước khi `pop()` và thêm nút ẩn/hiện mật khẩu. | UX nhập liệu chưa hoàn thiện. | Fix thứ tự pop/snackbar và thêm suffixIcon toggle. |
| `DASH-UX-001` | LOW | `UI_UX_ISSUE` | Thanh tìm kiếm Dashboard ghi tìm "thực phẩm hay công thức" nhưng chỉ mở tab Kho | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 203–212 | Bấm vào chỉ gọi `onNavigateTab(1)`. | Người dùng không tìm được công thức từ thanh search Trang chủ. | Sửa nhãn hoặc mở tìm kiếm tổng hợp 2 tab. | Sai kỳ vọng UX nhỏ. | Cập nhật nhãn hoặc bổ sung search tổng hợp. |
| `DASH-CODE-001` | LOW | `DESIGN_ISSUE` | Import thừa `package:firebase_auth/firebase_auth.dart` | `lib/features/home/presentation/screens/home_dashboard_screen.dart` | 1 | `dart analyze` báo `unused_import`. | Dư thừa import. | Xóa dòng import thừa. | Không ảnh hưởng runtime. | Xóa dòng 1. |

---

## D. Phân tích chi tiết 4 lỗi CRITICAL cốt lõi

- **`AUTH-BUG-001`:** Trong `sign_in_screen.dart:41-44` và `sign_up_screen.dart:46-49`, sau khi Firebase Auth trả về thành công, cả hai màn hình đều chạy `Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const AuthGateScreen()), (_) => false);`. Vì `AuthGateScreen` không được truyền `authenticatedBuilder`, nó rơi về `const ProfileScreen()`, xóa sạch `MainNavigationShell` khỏi stack và nhốt người dùng tại màn hình Hồ sơ.
- **`AUTH-SEC-001` & `AUTH-SEC-002`:** Dự án đã gỡ `cloud_firestore` khỏi `pubspec.yaml` để chuyển sang `supabase_flutter` với `anonKey` hardcode ở `lib/main.dart:25-28`, nhưng vẫn đăng nhập bằng `firebase_auth` mà không cầu nối JWT sang Supabase RLS. Điều này khiến `firestore.rules` hoàn toàn vô hiệu ở runtime và dữ liệu mọi user trên Supabase đều có thể bị truy cập/sửa/xóa qua `anonKey`.
- **`AUTH-BUG-003` & `AUTH-BUG-004`:** 4 module đang dùng 4 định nghĩa `currentUserIdProvider` riêng biệt với 4 mock UID khác nhau, 3 trong số đó không lắng nghe `authStateProvider` / `isLocalModeProvider`; đồng thời `signOut()` không reset static memory caches và `MainNavigationShell` không có `ValueKey(userId)`, gây nhiễm chéo dữ liệu khi đổi tài khoản.

---

## E. Workflow hiện tại & F. Workflow đúng đề xuất

- **Workflow hiện tại:** `SignInScreen`/`SignUpScreen` → Firebase Auth → `pushAndRemoveUntil(AuthGateScreen())` → **Kẹt tại `ProfileScreen`** (`AUTH-BUG-001`). Khi đổi tài khoản A → B, MOD-03/MOD-04 vẫn giữ UID của A (`AUTH-BUG-004`) và static cache không được xóa (`AUTH-BUG-003`).
- **Workflow đúng đề xuất:** `SmartFoodLifeApp` dùng `AuthModule.buildGate(authenticatedBuilder: (_) => MainNavigationShell(key: ValueKey(uid)))`; `SignInScreen`/`SignUpScreen` reset `isLocalModeProvider = false` và `popUntil(isFirst)`; toàn bộ 5 module import 1 `currentUserIdProvider` duy nhất từ `auth_providers.dart`; `signOut()` dọn sạch toàn bộ user providers & memory caches; cầu nối Firebase JWT với Supabase RLS (hoặc quay lại Cloud Firestore với `firestore.rules` đã vá `AUTH-SEC-003`).

---

## G. Chức năng chưa hoàn thiện & I. Checklist kiểm thử đề xuất

| Chức năng | Trạng thái | File liên quan | Mức độ | Giải thích |
|---|---|---|---|---|
| Đổi ảnh đại diện (`MOD-05-07`) | `IMPLEMENTATION_INCOMPLETE` | `auth_repository.dart` (L228–272) | HIGH | Stub ghi cứng `via.placeholder.com`. |
| Xác thực email (`MOD-05-03`) | `IMPLEMENTATION_INCOMPLETE` | `verify_email_screen.dart` | HIGH | Dead code không có lối điều hướng. |
| Trung tâm Thông báo trên Dashboard | `NOT_IMPLEMENTED` | `home_dashboard_screen.dart` (L85–93) | MEDIUM | Nút chuông chỉ hiện SnackBar. |
| Unit & Widget test cho MOD-05 | `NOT_IMPLEMENTED` | *(chưa có `test/features/auth/`)* | INFO | 0 test tự động cho Auth. |

| Test ID | Test case | Input | Expected result | Priority |
|---|---|---|---|---|
| `TC-AUTH-01` | Đăng nhập & Đăng ký vào `MainNavigationShell` | Email/mật khẩu hợp lệ | Vào `MainNavigationShell` có đủ 5 tab, `isLocalModeProvider == false` | P0 |
| `TC-AUTH-02` | Đổi tài khoản A → B trên cả 5 tab | Đăng nhập A → đăng xuất (cả 2 nút) → đăng nhập B | Cả 5 module đổi sang UID B, 0 dữ liệu cũ của A | P0 |
| `TC-AUTH-03` | Xác thực phân quyền DB (IDOR & Ledger) | Dùng token/key thử đọc user khác, sửa công thức khác, sửa `bien_dong_kho` | Server từ chối 100% (`403` / `permission-denied`) | P0 |
| `TC-DASH-01` | Dashboard "Bữa ăn hôm nay" độc lập lịch tuần | Chuyển sang tuần sau ở tab Kế hoạch → về Trang chủ | Dashboard vẫn hiển thị đúng bữa ăn của hôm nay | P1 |

---

## J. Kết luận module

- **Đã hoạt động đúng:** Validation form đăng ký/đăng nhập, tái xác thực khi đổi mật khẩu (`reauthenticateWithCredential`), bố cục Dashboard tổng quan bám sát design tokens.
- **Điều kiện đạt PASS:** Khắc phục toàn bộ 5 lỗi CRITICAL (`AUTH-BUG-001`, `AUTH-SEC-001`, `AUTH-BUG-003`, `AUTH-BUG-004`, `AUTH-SEC-002`), đồng nhất nút đăng xuất, nối `VerifyEmailScreen`, upload avatar thật và bổ sung bộ test `test/features/auth/`.
