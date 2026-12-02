-- ════════════════════════════════════════════════════════════════════
-- MOD-02 · Quản lý Mua sắm — Supabase (PostgreSQL) Migration & RPC
-- Chạy SAU phần schema chung trong SPRINT_FINAL.md.
-- Supabase Dashboard → SQL Editor → New query → dán toàn bộ → Run.
-- File idempotent: chạy lại nhiều lần không lỗi.
-- ════════════════════════════════════════════════════════════════════

-- 1. Chuẩn hóa hệ số quy đổi đơn vị trên bảng don_vi (SHP-DATA-004 / MPL-DATA-003)
ALTER TABLE don_vi ADD COLUMN IF NOT EXISTS he_so_quy_doi NUMERIC DEFAULT 1.0;

UPDATE don_vi SET he_so_quy_doi = 1000.0 WHERE id IN ('unit_kg', 'kg') OR LOWER(COALESCE(ky_hieu, '')) = 'kg';
UPDATE don_vi SET he_so_quy_doi = 1.0    WHERE id IN ('unit_g', 'g')   OR LOWER(COALESCE(ky_hieu, '')) = 'g';
UPDATE don_vi SET he_so_quy_doi = 0.001  WHERE id IN ('unit_mg', 'mg') OR LOWER(COALESCE(ky_hieu, '')) = 'mg';
UPDATE don_vi SET he_so_quy_doi = 1000.0 WHERE id IN ('unit_l', 'l')   OR LOWER(COALESCE(ky_hieu, '')) = 'l';
UPDATE don_vi SET he_so_quy_doi = 1.0    WHERE id IN ('unit_ml', 'ml') OR LOWER(COALESCE(ky_hieu, '')) = 'ml';

-- 2. Bổ sung cột truy vết trên bien_dong_kho (SHP-DATA-002 / PAN-DATA-002)
ALTER TABLE bien_dong_kho ADD COLUMN IF NOT EXISTS ma_lo UUID;
ALTER TABLE bien_dong_kho ADD COLUMN IF NOT EXISTS ma_chi_tiet_mua UUID;

-- Chống nhập kho trùng lặp tuyệt đối ở tầng DB cho cùng một mục mua sắm (SHP-WF-001)
CREATE UNIQUE INDEX IF NOT EXISTS bien_dong_kho_chi_tiet_mua_uq
  ON bien_dong_kho (ma_chi_tiet_mua)
  WHERE ma_chi_tiet_mua IS NOT NULL;

CREATE INDEX IF NOT EXISTS bien_dong_kho_ma_lo_idx
  ON bien_dong_kho (ma_lo)
  WHERE ma_lo IS NOT NULL;

