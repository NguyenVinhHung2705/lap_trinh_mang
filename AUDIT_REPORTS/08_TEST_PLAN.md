# KẾ HOẠCH KIỂM THỬ SAU KHI SỬA LỖI (POST-FIX TEST PLAN)

> **Hiện trạng kiểm thử tự động (chạy ngày 02/12/2026 trên nhánh `main`):**
> - `flutter test --reporter compact`: **14 PASS** (`pantry_test.dart`: 4, `recipe_test.dart`: 9, `widget_test.dart`: 1), **2 TEST SUITES LỖI BIÊN DỊCH** (`meal_plan_test.dart:296`, `shopping_test.dart:80`), **0 test** cho `MOD-05 Auth`.
> - `dart analyze lib test`: **125 issues** (**2 errors**, **24 warnings**, **99 infos**).

---

## 1. Chiến lược kiểm thử phục hồi (Regression & Verification Strategy)

1. **Tầng Unit Test (`flutter test`):** Phải đạt **100% biên dịch & PASS** cho cả 5 module (bổ sung mới `test/features/auth/auth_test.dart`), bao phủ serialization/mapping JSON thật của Supabase (`fromMap`/`toMap`/`fromRow`/`toRow`), quy đổi đơn vị `kg↔g` & `l↔ml`, validation biên (`<= 0`, rỗng, âm), quyền sở hữu (`isAuthor`), và phân bổ FEFO.
2. **Tầng Integration / DB RPC Test:** Kiểm thử trực tiếp PostgreSQL RPC trên Supabase (môi trường staging/test): `add_pantry_batch`, `discard_pantry_batch`, `adjust_pantry_batch`, `sync_shopping_to_pantry`, `complete_meal_fefo`, `reschedule_meal`, `upsert_recipe_with_ingredients`, và chính sách RLS với 2 tài khoản độc lập (`UID_A` vs `UID_B`).
3. **Tầng End-to-End UI Test (Android / Maestro):** Chạy lại luồng liên hoàn 5 module từ Đăng ký/Đăng nhập → Nhập kho → So khớp công thức → Mua sắm thực mua → Đồng bộ kho → Lập kế hoạch (không trừ kho) → Hoàn thành bữa ăn (trừ kho FEFO) → Kiểm tra lịch sử `bien_dong_kho` → Đăng xuất & đổi tài khoản.

---

## 2. Bộ Test Case trọng tâm cần thực hiện sau khi sửa lỗi

