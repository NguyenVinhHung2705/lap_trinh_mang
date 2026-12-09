-- ============================================================================
-- SMART FOOD LIFE — FULL POSTGRESQL SCHEMA, FUNCTIONS & DEMO SEED DATA
-- Dùng cho PostgreSQL Local (pgAdmin 4 / Docker) hoặc Supabase PostgreSQL (TCP 5432)
-- File idempotent: có thể chạy lại nhiều lần an toàn.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. TÀI KHOẢN & HỒ SƠ NGƯỜI DÙNG (MOD-05)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS accounts (
  uid TEXT PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  password TEXT NOT NULL,
  display_name TEXT NOT NULL DEFAULT '',
  avatar_url TEXT,
  phone_number TEXT,
  email_verified BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS user_profiles (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL,
  display_name TEXT NOT NULL DEFAULT '',
  avatar_url TEXT,
  phone_number TEXT,
  email_verified BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE user_profiles
  ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'USER';
ALTER TABLE user_profiles
  ADD COLUMN IF NOT EXISTS last_ip TEXT;
ALTER TABLE user_profiles
  ADD COLUMN IF NOT EXISTS last_ip_location TEXT;
ALTER TABLE user_profiles
  ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;
ALTER TABLE user_profiles
  ADD COLUMN IF NOT EXISTS is_online BOOLEAN NOT NULL DEFAULT FALSE;

-- ----------------------------------------------------------------------------
-- 2. DANH MỤC ĐƠN VỊ & THỰC PHẨM TOÀN CỤC (MOD-01 / MOD-02 / MOD-03 / MOD-04)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS don_vi (
  id TEXT PRIMARY KEY,
  ten TEXT NOT NULL,
  ky_hieu TEXT NOT NULL,
  nhom_do_luong TEXT NOT NULL DEFAULT 'COUNT',
  he_so_quy_doi NUMERIC NOT NULL DEFAULT 1.0
);

CREATE TABLE IF NOT EXISTS thuc_pham_global (
  id TEXT PRIMARY KEY,
  ten TEXT NOT NULL,
  ten_danh_muc TEXT DEFAULT 'Khác',
  don_vi_co_so TEXT DEFAULT 'unit_g',
  ma_vach TEXT,
  hinh_anh TEXT,
  ton_kho_toi_thieu NUMERIC DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS thuc_pham_global_barcode_idx ON thuc_pham_global (ma_vach);

-- ----------------------------------------------------------------------------
-- 3. KHO THỰC PHẨM, VỊ TRÍ LƯU TRỮ & SỔ CÁI BIẾN ĐỘNG KHO (MOD-01)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS vi_tri_luu_tru (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id TEXT NOT NULL,
  ten TEXT NOT NULL,
  mo_ta TEXT DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS vi_tri_luu_tru_user_idx ON vi_tri_luu_tru (user_id);

CREATE TABLE IF NOT EXISTS lo_thuc_pham (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id TEXT NOT NULL,
  thuc_pham_id TEXT NOT NULL,
  ten_thuc_pham TEXT NOT NULL,
  so_luong NUMERIC NOT NULL CHECK (so_luong >= 0),
  don_vi TEXT NOT NULL DEFAULT 'g',
  ngay_het_han DATE,
  vi_tri TEXT NOT NULL DEFAULT 'Ngăn mát tủ lạnh',
  ghi_chu TEXT DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS lo_thuc_pham_user_food_idx ON lo_thuc_pham (user_id, thuc_pham_id);
CREATE INDEX IF NOT EXISTS lo_thuc_pham_fefo_idx ON lo_thuc_pham (user_id, thuc_pham_id, ngay_het_han, created_at);

CREATE TABLE IF NOT EXISTS bien_dong_kho (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id TEXT NOT NULL,
  thuc_pham_id TEXT NOT NULL,
  ten_thuc_pham TEXT NOT NULL,
  ma_lo UUID,
  ma_chi_tiet_mua UUID,
  loai_bien_dong TEXT NOT NULL CHECK (loai_bien_dong IN ('IMPORT', 'CONSUME', 'ADJUST', 'DISCARD', 'EXPIRED')),
  so_luong_nhap NUMERIC NOT NULL DEFAULT 0 CHECK (so_luong_nhap >= 0),
  so_luong_xuat NUMERIC NOT NULL DEFAULT 0 CHECK (so_luong_xuat >= 0),
  ghi_chu TEXT DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS bien_dong_kho_chi_tiet_mua_uq ON bien_dong_kho (ma_chi_tiet_mua) WHERE ma_chi_tiet_mua IS NOT NULL;
CREATE INDEX IF NOT EXISTS bien_dong_kho_user_idx ON bien_dong_kho (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS bien_dong_kho_ma_lo_idx ON bien_dong_kho (ma_lo) WHERE ma_lo IS NOT NULL;

CREATE TABLE IF NOT EXISTS food_minimum_stock (
  user_id TEXT NOT NULL,
  thuc_pham_id TEXT NOT NULL,
  ton_kho_toi_thieu NUMERIC NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  PRIMARY KEY (user_id, thuc_pham_id)
);

-- ----------------------------------------------------------------------------
-- 4. DANH SÁCH MUA SẮM (MOD-02)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS danh_sach_mua (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id TEXT NOT NULL,
  ten TEXT NOT NULL,
  ghi_chu TEXT,
  trang_thai TEXT NOT NULL DEFAULT 'OPEN',
  ngay_hoan_tat TIMESTAMPTZ,
  so_luong_muc INT NOT NULL DEFAULT 0,
  so_luong_da_mua_count INT NOT NULL DEFAULT 0,
  so_luong_da_dong_bo_count INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS danh_sach_mua_user_idx ON danh_sach_mua (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chi_tiet_mua (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  danh_sach_id UUID NOT NULL REFERENCES danh_sach_mua(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL,
  thuc_pham_id TEXT NOT NULL,
  ten_thuc_pham TEXT NOT NULL,
  ma_don_vi TEXT,
  don_vi TEXT DEFAULT 'phần',
  ma_danh_muc TEXT,
  ten_danh_muc TEXT,
  so_luong_can NUMERIC NOT NULL CHECK (so_luong_can > 0),
  so_luong_da_mua NUMERIC NOT NULL DEFAULT 0 CHECK (so_luong_da_mua >= 0),
  da_mua BOOLEAN NOT NULL DEFAULT FALSE,
  da_dong_bo_kho BOOLEAN NOT NULL DEFAULT FALSE,
  han_su_dung DATE,
  ma_vi_tri TEXT,
  ten_vi_tri TEXT,
  ngay_nhap TIMESTAMPTZ,
  ngay_dong_bo TIMESTAMPTZ,
  ghi_chu TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS chi_tiet_mua_list_idx ON chi_tiet_mua (danh_sach_id, da_dong_bo_kho);

-- ----------------------------------------------------------------------------
-- 5. CÔNG THỨC NẤU ĂN (MOD-03)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cong_thuc (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ma_tac_gia TEXT NOT NULL,
  ten TEXT NOT NULL,
  mo_ta TEXT,
  hinh_anh TEXT,
  khau_phan INT NOT NULL DEFAULT 2 CHECK (khau_phan > 0),
  thoi_gian_nau INT NOT NULL DEFAULT 30 CHECK (thoi_gian_nau > 0),
  loai TEXT NOT NULL DEFAULT 'USER',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE cong_thuc
  ADD COLUMN IF NOT EXISTS pham_vi_hien_thi TEXT NOT NULL DEFAULT 'PRIVATE';

CREATE TABLE IF NOT EXISTS nguyen_lieu_cong_thuc (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cong_thuc_id UUID NOT NULL REFERENCES cong_thuc(id) ON DELETE CASCADE,
  thuc_pham_id TEXT NOT NULL,
  ten_thuc_pham TEXT NOT NULL,
  don_vi_id TEXT NOT NULL,
  ky_hieu_don_vi TEXT NOT NULL,
  so_luong_co_so NUMERIC NOT NULL CHECK (so_luong_co_so > 0)
);
CREATE INDEX IF NOT EXISTS nguyen_lieu_cong_thuc_recipe_idx ON nguyen_lieu_cong_thuc (cong_thuc_id);

CREATE TABLE IF NOT EXISTS cong_thuc_da_luu (
  user_id TEXT NOT NULL,
  cong_thuc_id UUID NOT NULL REFERENCES cong_thuc(id) ON DELETE CASCADE,
  saved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, cong_thuc_id)
);

-- ----------------------------------------------------------------------------
-- 6. KẾ HOẠCH BỮA ĂN & THÔNG BÁO (MOD-04)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS meals (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  ngay_an DATE NOT NULL,
  buoi TEXT NOT NULL,
  trang_thai TEXT NOT NULL DEFAULT 'PLANNED',
  gio_nhac TIMESTAMPTZ,
  hoan_thanh_luc TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS meals_user_date_slot_uq ON meals (user_id, ngay_an, buoi);
CREATE INDEX IF NOT EXISTS meals_user_date_idx ON meals (user_id, ngay_an);

CREATE TABLE IF NOT EXISTS meal_items (
  id TEXT PRIMARY KEY,
  meal_id TEXT NOT NULL REFERENCES meals(id) ON DELETE CASCADE,
  loai TEXT NOT NULL CHECK (loai IN ('RECIPE', 'FOOD')),
  tham_chieu_id TEXT NOT NULL,
  ten TEXT NOT NULL,
  so_luong NUMERIC NOT NULL CHECK (so_luong > 0),
  don_vi_id TEXT
);
CREATE INDEX IF NOT EXISTS meal_items_meal_idx ON meal_items (meal_id);

CREATE TABLE IF NOT EXISTS thong_bao (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  meal_id TEXT,
  loai TEXT NOT NULL DEFAULT 'MEAL_REMINDER',
  noi_dung TEXT NOT NULL,
  thoi_diem_gui TIMESTAMPTZ NOT NULL,
  da_doc BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS thong_bao_user_idx ON thong_bao (user_id, loai);

-- ----------------------------------------------------------------------------
-- 7. CÁC HÀM PL/pgSQL GIAO DỊCH NGUYÊN TỬ (ACID)
-- ----------------------------------------------------------------------------

-- (A) Hoàn thành bữa ăn + Trừ kho FEFO nguyên tử
CREATE OR REPLACE FUNCTION complete_meal_fefo(
  p_user_id TEXT,
  p_meal_id TEXT,
  p_items   JSONB,
  p_today   DATE DEFAULT CURRENT_DATE
) RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  v_status    TEXT;
  v_req       RECORD;
  v_available NUMERIC;
  v_take      NUMERIC;
  v_need      NUMERIC;
  v_batch     RECORD;
  v_deducted  INT := 0;
BEGIN
  SELECT trang_thai INTO v_status
    FROM meals WHERE id = p_meal_id AND user_id = p_user_id
    FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'MEAL_NOT_FOUND';
  END IF;
  IF v_status = 'COMPLETED' THEN
    RETURN jsonb_build_object('status', 'ALREADY_COMPLETED', 'deducted_batches', 0);
  END IF;
  IF v_status = 'CANCELLED' THEN
    RAISE EXCEPTION 'MEAL_CANCELLED';
  END IF;

  FOR v_req IN
    SELECT
      elem->>'food_id'                                AS food_id,
      COALESCE(MAX(elem->>'food_name'), elem->>'food_id') AS food_name,
      COALESCE(MAX(elem->>'meal_item_id'), '')        AS meal_item_id,
      SUM((elem->>'qty')::NUMERIC)                    AS total_qty
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) AS elem
    WHERE (elem->>'food_id') IS NOT NULL
      AND COALESCE((elem->>'qty')::NUMERIC, 0) > 0
    GROUP BY elem->>'food_id'
  LOOP
    PERFORM 1 FROM lo_thuc_pham
      WHERE user_id = p_user_id AND thuc_pham_id = v_req.food_id
        AND so_luong > 0
        AND (ngay_het_han IS NULL OR ngay_het_han >= p_today)
      FOR UPDATE;

    SELECT COALESCE(SUM(so_luong), 0) INTO v_available
      FROM lo_thuc_pham
      WHERE user_id = p_user_id AND thuc_pham_id = v_req.food_id
        AND so_luong > 0
        AND (ngay_het_han IS NULL OR ngay_het_han >= p_today);

    IF v_available < v_req.total_qty THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK: % (can %, con %)',
        v_req.food_name, v_req.total_qty, v_available;
    END IF;
  END LOOP;

  FOR v_req IN
    SELECT
      elem->>'food_id'                                AS food_id,
      COALESCE(MAX(elem->>'food_name'), elem->>'food_id') AS food_name,
      COALESCE(MAX(elem->>'meal_item_id'), '')        AS meal_item_id,
      SUM((elem->>'qty')::NUMERIC)                    AS total_qty
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) AS elem
    WHERE (elem->>'food_id') IS NOT NULL
      AND COALESCE((elem->>'qty')::NUMERIC, 0) > 0
    GROUP BY elem->>'food_id'
  LOOP
    v_need := v_req.total_qty;

    FOR v_batch IN
      SELECT id, so_luong FROM lo_thuc_pham
       WHERE user_id = p_user_id AND thuc_pham_id = v_req.food_id
         AND so_luong > 0
         AND (ngay_het_han IS NULL OR ngay_het_han >= p_today)
       ORDER BY ngay_het_han ASC NULLS LAST, created_at ASC
    LOOP
      EXIT WHEN v_need <= 0;
      v_take := LEAST(v_batch.so_luong, v_need);

      UPDATE lo_thuc_pham SET so_luong = so_luong - v_take WHERE id = v_batch.id;

      INSERT INTO bien_dong_kho
        (user_id, thuc_pham_id, ten_thuc_pham, loai_bien_dong,
         so_luong_nhap, so_luong_xuat, ma_lo, ghi_chu)
      VALUES
        (p_user_id, v_req.food_id, v_req.food_name, 'CONSUME',
         0, v_take, v_batch.id,
         format('Tieu thu bua an %s | lo %s | mon %s',
                p_meal_id, v_batch.id, v_req.meal_item_id));

      v_need     := v_need - v_take;
      v_deducted := v_deducted + 1;
    END LOOP;

    IF v_need > 0 THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK: % (thieu %)', v_req.food_name, v_need;
    END IF;
  END LOOP;

  UPDATE meals
     SET trang_thai = 'COMPLETED', hoan_thanh_luc = NOW(), gio_nhac = NULL
   WHERE id = p_meal_id;

  DELETE FROM thong_bao WHERE meal_id = p_meal_id AND loai = 'MEAL_REMINDER';

  RETURN jsonb_build_object('status', 'COMPLETED', 'deducted_batches', v_deducted);
END;
$$;

-- (B) Dời lịch bữa ăn nguyên tử
CREATE OR REPLACE FUNCTION reschedule_meal_atomic(
  p_user_id     TEXT,
  p_old_meal_id TEXT,
  p_new_meal_id TEXT,
  p_new_date    DATE,
  p_new_slot    TEXT
) RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  v_src RECORD;
  v_dst RECORD;
BEGIN
  SELECT * INTO v_src FROM meals
   WHERE id = p_old_meal_id AND user_id = p_user_id
   FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'MEAL_NOT_FOUND'; END IF;
  IF v_src.trang_thai = 'COMPLETED' THEN RAISE EXCEPTION 'MEAL_ALREADY_COMPLETED'; END IF;
  IF v_src.trang_thai = 'CANCELLED' THEN RAISE EXCEPTION 'MEAL_CANCELLED'; END IF;

  IF p_old_meal_id = p_new_meal_id THEN
    RETURN to_jsonb(v_src);
  END IF;

  SELECT * INTO v_dst FROM meals
   WHERE id = p_new_meal_id AND user_id = p_user_id
   FOR UPDATE;

  IF FOUND AND v_dst.trang_thai <> 'CANCELLED' THEN
    RAISE EXCEPTION 'MEAL_SLOT_CONFLICT';
  END IF;

  INSERT INTO meals (id, user_id, ngay_an, buoi, trang_thai, gio_nhac, hoan_thanh_luc)
  VALUES (p_new_meal_id, p_user_id, p_new_date, p_new_slot, 'PLANNED', v_src.gio_nhac, NULL)
  ON CONFLICT (id) DO UPDATE
     SET ngay_an = EXCLUDED.ngay_an,
         buoi = EXCLUDED.buoi,
         trang_thai = 'PLANNED',
         gio_nhac = EXCLUDED.gio_nhac,
         hoan_thanh_luc = NULL;

  DELETE FROM meal_items WHERE meal_id = p_new_meal_id;
  UPDATE meal_items SET meal_id = p_new_meal_id WHERE meal_id = p_old_meal_id;
  DELETE FROM meals WHERE id = p_old_meal_id;

  SELECT * INTO v_dst FROM meals WHERE id = p_new_meal_id;
  RETURN to_jsonb(v_dst);
END;
$$;

-- (C) Đồng bộ danh sách mua sắm vào kho nguyên tử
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
  SELECT * INTO v_list
    FROM danh_sach_mua
   WHERE id = p_list_id AND user_id = p_user_id
   FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'SHOPPING_LIST_NOT_FOUND'; END IF;

  PERFORM 1 FROM chi_tiet_mua WHERE danh_sach_id = p_list_id AND user_id = p_user_id FOR UPDATE;

  FOR v_item IN
    SELECT * FROM chi_tiet_mua
     WHERE danh_sach_id = p_list_id AND user_id = p_user_id
       AND da_mua = TRUE AND da_dong_bo_kho = FALSE
       AND COALESCE(so_luong_da_mua, 0) > 0
       AND han_su_dung IS NOT NULL AND COALESCE(TRIM(ma_vi_tri), '') <> ''
     ORDER BY created_at ASC
  LOOP
    INSERT INTO thuc_pham_global (id, ten, ten_danh_muc, don_vi_co_so)
    VALUES (
      COALESCE(NULLIF(TRIM(v_item.thuc_pham_id), ''), 'food_' || v_item.id::TEXT),
      v_item.ten_thuc_pham,
      COALESCE(NULLIF(TRIM(v_item.ten_danh_muc), ''), 'Khác'),
      COALESCE(NULLIF(TRIM(v_item.ma_don_vi), ''), NULLIF(TRIM(v_item.don_vi), ''), 'unit_cai')
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO lo_thuc_pham (user_id, thuc_pham_id, ten_thuc_pham, so_luong, don_vi, ngay_het_han, vi_tri, ghi_chu, created_at)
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

    INSERT INTO bien_dong_kho (user_id, thuc_pham_id, ten_thuc_pham, ma_lo, ma_chi_tiet_mua, loai_bien_dong, so_luong_nhap, so_luong_xuat, ghi_chu, created_at)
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

    UPDATE chi_tiet_mua
       SET da_dong_bo_kho = TRUE, ngay_dong_bo = NOW(), ngay_nhap = COALESCE(ngay_nhap, NOW())
     WHERE id = v_item.id;

    v_synced_count := v_synced_count + 1;
    v_synced_ids   := v_synced_ids || to_jsonb(v_item.id::TEXT);
  END LOOP;

  SELECT COUNT(*), COUNT(*) FILTER (WHERE da_mua = TRUE), COUNT(*) FILTER (WHERE da_dong_bo_kho = TRUE), COUNT(*) FILTER (WHERE da_dong_bo_kho = FALSE)
    INTO v_total_items, v_bought_items, v_synced_items, v_remaining_unsync
    FROM chi_tiet_mua WHERE danh_sach_id = p_list_id AND user_id = p_user_id;

  IF v_synced_count = 0 THEN
    RETURN jsonb_build_object(
      'status', 'ALREADY_SYNCED', 'synced_count', 0,
      'retained_count', v_remaining_unsync,
      'is_list_completed', (v_list.trang_thai = 'COMPLETED'),
      'synced_item_ids', '[]'::jsonb
    );
  END IF;

  v_should_complete := (v_remaining_unsync = 0) OR p_complete_if_unbought;

  UPDATE danh_sach_mua
     SET trang_thai = CASE WHEN v_should_complete THEN 'COMPLETED' ELSE 'OPEN' END,
         ngay_hoan_tat = CASE WHEN v_should_complete THEN COALESCE(ngay_hoan_tat, NOW()) ELSE ngay_hoan_tat END,
         so_luong_muc = v_total_items,
         so_luong_da_mua_count = v_bought_items,
         so_luong_da_dong_bo_count = v_synced_items,
         updated_at = NOW()
   WHERE id = p_list_id;

  RETURN jsonb_build_object(
    'status', 'SYNCED', 'synced_count', v_synced_count,
    'retained_count', v_remaining_unsync,
    'is_list_completed', v_should_complete,
    'synced_item_ids', v_synced_ids
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. NẠP DỮ LIỆU MẪU (DEMO ACCOUNTS, ĐƠN VỊ, THỰC PHẨM, CÔNG THỨC, KHO)
-- ----------------------------------------------------------------------------
INSERT INTO accounts (uid, email, password, display_name, email_verified) VALUES
  ('Z156wl6hA7awaE2F2I04uu9n6Hl1', 'khoi@gmail.com', '123456', 'Hồ Nguyên Khởi', TRUE),
  ('h9Y4TMhG6KN7JqpUqdO6dXVw2Fr1', 'honguyenkhoi2710@gmail.com', 'toilahnk2710', 'Hồ Nguyên Khởi 23CT2', TRUE),
  ('Qc9BCiRH5ib3OrMsfdTNSLy4yEA3', 'tester@gmail.com', '123456', 'Tài khoản Kiểm thử', TRUE)
ON CONFLICT (uid) DO UPDATE SET
  email = EXCLUDED.email, display_name = EXCLUDED.display_name;

INSERT INTO user_profiles (id, email, display_name, email_verified)
SELECT uid, email, display_name, email_verified FROM accounts
ON CONFLICT (id) DO UPDATE SET
  email = EXCLUDED.email, display_name = EXCLUDED.display_name;

INSERT INTO don_vi (id, ten, ky_hieu, nhom_do_luong, he_so_quy_doi) VALUES
  ('unit_g', 'Gram', 'g', 'MASS', 1.0),
  ('unit_kg', 'Kilogram', 'kg', 'MASS', 1000.0),
  ('unit_mg', 'Miligram', 'mg', 'MASS', 0.001),
  ('unit_ml', 'Mililit', 'ml', 'VOLUME', 1.0),
  ('unit_l', 'Lít', 'l', 'VOLUME', 1000.0),
  ('unit_qua', 'Quả', 'quả', 'COUNT', 1.0),
  ('unit_goi', 'Gói', 'gói', 'COUNT', 1.0),
  ('unit_hop', 'Hộp', 'hộp', 'COUNT', 1.0),
  ('unit_chail', 'Chai', 'chai', 'COUNT', 1.0)
ON CONFLICT (id) DO UPDATE SET
  ten = EXCLUDED.ten, ky_hieu = EXCLUDED.ky_hieu, nhom_do_luong = EXCLUDED.nhom_do_luong, he_so_quy_doi = EXCLUDED.he_so_quy_doi;

INSERT INTO thuc_pham_global (id, ten, ten_danh_muc, don_vi_co_so, ton_kho_toi_thieu) VALUES
  ('food_thit_bo', 'Thịt bò tươi', 'Thịt & Hải sản', 'unit_g', 500),
  ('food_thit_heo', 'Thịt heo nạc dăm', 'Thịt & Hải sản', 'unit_g', 300),
  ('food_trung_ga', 'Trứng gà công nghiệp', 'Trứng & Sữa', 'unit_qua', 6),
  ('food_gao_st25', 'Gạo thơm ST25', 'Lương thực khô', 'unit_kg', 2),
  ('food_ca_chua', 'Cà chua Đà Lạt', 'Rau củ quả', 'unit_g', 200),
  ('food_hanh_la', 'Hành lá', 'Gia vị & Rau thơm', 'unit_g', 50),
  ('food_nuoc_mam', 'Nước mắm cá cơm', 'Gia vị & Rau thơm', 'unit_ml', 100),
  ('food_dau_an', 'Dầu ăn thực vật', 'Gia vị & Rau thơm', 'unit_ml', 200),
  ('food_banh_pho', 'Bánh phở tươi', 'Lương thực khô', 'unit_g', 500),
  ('food_ca_loc', 'Cá lóc đồng', 'Thịt & Hải sản', 'unit_g', 400)
ON CONFLICT (id) DO UPDATE SET
  ten = EXCLUDED.ten, ten_danh_muc = EXCLUDED.ten_danh_muc, don_vi_co_so = EXCLUDED.don_vi_co_so;

INSERT INTO cong_thuc (id, ma_tac_gia, ten, mo_ta, khau_phan, thoi_gian_nau, loai) VALUES
  ('a1b2c3d4-0001-4000-8000-000000000001', 'system', 'Phở bò tái truyền thống', 'Phở bò thơm ngon, đậm đà hương vị gia truyền.', 2, 45, 'SYSTEM'),
  ('a1b2c3d4-0002-4000-8000-000000000002', 'system', 'Trứng chiên thịt bằm', 'Món ăn gia đình nhanh gọn, giàu dinh dưỡng và dễ làm.', 2, 15, 'SYSTEM'),
  ('a1b2c3d4-0003-4000-8000-000000000003', 'system', 'Canh chua cá lóc Nam Bộ', 'Vị chua thanh mát từ cà chua và me, ngọt thịt cá lóc đồng.', 3, 30, 'SYSTEM'),
  ('a1b2c3d4-0004-4000-8000-000000000004', 'system', 'Thịt heo xào hành cà chua', 'Món mặn ăn kèm cơm trắng đậm vị đưa cơm.', 2, 20, 'SYSTEM')
ON CONFLICT (id) DO UPDATE SET
  ten = EXCLUDED.ten, mo_ta = EXCLUDED.mo_ta, khau_phan = EXCLUDED.khau_phan, thoi_gian_nau = EXCLUDED.thoi_gian_nau;

DELETE FROM nguyen_lieu_cong_thuc WHERE cong_thuc_id IN (
  'a1b2c3d4-0001-4000-8000-000000000001',
  'a1b2c3d4-0002-4000-8000-000000000002',
  'a1b2c3d4-0003-4000-8000-000000000003',
  'a1b2c3d4-0004-4000-8000-000000000004'
);

INSERT INTO nguyen_lieu_cong_thuc (cong_thuc_id, thuc_pham_id, ten_thuc_pham, don_vi_id, ky_hieu_don_vi, so_luong_co_so) VALUES
  ('a1b2c3d4-0001-4000-8000-000000000001', 'food_thit_bo', 'Thịt bò tươi', 'unit_g', 'g', 300),
  ('a1b2c3d4-0001-4000-8000-000000000001', 'food_banh_pho', 'Bánh phở tươi', 'unit_g', 'g', 400),
  ('a1b2c3d4-0001-4000-8000-000000000001', 'food_hanh_la', 'Hành lá', 'unit_g', 'g', 30),
  ('a1b2c3d4-0002-4000-8000-000000000002', 'food_trung_ga', 'Trứng gà công nghiệp', 'unit_qua', 'quả', 4),
  ('a1b2c3d4-0002-4000-8000-000000000002', 'food_thit_heo', 'Thịt heo nạc dăm', 'unit_g', 'g', 150),
  ('a1b2c3d4-0002-4000-8000-000000000002', 'food_hanh_la', 'Hành lá', 'unit_g', 'g', 20),
  ('a1b2c3d4-0002-4000-8000-000000000002', 'food_nuoc_mam', 'Nước mắm cá cơm', 'unit_ml', 'ml', 15),
  ('a1b2c3d4-0003-4000-8000-000000000003', 'food_ca_loc', 'Cá lóc đồng', 'unit_g', 'g', 400),
  ('a1b2c3d4-0003-4000-8000-000000000003', 'food_ca_chua', 'Cà chua Đà Lạt', 'unit_g', 'g', 150),
  ('a1b2c3d4-0003-4000-8000-000000000003', 'food_nuoc_mam', 'Nước mắm cá cơm', 'unit_ml', 'ml', 20),
  ('a1b2c3d4-0004-4000-8000-000000000004', 'food_thit_heo', 'Thịt heo nạc dăm', 'unit_g', 'g', 250),
  ('a1b2c3d4-0004-4000-8000-000000000004', 'food_ca_chua', 'Cà chua Đà Lạt', 'unit_g', 'g', 100),
  ('a1b2c3d4-0004-4000-8000-000000000004', 'food_hanh_la', 'Hành lá', 'unit_g', 'g', 20),
  ('a1b2c3d4-0004-4000-8000-000000000004', 'food_dau_an', 'Dầu ăn thực vật', 'unit_ml', 'ml', 20);

DO $$
DECLARE v_uid TEXT;
BEGIN
  FOREACH v_uid IN ARRAY ARRAY['Z156wl6hA7awaE2F2I04uu9n6Hl1', 'h9Y4TMhG6KN7JqpUqdO6dXVw2Fr1', 'Qc9BCiRH5ib3OrMsfdTNSLy4yEA3']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM vi_tri_luu_tru WHERE user_id = v_uid) THEN
      INSERT INTO vi_tri_luu_tru (user_id, ten, mo_ta) VALUES
        (v_uid, 'Ngăn mát tủ lạnh', 'Nhiệt độ 2°C - 5°C'),
        (v_uid, 'Ngăn đông', 'Cấp đông thịt cá dài ngày'),
        (v_uid, 'Kệ bếp / Tủ khô', 'Đồ khô, gạo, gia vị');
    END IF;

    IF NOT EXISTS (SELECT 1 FROM lo_thuc_pham WHERE user_id = v_uid) THEN
      INSERT INTO lo_thuc_pham (user_id, thuc_pham_id, ten_thuc_pham, so_luong, don_vi, ngay_het_han, vi_tri, ghi_chu) VALUES
        (v_uid, 'food_thit_bo', 'Thịt bò tươi', 200, 'g', CURRENT_DATE + 2, 'Ngăn mát tủ lạnh', 'Lô cận hạn (demo FEFO trừ trước)'),
        (v_uid, 'food_thit_bo', 'Thịt bò tươi', 500, 'g', CURRENT_DATE + 20, 'Ngăn đông', 'Lô hạn xa (demo FEFO trừ sau)'),
        (v_uid, 'food_banh_pho', 'Bánh phở tươi', 600, 'g', CURRENT_DATE + 3, 'Ngăn mát tủ lạnh', 'Đủ nấu Phở bò'),
        (v_uid, 'food_trung_ga', 'Trứng gà công nghiệp', 10, 'quả', CURRENT_DATE + 12, 'Ngăn mát tủ lạnh', 'Dữ liệu mẫu'),
        (v_uid, 'food_thit_heo', 'Thịt heo nạc dăm', 400, 'g', CURRENT_DATE + 5, 'Ngăn mát tủ lạnh', 'Dữ liệu mẫu'),
        (v_uid, 'food_hanh_la', 'Hành lá', 100, 'g', CURRENT_DATE + 4, 'Ngăn mát tủ lạnh', 'Dữ liệu mẫu'),
        (v_uid, 'food_ca_chua', 'Cà chua Đà Lạt', 350, 'g', CURRENT_DATE + 6, 'Ngăn mát tủ lạnh', 'Dữ liệu mẫu'),
        (v_uid, 'food_nuoc_mam', 'Nước mắm cá cơm', 500, 'ml', CURRENT_DATE + 180, 'Kệ bếp / Tủ khô', 'Dữ liệu mẫu');

      INSERT INTO bien_dong_kho (user_id, thuc_pham_id, ten_thuc_pham, loai_bien_dong, so_luong_nhap, so_luong_xuat, ghi_chu) VALUES
        (v_uid, 'food_thit_bo', 'Thịt bò tươi', 'IMPORT', 200, 0, 'Khởi tạo dữ liệu mẫu (cận hạn)'),
        (v_uid, 'food_thit_bo', 'Thịt bò tươi', 'IMPORT', 500, 0, 'Khởi tạo dữ liệu mẫu (ngăn đông)'),
        (v_uid, 'food_banh_pho', 'Bánh phở tươi', 'IMPORT', 600, 0, 'Khởi tạo dữ liệu mẫu'),
        (v_uid, 'food_trung_ga', 'Trứng gà công nghiệp', 'IMPORT', 10, 0, 'Khởi tạo dữ liệu mẫu'),
        (v_uid, 'food_thit_heo', 'Thịt heo nạc dăm', 'IMPORT', 400, 0, 'Khởi tạo dữ liệu mẫu'),
        (v_uid, 'food_hanh_la', 'Hành lá', 'IMPORT', 100, 0, 'Khởi tạo dữ liệu mẫu'),
        (v_uid, 'food_ca_chua', 'Cà chua Đà Lạt', 'IMPORT', 350, 0, 'Khởi tạo dữ liệu mẫu'),
        (v_uid, 'food_nuoc_mam', 'Nước mắm cá cơm', 'IMPORT', 500, 0, 'Khởi tạo dữ liệu mẫu');
    END IF;
  END LOOP;
END $$;