-- 3. Bổ sung cột nghiệp vụ còn thiếu trên danh_sach_mua & chi_tiet_mua (SHP-DATA-001)
ALTER TABLE danh_sach_mua ADD COLUMN IF NOT EXISTS ngay_hoan_tat TIMESTAMPTZ;
ALTER TABLE danh_sach_mua ADD COLUMN IF NOT EXISTS so_luong_muc INT NOT NULL DEFAULT 0;
ALTER TABLE danh_sach_mua ADD COLUMN IF NOT EXISTS so_luong_da_mua_count INT NOT NULL DEFAULT 0;
ALTER TABLE danh_sach_mua ADD COLUMN IF NOT EXISTS so_luong_da_dong_bo_count INT NOT NULL DEFAULT 0;

ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ma_don_vi TEXT;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ma_danh_muc TEXT;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ten_danh_muc TEXT;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS da_dong_bo_kho BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ngay_dong_bo TIMESTAMPTZ;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS han_su_dung DATE;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ma_vi_tri TEXT;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ten_vi_tri TEXT;
ALTER TABLE chi_tiet_mua ADD COLUMN IF NOT EXISTS ngay_nhap TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS danh_sach_mua_user_idx ON danh_sach_mua (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS chi_tiet_mua_list_idx  ON chi_tiet_mua (danh_sach_id, da_dong_bo_kho);

-- 4. Đồng bộ Mua sắm → Kho thực phẩm NGUYÊN TỬ (ACID + Idempotent, SHP-WF-001 & SHP-WF-002)
-- Chạy trong 1 transaction duy nhất: lỗi ở bất kỳ bước nào → PostgreSQL rollback toàn bộ.
-- Chính sách đồng bộ từng phần: chỉ nhập kho các mục đủ điều kiện (da_mua = TRUE,
-- da_dong_bo_kho = FALSE, so_luong_da_mua > 0, han_su_dung IS NOT NULL, ma_vi_tri <> '').
-- Các mục chưa mua hoặc còn thiếu HSD/vị trí được giữ nguyên ở danh sách OPEN.
CREATE OR REPLACE FUNCTION sync_shopping_to_pantry(
  p_user_id                TEXT,
  p_list_id                UUID,
  p_complete_if_unbought   BOOLEAN DEFAULT FALSE
) RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  v_list              RECORD;
  v_item              RECORD;
  v_new_batch_id      UUID;
  v_synced_count      INT := 0;
  v_total_items       INT := 0;
  v_bought_items      INT := 0;
  v_synced_items      INT := 0;
  v_remaining_unsync  INT := 0;
  v_should_complete   BOOLEAN := FALSE;
  v_synced_ids        JSONB := '[]'::jsonb;
BEGIN
  -- (a) Khóa dòng danh sách mua sắm để chống xử lý song song / double-tap
  SELECT * INTO v_list
    FROM danh_sach_mua
   WHERE id = p_list_id AND user_id = p_user_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SHOPPING_LIST_NOT_FOUND';
  END IF;

  -- (b) Khóa toàn bộ các dòng mục mua thuộc danh sách
  PERFORM 1
    FROM chi_tiet_mua
   WHERE danh_sach_id = p_list_id AND user_id = p_user_id
   FOR UPDATE;

  -- (c) Duyệt và đồng bộ riêng các mục đủ điều kiện (isReadyForSync)
  FOR v_item IN
    SELECT *
      FROM chi_tiet_mua
     WHERE danh_sach_id = p_list_id
       AND user_id = p_user_id
       AND da_mua = TRUE
       AND da_dong_bo_kho = FALSE
       AND COALESCE(so_luong_da_mua, 0) > 0
       AND han_su_dung IS NOT NULL
       AND COALESCE(TRIM(ma_vi_tri), '') <> ''
     ORDER BY created_at ASC
  LOOP
    -- Đảm bảo thực phẩm tồn tại trong thuc_pham_global (không ghi đè bản ghi đã có)
    INSERT INTO thuc_pham_global (id, ten, ten_danh_muc, don_vi_co_so)
    VALUES (
      COALESCE(NULLIF(TRIM(v_item.thuc_pham_id), ''), 'food_' || v_item.id::TEXT),
      v_item.ten_thuc_pham,
      COALESCE(NULLIF(TRIM(v_item.ten_danh_muc), ''), 'Khác'),
      COALESCE(NULLIF(TRIM(v_item.ma_don_vi), ''), NULLIF(TRIM(v_item.don_vi), ''), 'unit_cai')
    )
    ON CONFLICT (id) DO NOTHING;

    -- Tạo lô thực phẩm mới trong lo_thuc_pham với đúng tên, đơn vị và tên vị trí
    INSERT INTO lo_thuc_pham (
      user_id,
      thuc_pham_id,
      ten_thuc_pham,
      so_luong,
      don_vi,
      ngay_het_han,
      vi_tri,
      ghi_chu,
      created_at
    )
    VALUES (
      p_user_id,
      COALESCE(NULLIF(TRIM(v_item.thuc_pham_id), ''), 'food_' || v_item.id::TEXT),
      v_item.ten_thuc_pham,
      v_item.so_luong_da_mua,
      COALESCE(NULLIF(TRIM(v_item.don_vi), ''), 'phần'),
      v_item.han_su_dung,
      COALESCE(NULLIF(TRIM(v_item.ten_vi_tri), ''), v_item.ma_vi_tri),
      'Nhập kho từ danh sách mua sắm: ' || v_list.ten,
      NOW()
    )
    RETURNING id INTO v_new_batch_id;

    -- Ghi sổ cái biến động kho với loại 'IMPORT' (khớp CHECK constraint) & truy vết ma_lo, ma_chi_tiet_mua
    INSERT INTO bien_dong_kho (
      user_id,
      thuc_pham_id,
      ten_thuc_pham,
      ma_lo,
      ma_chi_tiet_mua,
      loai_bien_dong,
      so_luong_nhap,
      so_luong_xuat,
      ghi_chu,
      created_at
    )
    VALUES (
      p_user_id,
      COALESCE(NULLIF(TRIM(v_item.thuc_pham_id), ''), 'food_' || v_item.id::TEXT),
      v_item.ten_thuc_pham,
      v_new_batch_id,
      v_item.id,
      'IMPORT',
      v_item.so_luong_da_mua,
      0,
      'Nhập kho từ danh sách mua sắm: ' || v_list.ten,
      NOW()
    );

    -- Đánh dấu mục mua đã đồng bộ kho (idempotency flag)
    UPDATE chi_tiet_mua
       SET da_dong_bo_kho = TRUE,
           ngay_dong_bo = NOW(),
           ngay_nhap = COALESCE(ngay_nhap, NOW())
     WHERE id = v_item.id;

    v_synced_count := v_synced_count + 1;
    v_synced_ids   := v_synced_ids || to_jsonb(v_item.id::TEXT);
  END LOOP;

  -- (d) Tính lại bộ đếm thực tế và trạng thái danh sách
  SELECT COUNT(*),
         COUNT(*) FILTER (WHERE da_mua = TRUE),
         COUNT(*) FILTER (WHERE da_dong_bo_kho = TRUE),
         COUNT(*) FILTER (WHERE da_dong_bo_kho = FALSE)
    INTO v_total_items, v_bought_items, v_synced_items, v_remaining_unsync
    FROM chi_tiet_mua
   WHERE danh_sach_id = p_list_id AND user_id = p_user_id;

  IF v_synced_count = 0 THEN
    RETURN jsonb_build_object(
      'status', 'ALREADY_SYNCED',
      'synced_count', 0,
      'retained_count', v_remaining_unsync,
      'is_list_completed', (v_list.trang_thai = 'COMPLETED'),
      'synced_item_ids', '[]'::jsonb
    );
  END IF;

  v_should_complete := (v_remaining_unsync = 0) OR p_complete_if_unbought;

  UPDATE danh_sach_mua
     SET trang_thai               = CASE WHEN v_should_complete THEN 'COMPLETED' ELSE 'OPEN' END,
         ngay_hoan_tat            = CASE WHEN v_should_complete THEN COALESCE(ngay_hoan_tat, NOW()) ELSE ngay_hoan_tat END,
         so_luong_muc             = v_total_items,
         so_luong_da_mua_count    = v_bought_items,
         so_luong_da_dong_bo_count = v_synced_items,
         updated_at               = NOW()
   WHERE id = p_list_id;

  RETURN jsonb_build_object(
    'status', 'SYNCED',
    'synced_count', v_synced_count,
    'retained_count', v_remaining_unsync,
    'is_list_completed', v_should_complete,
    'synced_item_ids', v_synced_ids
  );
END;
$$;

GRANT EXECUTE ON FUNCTION sync_shopping_to_pantry(TEXT, UUID, BOOLEAN) TO anon, authenticated;

-- 5. Bật Realtime cho MOD-02 (stream() trong Flutter)
DO $$ BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE danh_sach_mua;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE chi_tiet_mua;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
