-- ════════════════════════════════════════════════════════════════════
-- MOD-04 · Kế hoạch bữa ăn — Supabase (PostgreSQL)
-- Khớp Hợp đồng tích hợp AUDIT_REPORTS/09_TEAM_INTEGRATION_CONTRACTS.md
-- Chạy SAU schema chung trong SPRINT_FINAL.md (khuyến nghị chạy cùng mod02_shopping.sql).
-- File idempotent: chạy lại nhiều lần không lỗi.
-- ════════════════════════════════════════════════════════════════════

-- 0. Đảm bảo cột dùng chung với MOD-01/MOD-02 tồn tại -----------------
ALTER TABLE don_vi ADD COLUMN IF NOT EXISTS he_so_quy_doi NUMERIC DEFAULT 1.0;
ALTER TABLE bien_dong_kho ADD COLUMN IF NOT EXISTS ma_lo UUID;
ALTER TABLE bien_dong_kho ADD COLUMN IF NOT EXISTS ma_chi_tiet_mua UUID;

-- 1. Ràng buộc nghiệp vụ cho bảng meals / meal_items -----------------
CREATE UNIQUE INDEX IF NOT EXISTS meals_user_date_slot_uq
  ON meals (user_id, ngay_an, buoi);
CREATE INDEX IF NOT EXISTS meals_user_date_idx ON meals (user_id, ngay_an);
CREATE INDEX IF NOT EXISTS meal_items_meal_idx ON meal_items (meal_id);

DO $$ BEGIN
  ALTER TABLE meal_items ADD CONSTRAINT meal_items_so_luong_pos CHECK (so_luong > 0);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 2. Bảng thông báo nhắc bữa ăn (in-app reminder) ------------------
CREATE TABLE IF NOT EXISTS thong_bao (
  id TEXT PRIMARY KEY,                -- 'meal_reminder_{userId}_{mealId}'
  user_id TEXT NOT NULL,
  meal_id TEXT,
  loai TEXT NOT NULL DEFAULT 'MEAL_REMINDER',
  noi_dung TEXT NOT NULL,
  thoi_diem_gui TIMESTAMPTZ NOT NULL,
  da_doc BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS thong_bao_user_idx ON thong_bao (user_id, loai);

-- 3. Hoàn thành bữa ăn + trừ kho FEFO NGUYÊN TỬ ---------------------
-- Chạy trọn trong 1 transaction PostgreSQL:
--  - Gom tổng định lượng theo food_id (GROUP BY)
--  - Khóa dòng meals & các lô lo_thuc_pham (FOR UPDATE)
--  - All-or-nothing (TC-09): thiếu bất kỳ nguyên liệu nào -> RAISE EXCEPTION -> rollback
--  - Idempotency (TC-10): đã COMPLETED -> trả ALREADY_COMPLETED
--  - FEFO (TC-11): hạn gần nhất trước, cùng hạn nhập trước trừ trước
--  - Sổ cái bien_dong_kho: ghi đủ ma_lo, loai_bien_dong = 'CONSUME', nhap = 0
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
  -- (a) Khóa dòng bữa ăn -> chống hoàn thành trùng từ 2 thiết bị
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

  -- (b) Gom nhu cầu theo food_id & kiểm tra đủ hàng (All-or-nothing, TC-09)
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

  -- (c) Trừ kho theo FEFO: hạn gần nhất trước, cùng hạn nhập trước (TC-11)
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

  -- (d) Đánh dấu hoàn thành + xóa nhắc trong app
  UPDATE meals
     SET trang_thai = 'COMPLETED', hoan_thanh_luc = NOW(), gio_nhac = NULL
   WHERE id = p_meal_id;

  DELETE FROM thong_bao WHERE meal_id = p_meal_id AND loai = 'MEAL_REMINDER';

  RETURN jsonb_build_object('status', 'COMPLETED', 'deducted_batches', v_deducted);
END;
$$;

GRANT EXECUTE ON FUNCTION complete_meal_fefo(TEXT, TEXT, JSONB, DATE) TO anon, authenticated;

-- 4. Dời lịch bữa ăn NGUYÊN TỬ (MPL-BUG-008) -------------------------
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

  IF NOT FOUND THEN
    RAISE EXCEPTION 'MEAL_NOT_FOUND';
  END IF;
  IF v_src.trang_thai = 'COMPLETED' THEN
    RAISE EXCEPTION 'MEAL_ALREADY_COMPLETED';
  END IF;
  IF v_src.trang_thai = 'CANCELLED' THEN
    RAISE EXCEPTION 'MEAL_CANCELLED';
  END IF;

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

  -- Nếu đích là bữa đã từng hủy, xóa các món cũ còn sót trước khi chuyển món mới sang
  DELETE FROM meal_items WHERE meal_id = p_new_meal_id;
  UPDATE meal_items SET meal_id = p_new_meal_id WHERE meal_id = p_old_meal_id;
  DELETE FROM meals WHERE id = p_old_meal_id;

  SELECT * INTO v_dst FROM meals WHERE id = p_new_meal_id;
  RETURN to_jsonb(v_dst);
END;
$$;

GRANT EXECUTE ON FUNCTION reschedule_meal_atomic(TEXT, TEXT, TEXT, DATE, TEXT) TO anon, authenticated;

-- 5. Realtime cho lịch bữa ăn ----------------------------------------
DO $$ BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE meals;
EXCEPTION WHEN duplicate_object THEN NULL; WHEN undefined_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE meal_items;
EXCEPTION WHEN duplicate_object THEN NULL; WHEN undefined_object THEN NULL; END $$;