| Test ID | Phân hệ | Liên kết Bug ID | Kịch bản kiểm thử | Dữ liệu đầu vào | Kết quả mong đợi | Ưu tiên |
|---|---|---|---|---|---|---|
| `TP-01` | MOD-05 | `AUTH-BUG-001` | Đăng nhập & Đăng ký điều hướng vào app | Email/mật khẩu hợp lệ (cả từ màn hình mới mở và từ Local Mode) | Reset `isLocalModeProvider = false`, vào `MainNavigationShell` đủ 5 tab, không kẹt `ProfileScreen` | **P0** |
| `TP-02` | MOD-05 | `AUTH-BUG-002`, `AUTH-BUG-003`, `AUTH-BUG-004` | Đổi tài khoản A → B & kiểm tra cô lập dữ liệu | Đăng nhập A (lọc Kho, mở cả 5 tab) → Đăng xuất (cả 2 nút) → Đăng nhập B | Cả 5 module tự đổi sang UID B, 0 dữ liệu/filter/cache của A còn sót lại | **P0** |
| `TP-03` | Security | `AUTH-SEC-001`, `AUTH-SEC-002`, `AUTH-SEC-003` | Kiểm thử IDOR & bất biến sổ cái ở server | Token User A gọi đọc `lo_thuc_pham` của B; sửa `cong_thuc` của B; `UPDATE`/`DELETE` `bien_dong_kho`; gọi RPC bằng `anonKey` không JWT | Server từ chối 100% (`403` / `permission-denied`) | **P0** |
| `TP-04` | MOD-01 | `PAN-DATA-001`, `PAN-DATA-002`, `PAN-DATA-003` | Mapping Supabase thật cho Kho, Lô & Sổ cái | Nhập 1 lô `'Rau cải'` (500g, Ngăn mát, HSD +10d), đặt ngưỡng = 200g | `expiryDate == +10d`, `locationName == 'Ngăn mát'`, lọc chip `'Rau củ'` thấy món, `bien_dong_kho.ma_lo == batchId`, giờ đúng `created_at` | **P0** |
| `TP-05` | MOD-01 | `PAN-DATA-004`, `PAN-BUG-005`, `PAN-VAL-007` | Chống ghi đè global, chống double-discard & validation | Nhập trùng tên `'Thịt bò tươi'` với đơn vị `'miếng'`; bấm Hủy lô 2 lần; gọi `addFoodBatch(quantity: -1)` | Không ghi đè `don_vi_co_so = 'unit_g'` trên `thuc_pham_global`; chỉ ghi 1 dòng `DISCARD`; `-1` bị ném `ArgumentError` | **P0** |
| `TP-06` | MOD-02 | `SHP-DATA-001`, `SHP-DATA-002`, `SHP-WF-001` | CRUD & Đồng bộ Mua sắm → Kho nguyên tử trên Supabase | Dự kiến 300g, thực mua 200g Thịt bò, HSD +7d, Ngăn mát → bấm Đồng bộ 2 lần liên tiếp | Tạo đúng 1 lô `ten_thuc_pham='Thịt bò'`, `so_luong=200`, `don_vi='g'`; `bien_dong_kho` ghi `'IMPORT'`; bấm lần 2 không tạo lô trùng | **P0** |
| `TP-07` | MOD-02 | `SHP-DATA-003`, `SHP-DATA-004`, `SHP-WF-002` | Tồn khả dụng, quy đổi `kg+g` & đồng bộ từng phần | Kho có 200g còn hạn + 500g quá hạn; gộp `1 kg + 500 g`; sync list có 1 mục đủ HSD + 1 mục thiếu HSD | `getUsableStockForFood == 200.0`; gộp ra `1.5 kg`; sync xử lý nhất quán giữa Preview UI và Backend | **P0** |
| `TP-08` | MOD-03 | `RCP-SEC-001`, `RCP-DATA-003`, `RCP-DATA-005` | Quyền sở hữu công thức, chọn nguyên liệu chuẩn & tách `cach_lam` | User thường thử sửa `recipe_pho_bo` (`SYSTEM`); tạo công thức mới chọn từ `thuc_pham_global` có cả mô tả và cách làm | Chặn sửa `SYSTEM`; lưu đúng `foodId`/`unitId` chuẩn; `mo_ta` và `cach_lam` tách biệt không bị lặp | **P0** |
| `TP-09` | MOD-03 | `RCP-FEAT-001`, `RCP-FEAT-002`, `RCP-FEAT-003`, `RCP-DATA-001` | So khớp kho → Đẩy thiếu sang Mua sắm & Thêm vào Kế hoạch + BR-10 | Kho 200g cà rốt, công thức cần 300g; sau khi hoàn thành bữa ăn thử xóa công thức | Hiện thiếu 100g → đẩy đúng 100g sang MOD-02; thêm vào MOD-04 không trừ kho; chặn xóa vật lý công thức đã dùng | **P0** |
| `TP-10` | MOD-04 | `MPL-DATA-003`, `MPL-DATA-005`, `MPL-BUG-001` | Quy đổi `kg↔g` & Hoàn thành bữa ăn FEFO nguyên tử | Công thức cần `0.5 kg` thịt (kho `g`) & `500 g` gạo (kho `kg`); kho có 2 lô thịt HSD +2d (300g) & +8d (500g) | Trừ đúng `500 g` thịt (300g từ lô +2d, 200g từ lô +8d) và `0.5 kg` gạo; ghi đủ `ma_lo`/`thoi_diem`; gọi lại lần 2 trả `ALREADY_COMPLETED` | **P0** |
| `TP-11` | MOD-04 | `MPL-DATA-004`, `MPL-WF-006`, `MPL-WF-007` | Không nuốt lỗi DB, hủy OS Notification & hiển thị tên món thật | Mất mạng khi thêm món; đặt nhắc rồi dời/hủy/hoàn thành bữa | Hiện thông báo lỗi mạng (không báo thành công giả); OS notification cũ bị hủy; UI hiện tên món thay vì UUID | **P1** |
| `TP-12` | E2E | Toàn bộ 5 module | Luồng liên hoàn End-to-End 5 phân hệ (Cloud & Local) | Đăng nhập → Xem công thức (thiếu 100g cà rốt) → Đẩy sang Mua sắm → Thực mua 150g → Đồng bộ kho → Lập bữa trưa (kiểm tra tồn chưa đổi) → Hoàn thành bữa trưa → Kiểm tra trừ FEFO & sổ cái `bien_dong_kho` | 100% số liệu khớp tuyệt đối giữa 5 màn hình và DB; không tồn âm; không trùng giao dịch | **P0** |
| `TP-13` | Build/CI | `MPL-BUG-001`, `SHP-TEST-001`, `DASH-CODE-001` | Kiểm tra tĩnh & kiểm thử tự động toàn repo | Chạy `dart analyze lib test` và `flutter test` | **0 errors**, **0 warnings**, **100% unit/widget tests PASS** (bao gồm `auth_test.dart`) | **P0** |
