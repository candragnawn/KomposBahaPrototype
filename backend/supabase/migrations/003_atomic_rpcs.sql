-- ============================================================================
-- GoBaha — 003_atomic_rpcs.sql
-- Target: Supabase PostgreSQL 15+
-- Seluruh operasi bisnis kritis dijalankan secara atomik (row locking FOR UPDATE
-- & advisory transaction lock) agar bebas race condition dan kebocoran izin.
-- Format respons konsisten: jsonb {"ok": true, ...} atau {"ok": false, "error": "..."}
-- ============================================================================

-- ─── Internal helpers (tidak bisa dipanggil langsung dari klien) ────────────

CREATE OR REPLACE FUNCTION public._notify_user(
  p_user_id uuid,
  p_title text,
  p_body text,
  p_type text DEFAULT 'info'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type)
  VALUES (p_user_id, p_title, p_body, p_type);
END;
$$;

CREATE OR REPLACE FUNCTION public._notify_role(
  p_role text,
  p_title text,
  p_body text,
  p_type text DEFAULT 'info'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.notifications (user_id, title, body, type)
  SELECT u.id, p_title, p_body, p_type
  FROM public.users u
  WHERE u.role = p_role AND u.is_active = true AND u.deleted_at IS NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public._generate_redemption_code()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text;
  v_bytes bytea;
  i integer;
BEGIN
  LOOP
    v_bytes := gen_random_bytes(4);
    v_code := 'TKR-';
    FOR i IN 0..3 LOOP
      v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, i) % length(v_alphabet)) + 1, 1);
    END LOOP;
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.redemptions r WHERE r.code = v_code);
  END LOOP;
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION public._refund_redemption_internal(
  p_redemption public.redemptions,
  p_description text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_warga public.users%ROWTYPE;
  v_new_balance integer;
BEGIN
  PERFORM set_config('app.bypass_user_guard', 'on', true);

  SELECT * INTO v_warga
  FROM public.users
  WHERE id = p_redemption.warga_id
  FOR UPDATE;

  IF FOUND AND v_warga.deleted_at IS NULL THEN
    v_new_balance := v_warga.points + p_redemption.price;
    UPDATE public.users
    SET points = v_new_balance
    WHERE id = v_warga.id;

    INSERT INTO public.ledger_entries (
      warga_id, description, delta, balance_after, type, ref_redemption_id
    ) VALUES (
      v_warga.id, p_description, p_redemption.price, v_new_balance, 'refund', p_redemption.id
    );

    PERFORM public._notify_user(
      v_warga.id,
      'Poin dikembalikan',
      p_description || '. ' || p_redemption.price::text || ' poin dikembalikan ke saldo Anda.',
      'points'
    );
  END IF;

  -- Kembalikan stok hadiah secara atomik.
  UPDATE public.rewards
  SET stock = stock + 1
  WHERE id = p_redemption.reward_id;
END;
$$;

REVOKE ALL ON FUNCTION public._notify_user(uuid, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._notify_role(text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._generate_redemption_code() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._refund_redemption_internal(public.redemptions, text) FROM PUBLIC, anon, authenticated;

-- ─── 1. create_pickup_order ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.create_pickup_order(
  p_estimated_kg numeric,
  p_pickup_date date,
  p_time_slot text,
  p_address text,
  p_notes text DEFAULT '',
  p_photo_warga text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_warga public.users%ROWTYPE;
  v_settings public.app_settings%ROWTYPE;
  v_now_local timestamp := timezone('Asia/Makassar', now());
  v_active_count integer;
  v_booked_kg numeric;
  v_remaining numeric;
  v_code text;
  v_order public.pickup_orders%ROWTYPE;
  v_msg text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_warga
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND OR v_warga.role <> 'warga' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya warga yang dapat menyetor kompos.');
  END IF;

  IF p_estimated_kg IS NULL OR p_estimated_kg < 1 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Berat minimal 1 kg.');
  END IF;
  IF p_estimated_kg > 100 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Berat maksimal 100 kg per setoran.');
  END IF;
  IF p_photo_warga IS NULL OR trim(p_photo_warga) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Foto kompos wajib ditambahkan.');
  END IF;
  IF p_address IS NULL OR trim(p_address) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Alamat penjemputan wajib diisi.');
  END IF;
  IF p_time_slot IS NULL OR trim(p_time_slot) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pilih jam penjemputan.');
  END IF;

  SELECT * INTO v_settings FROM public.app_settings WHERE id = 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pengaturan layanan belum siap.');
  END IF;

  IF NOT (p_time_slot = ANY(v_settings.time_slots)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Jam penjemputan tidak tersedia.');
  END IF;

  IF p_pickup_date IS NULL OR p_pickup_date < v_now_local::date THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tanggal penjemputan tidak valid.');
  END IF;
  IF p_pickup_date = v_now_local::date AND EXTRACT(HOUR FROM v_now_local) >= 12 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pendaftaran hari ini ditutup pukul 12.00 WITA. Silakan pilih besok.');
  END IF;
  IF NOT (EXTRACT(ISODOW FROM p_pickup_date)::smallint = ANY(v_settings.service_days)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tanggal tersebut bukan hari layanan.');
  END IF;

  -- Kunci kuota tanggal ini dalam transaksi agar tidak oversubscribed.
  PERFORM pg_advisory_xact_lock(hashtext('gobaha_quota:' || p_pickup_date::text));

  SELECT count(*) INTO v_active_count
  FROM public.pickup_orders
  WHERE warga_id = v_uid
    AND status IN ('menunggu', 'ditugaskan', 'dijemput', 'diantar');

  IF v_active_count >= v_settings.max_active_orders THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Anda masih punya ' || v_active_count || ' setoran yang berjalan. Tunggu hingga selesai sebelum membuat setoran baru.'
    );
  END IF;

  SELECT COALESCE(sum(COALESCE(official_kg, estimated_kg)), 0) INTO v_booked_kg
  FROM public.pickup_orders
  WHERE pickup_date = p_pickup_date
    AND status NOT IN ('dibatalkan', 'gagal', 'ditolak');

  v_remaining := GREATEST(v_settings.daily_quota_kg - v_booked_kg, 0);
  IF p_estimated_kg > v_remaining THEN
    IF v_remaining <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Kuota TPS 3R pada tanggal ini sudah penuh. Silakan pilih tanggal lain.');
    END IF;
    RETURN jsonb_build_object('ok', false, 'error', 'Kuota tanggal ini tinggal ' || round(v_remaining, 1)::text || ' kg. Kurangi berat atau pilih tanggal lain.');
  END IF;

  v_code := 'KB-' || lpad(nextval('public.pickup_order_code_seq')::text, 4, '0');

  INSERT INTO public.pickup_orders (
    code, warga_id, warga_name, warga_phone, banjar, address,
    estimated_kg, pickup_date, time_slot, notes, photo_warga, status
  ) VALUES (
    v_code, v_warga.id, v_warga.name, v_warga.phone, v_warga.banjar, trim(p_address),
    p_estimated_kg, p_pickup_date, p_time_slot, trim(COALESCE(p_notes, '')), trim(p_photo_warga), 'menunggu'
  )
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_logs (order_id, status, actor_id, actor)
  VALUES (v_order.id, 'menunggu', v_warga.id, v_warga.name);

  v_msg := v_warga.name || ' (Banjar ' || v_warga.banjar || ') menyetor ±' ||
           round(p_estimated_kg, 1)::text || ' kg untuk ' || to_char(p_pickup_date, 'DD/MM/YYYY') || ', ' || p_time_slot || '.';
  PERFORM public._notify_role('tps', 'Setoran baru ' || v_code, v_msg, 'order');
  PERFORM public._notify_role('admin', 'Setoran baru ' || v_code, v_msg, 'order');

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_order));
END;
$$;

-- ─── 2. cancel_pickup_order ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.cancel_pickup_order(
  p_order_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_order public.pickup_orders%ROWTYPE;
  v_is_owner boolean;
  v_reason text := trim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Akun tidak aktif.');
  END IF;

  SELECT * INTO v_order
  FROM public.pickup_orders
  WHERE id = p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data setoran tidak ditemukan.');
  END IF;

  IF v_order.status NOT IN ('menunggu', 'ditugaskan') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Setoran yang sudah dijemput tidak bisa dibatalkan.');
  END IF;

  v_is_owner := v_order.warga_id = v_uid;
  IF NOT v_is_owner AND v_actor.role NOT IN ('admin', 'tps') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Anda tidak berhak membatalkan setoran ini.');
  END IF;

  UPDATE public.pickup_orders
  SET status = 'dibatalkan', cancel_reason = v_reason
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
  VALUES (v_order.id, 'dibatalkan', v_actor.id, v_actor.name, v_reason);

  IF v_order.driver_id IS NOT NULL THEN
    PERFORM public._notify_user(
      v_order.driver_id,
      'Tugas ' || v_order.code || ' dibatalkan',
      'Setoran ' || v_order.warga_name || ' dibatalkan: ' || v_reason,
      'order'
    );
  END IF;

  IF NOT v_is_owner THEN
    PERFORM public._notify_user(
      v_order.warga_id,
      'Setoran ' || v_order.code || ' dibatalkan',
      'Dibatalkan oleh ' || v_actor.role || ': ' || v_reason,
      'order'
    );
  ELSE
    PERFORM public._notify_role(
      'tps',
      'Setoran ' || v_order.code || ' dibatalkan warga',
      v_order.warga_name || ': ' || v_reason,
      'order'
    );
  END IF;

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_order));
END;
$$;

-- ─── 3. assign_order_driver ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.assign_order_driver(
  p_order_id uuid,
  p_driver_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_driver public.users%ROWTYPE;
  v_order public.pickup_orders%ROWTYPE;
  v_prev_driver uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role NOT IN ('tps', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Anda tidak berhak menugaskan driver.');
  END IF;

  SELECT * INTO v_driver
  FROM public.users
  WHERE id = p_driver_id AND role = 'driver' AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data driver tidak ditemukan.');
  END IF;
  IF NOT v_driver.is_active THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Driver ini sedang nonaktif.');
  END IF;

  SELECT * INTO v_order
  FROM public.pickup_orders
  WHERE id = p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data setoran tidak ditemukan.');
  END IF;

  IF v_order.status NOT IN ('menunggu', 'ditugaskan') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Setoran ini sudah tidak bisa ditugaskan ulang.');
  END IF;

  v_prev_driver := v_order.driver_id;

  UPDATE public.pickup_orders
  SET driver_id = v_driver.id,
      driver_name = v_driver.name,
      status = 'ditugaskan'
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
  VALUES (v_order.id, 'ditugaskan', v_actor.id, v_actor.name, 'Driver: ' || v_driver.name);

  IF v_prev_driver IS NOT NULL AND v_prev_driver <> v_driver.id THEN
    PERFORM public._notify_user(
      v_prev_driver,
      'Tugas ' || v_order.code || ' dialihkan',
      'Tugas penjemputan ' || v_order.warga_name || ' dialihkan ke driver lain.',
      'order'
    );
  END IF;

  PERFORM public._notify_user(
    v_driver.id,
    'Tugas baru ' || v_order.code,
    'Jemput kompos ' || v_order.warga_name || ' (±' || round(v_order.estimated_kg, 1)::text || ' kg) — ' ||
      to_char(v_order.pickup_date, 'DD/MM/YYYY') || ', ' || v_order.time_slot || '. ' || v_order.address,
    'order'
  );
  PERFORM public._notify_user(
    v_order.warga_id,
    'Driver sudah ditugaskan',
    v_driver.name || ' akan menjemput kompos Anda pada ' || to_char(v_order.pickup_date, 'DD/MM/YYYY') ||
      ' pukul ' || v_order.time_slot || '.',
    'order'
  );

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_order));
END;
$$;

-- ─── 4. driver_update_order_status ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_update_order_status(
  p_order_id uuid,
  p_action text,
  p_photo_pickup text DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_order public.pickup_orders%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role NOT IN ('driver', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Anda tidak berhak memperbarui tugas ini.');
  END IF;

  SELECT * INTO v_order
  FROM public.pickup_orders
  WHERE id = p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data tidak ditemukan.');
  END IF;

  IF v_actor.role = 'driver' AND v_order.driver_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tugas ini bukan milik Anda.');
  END IF;

  IF p_action = 'start_pickup' THEN
    IF v_order.status <> 'ditugaskan' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Tugas ini tidak dalam status siap dijemput.');
    END IF;
    UPDATE public.pickup_orders SET status = 'dijemput' WHERE id = v_order.id RETURNING * INTO v_order;
    INSERT INTO public.order_status_logs (order_id, status, actor_id, actor)
    VALUES (v_order.id, 'dijemput', v_actor.id, v_actor.name);
    PERFORM public._notify_user(
      v_order.warga_id,
      'Driver sedang menuju rumah Anda',
      COALESCE(v_order.driver_name, 'Driver') || ' sedang dalam perjalanan untuk menjemput kompos ' || v_order.code || '.',
      'order'
    );

  ELSIF p_action = 'confirm_collected' THEN
    IF v_order.status <> 'dijemput' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Mulai penjemputan terlebih dahulu.');
    END IF;
    IF p_photo_pickup IS NULL OR trim(p_photo_pickup) = '' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Foto bukti pengambilan wajib ditambahkan.');
    END IF;
    UPDATE public.pickup_orders
    SET collected = true, photo_pickup = trim(p_photo_pickup)
    WHERE id = v_order.id
    RETURNING * INTO v_order;
    PERFORM public._notify_user(
      v_order.warga_id,
      'Kompos sudah diambil',
      'Kompos ' || v_order.code || ' sudah diambil driver dan sedang dibawa ke TPS 3R.',
      'order'
    );

  ELSIF p_action = 'confirm_delivered' THEN
    IF v_order.status <> 'dijemput' OR NOT v_order.collected THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Konfirmasi pengambilan terlebih dahulu.');
    END IF;
    UPDATE public.pickup_orders SET status = 'diantar' WHERE id = v_order.id RETURNING * INTO v_order;
    INSERT INTO public.order_status_logs (order_id, status, actor_id, actor)
    VALUES (v_order.id, 'diantar', v_actor.id, v_actor.name);
    PERFORM public._notify_role(
      'tps',
      'Kompos ' || v_order.code || ' tiba',
      'Kompos ' || v_order.warga_name || ' (±' || round(v_order.estimated_kg, 1)::text || ' kg) siap ditimbang.',
      'order'
    );
    PERFORM public._notify_user(
      v_order.warga_id,
      'Kompos tiba di TPS 3R',
      'Kompos ' || v_order.code || ' sudah sampai di TPS 3R dan akan segera ditimbang.',
      'order'
    );

  ELSIF p_action = 'fail_pickup' THEN
    IF v_order.status NOT IN ('ditugaskan', 'dijemput') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Status tugas ini tidak bisa dilaporkan gagal.');
    END IF;
    IF p_reason IS NULL OR trim(p_reason) = '' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Alasan gagal jemput wajib diisi.');
    END IF;
    UPDATE public.pickup_orders
    SET status = 'gagal', failure_reason = trim(p_reason)
    WHERE id = v_order.id
    RETURNING * INTO v_order;
    INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
    VALUES (v_order.id, 'gagal', v_actor.id, v_actor.name, trim(p_reason));
    PERFORM public._notify_user(
      v_order.warga_id,
      'Penjemputan ' || v_order.code || ' gagal',
      'Alasan: ' || trim(p_reason) || '. Silakan buat setoran baru atau hubungi Admin Desa.',
      'order'
    );
    PERFORM public._notify_role('admin', 'Gagal jemput ' || v_order.code, COALESCE(v_order.driver_name, 'Driver') || ': ' || trim(p_reason), 'order');
    PERFORM public._notify_role('tps', 'Gagal jemput ' || v_order.code, COALESCE(v_order.driver_name, 'Driver') || ': ' || trim(p_reason), 'order');

  ELSE
    RETURN jsonb_build_object('ok', false, 'error', 'Aksi driver tidak dikenal.');
  END IF;

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_order));
END;
$$;

-- ─── 5. verify_order_and_award_points ───────────────────────────────────────
CREATE OR REPLACE FUNCTION public.verify_order_and_award_points(
  p_order_id uuid,
  p_official_kg numeric,
  p_quality text,
  p_checklist text[] DEFAULT '{}',
  p_photo_tps text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_settings public.app_settings%ROWTYPE;
  v_order public.pickup_orders%ROWTYPE;
  v_warga public.users%ROWTYPE;
  v_base_num numeric;
  v_points integer;
  v_bonus integer;
  v_total integer;
  v_new_balance integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role NOT IN ('tps', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya petugas TPS 3R yang dapat memverifikasi.');
  END IF;

  IF p_official_kg IS NULL OR p_official_kg <= 0 OR p_official_kg > 200 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Berat timbangan tidak valid.');
  END IF;
  IF p_quality IS NULL OR p_quality NOT IN ('baik', 'cukup') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kualitas kompos harus baik atau cukup.');
  END IF;

  SELECT * INTO v_order
  FROM public.pickup_orders
  WHERE id = p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data tidak ditemukan.');
  END IF;
  IF v_order.status <> 'diantar' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kompos ini belum tiba di TPS 3R.');
  END IF;

  SELECT * INTO v_warga
  FROM public.users
  WHERE id = v_order.warga_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Akun warga tidak ditemukan.');
  END IF;

  SELECT * INTO v_settings FROM public.app_settings WHERE id = 1;
  v_base_num := p_official_kg * v_settings.points_per_kg;
  IF p_quality = 'cukup' THEN
    v_base_num := v_base_num * v_settings.cukup_percent / 100.0;
  END IF;
  v_points := round(v_base_num)::integer;
  v_bonus := CASE
    WHEN p_quality = 'baik' AND p_official_kg >= v_settings.bonus_min_kg THEN v_settings.bonus_points
    ELSE 0
  END;
  v_total := v_points + v_bonus;

  UPDATE public.pickup_orders
  SET status = 'selesai',
      official_kg = p_official_kg,
      quality = p_quality,
      checklist = COALESCE(p_checklist, '{}'),
      photo_tps = NULLIF(trim(COALESCE(p_photo_tps, '')), ''),
      points_earned = v_points,
      bonus_points = v_bonus
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
  VALUES (
    v_order.id,
    'selesai',
    v_actor.id,
    v_actor.name,
    round(p_official_kg, 1)::text || ' kg, kualitas ' || initcap(p_quality) || ', +' || v_total::text || ' poin'
  );

  IF v_total > 0 AND v_warga.deleted_at IS NULL THEN
    PERFORM set_config('app.bypass_user_guard', 'on', true);
    v_new_balance := v_warga.points + v_total;
    UPDATE public.users SET points = v_new_balance WHERE id = v_warga.id;

    INSERT INTO public.ledger_entries (
      warga_id, description, delta, balance_after, type, ref_order_id
    ) VALUES (
      v_warga.id,
      'Setoran ' || v_order.code || ' (' || round(p_official_kg, 1)::text || ' kg)',
      v_total,
      v_new_balance,
      'setor',
      v_order.id
    );

    PERFORM public._notify_user(
      v_warga.id,
      'Poin masuk +' || v_total::text,
      'Kompos ' || v_order.code || ' ditimbang ' || round(p_official_kg, 1)::text ||
        ' kg (kualitas ' || initcap(p_quality) || '). Saldo Anda kini ' || v_new_balance::text || ' poin.',
      'points'
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'data', to_jsonb(v_order),
    'points_earned', v_points,
    'bonus_points', v_bonus,
    'total_points', v_total,
    'balance_after', COALESCE(v_new_balance, v_warga.points)
  );
END;
$$;

-- ─── 6. reject_order ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.reject_order(
  p_order_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_order public.pickup_orders%ROWTYPE;
  v_reason text := trim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role NOT IN ('tps', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya petugas TPS 3R yang dapat menolak.');
  END IF;

  IF v_reason = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Alasan penolakan wajib diisi.');
  END IF;

  SELECT * INTO v_order
  FROM public.pickup_orders
  WHERE id = p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data tidak ditemukan.');
  END IF;
  IF v_order.status <> 'diantar' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kompos ini belum tiba di TPS 3R.');
  END IF;

  UPDATE public.pickup_orders
  SET status = 'ditolak', rejection_reason = v_reason
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
  VALUES (v_order.id, 'ditolak', v_actor.id, v_actor.name, v_reason);

  PERFORM public._notify_user(
    v_order.warga_id,
    'Kompos ' || v_order.code || ' ditolak',
    'Alasan: ' || v_reason || '. Lihat Panduan Kompos agar setoran berikutnya diterima.',
    'order'
  );

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_order));
END;
$$;

-- ─── 7. redeem_reward ───────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.redeem_reward(p_reward_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_warga public.users%ROWTYPE;
  v_reward public.rewards%ROWTYPE;
  v_settings public.app_settings%ROWTYPE;
  v_new_balance integer;
  v_code text;
  v_red public.redemptions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  -- Urutan lock tetap: users dulu, lalu rewards (cegah deadlock).
  SELECT * INTO v_warga
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND OR v_warga.role <> 'warga' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya warga yang dapat menukar poin.');
  END IF;

  SELECT * INTO v_reward
  FROM public.rewards
  WHERE id = p_reward_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_reward.is_active THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hadiah tidak tersedia.');
  END IF;
  IF v_reward.stock <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Stok hadiah sudah habis.');
  END IF;
  IF v_warga.points < v_reward.price THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Poin belum cukup. Anda butuh ' || (v_reward.price - v_warga.points)::text || ' poin lagi.'
    );
  END IF;

  SELECT * INTO v_settings FROM public.app_settings WHERE id = 1;
  v_new_balance := v_warga.points - v_reward.price;
  v_code := public._generate_redemption_code();

  PERFORM set_config('app.bypass_user_guard', 'on', true);
  UPDATE public.users SET points = v_new_balance WHERE id = v_warga.id;
  UPDATE public.rewards SET stock = stock - 1 WHERE id = v_reward.id;

  INSERT INTO public.redemptions (
    code, warga_id, warga_name, reward_id, reward_name, price,
    status, expires_at
  ) VALUES (
    v_code, v_warga.id, v_warga.name, v_reward.id, v_reward.name, v_reward.price,
    'menunggu', now() + make_interval(days => v_settings.redemption_valid_days)
  )
  RETURNING * INTO v_red;

  INSERT INTO public.ledger_entries (
    warga_id, description, delta, balance_after, type, ref_redemption_id
  ) VALUES (
    v_warga.id, 'Tukar ' || v_reward.name, -v_reward.price, v_new_balance, 'tukar', v_red.id
  );

  PERFORM public._notify_user(
    v_warga.id,
    'Penukaran berhasil',
    'Kode ' || v_red.code || ' untuk ' || v_reward.name || '. Ambil di Kantor Desa sebelum ' ||
      to_char(timezone('Asia/Makassar', v_red.expires_at), 'DD/MM/YYYY') || '.',
    'reward'
  );
  PERFORM public._notify_role(
    'admin',
    'Penukaran baru ' || v_red.code,
    v_warga.name || ' menukar ' || v_reward.name || '.',
    'reward'
  );

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_red), 'balance_after', v_new_balance);
END;
$$;

-- ─── 8. cancel_redemption ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.cancel_redemption(p_redemption_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_red public.redemptions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Akun tidak aktif.');
  END IF;

  SELECT * INTO v_red
  FROM public.redemptions
  WHERE id = p_redemption_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data tidak ditemukan.');
  END IF;

  IF v_red.status <> 'menunggu' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Penukaran ini sudah tidak bisa dibatalkan.');
  END IF;
  IF v_actor.role <> 'admin' AND v_red.warga_id <> v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Anda tidak berhak membatalkan penukaran ini.');
  END IF;

  UPDATE public.redemptions
  SET status = 'dibatalkan',
      completed_at = now(),
      handled_by_id = v_actor.id,
      handled_by = v_actor.name
  WHERE id = v_red.id
  RETURNING * INTO v_red;

  PERFORM public._refund_redemption_internal(v_red, 'Batal tukar ' || v_red.reward_name);

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_red));
END;
$$;

-- ─── 9. complete_redemption ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.complete_redemption(p_redemption_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_red public.redemptions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya Admin Desa yang dapat menyerahkan hadiah.');
  END IF;

  SELECT * INTO v_red
  FROM public.redemptions
  WHERE id = p_redemption_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kode penukaran tidak ditemukan.');
  END IF;

  IF v_red.status <> 'menunggu' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kode ini berstatus "' || v_red.status || '".');
  END IF;

  -- Mengembalikan jsonb (bukan RAISE EXCEPTION) agar status kedaluwarsa + refund
  -- poin/stok tetap ter-commit secara atomik.
  IF now() > v_red.expires_at THEN
    UPDATE public.redemptions
    SET status = 'kedaluwarsa',
        completed_at = now(),
        handled_by_id = v_actor.id,
        handled_by = 'Sistem (kedaluwarsa)'
    WHERE id = v_red.id
    RETURNING * INTO v_red;

    PERFORM public._refund_redemption_internal(v_red, 'Kode ' || v_red.code || ' kedaluwarsa');

    RETURN jsonb_build_object(
      'ok', false,
      'expired', true,
      'error', 'Kode ini sudah kedaluwarsa. Poin otomatis dikembalikan ke warga.'
    );
  END IF;

  UPDATE public.redemptions
  SET status = 'diambil',
      completed_at = now(),
      handled_by_id = v_actor.id,
      handled_by = v_actor.name
  WHERE id = v_red.id
  RETURNING * INTO v_red;

  PERFORM public._notify_user(
    v_red.warga_id,
    'Hadiah sudah diambil',
    v_red.reward_name || ' (kode ' || v_red.code || ') sudah Anda terima. Terima kasih!',
    'reward'
  );

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_red));
END;
$$;

-- ─── 10. expire_overdue_redemptions (dijadwalkan via pg_cron) ──────────────
CREATE OR REPLACE FUNCTION public.expire_overdue_redemptions()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_red public.redemptions%ROWTYPE;
  v_count integer := 0;
BEGIN
  FOR v_red IN
    SELECT *
    FROM public.redemptions
    WHERE status = 'menunggu'
      AND expires_at <= now()
    FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.redemptions
    SET status = 'kedaluwarsa',
        completed_at = now(),
        handled_by = 'Sistem (otomatis)'
    WHERE id = v_red.id;

    PERFORM public._refund_redemption_internal(v_red, 'Kode ' || v_red.code || ' kedaluwarsa');
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

-- ─── 11. adjust_user_points (Admin Desa) ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.adjust_user_points(
  p_warga_id uuid,
  p_delta integer,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_warga public.users%ROWTYPE;
  v_new_balance integer;
  v_reason text := trim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya Admin Desa yang dapat mengoreksi poin.');
  END IF;

  IF p_delta IS NULL OR p_delta = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Jumlah koreksi tidak boleh 0.');
  END IF;
  IF v_reason = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Alasan koreksi wajib diisi.');
  END IF;

  SELECT * INTO v_warga
  FROM public.users
  WHERE id = p_warga_id AND deleted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Data warga tidak ditemukan.');
  END IF;

  v_new_balance := v_warga.points + p_delta;
  IF v_new_balance < 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Saldo warga tidak boleh minus.');
  END IF;

  PERFORM set_config('app.bypass_user_guard', 'on', true);
  UPDATE public.users SET points = v_new_balance WHERE id = v_warga.id;

  INSERT INTO public.ledger_entries (
    warga_id, description, delta, balance_after, type
  ) VALUES (
    v_warga.id, 'Koreksi admin: ' || v_reason, p_delta, v_new_balance, 'koreksi'
  );

  PERFORM public._notify_user(
    v_warga.id,
    'Koreksi poin ' || CASE WHEN p_delta > 0 THEN '+' ELSE '' END || p_delta::text,
    'Alasan: ' || v_reason || '. Saldo kini ' || v_new_balance::text || ' poin.',
    'points'
  );

  RETURN jsonb_build_object('ok', true, 'balance_after', v_new_balance);
END;
$$;

-- ─── 12. submit_complaint & reply_complaint ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.submit_complaint(
  p_topic text,
  p_description text,
  p_order_code text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_user public.users%ROWTYPE;
  v_code text;
  v_complaint public.complaints%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_user
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Akun tidak aktif.');
  END IF;

  IF p_topic IS NULL OR trim(p_topic) = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pilih topik pengaduan.');
  END IF;
  IF p_description IS NULL OR char_length(trim(p_description)) < 10 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Mohon jelaskan masalah minimal 10 huruf.');
  END IF;

  v_code := 'PGD-' || lpad(nextval('public.complaint_code_seq')::text, 3, '0');

  INSERT INTO public.complaints (
    code, warga_id, warga_name, topic, description, order_code
  ) VALUES (
    v_code, v_user.id, v_user.name, trim(p_topic), trim(p_description), trim(COALESCE(p_order_code, ''))
  )
  RETURNING * INTO v_complaint;

  PERFORM public._notify_role('admin', 'Pengaduan baru ' || v_code, v_user.name || ': ' || trim(p_topic), 'complaint');

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_complaint));
END;
$$;

CREATE OR REPLACE FUNCTION public.reply_complaint(
  p_complaint_id uuid,
  p_reply text,
  p_status text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_complaint public.complaints%ROWTYPE;
  v_reply text := trim(COALESCE(p_reply, ''));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya Admin Desa yang dapat menanggapi pengaduan.');
  END IF;

  IF p_status NOT IN ('baru', 'diproses', 'selesai') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Status pengaduan tidak valid.');
  END IF;
  IF v_reply = '' AND p_status = 'selesai' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tulis balasan sebelum menandai selesai.');
  END IF;

  SELECT * INTO v_complaint
  FROM public.complaints
  WHERE id = p_complaint_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pengaduan tidak ditemukan.');
  END IF;

  UPDATE public.complaints
  SET status = p_status,
      reply = CASE WHEN v_reply = '' THEN reply ELSE v_reply END,
      replied_at = CASE WHEN v_reply = '' THEN replied_at ELSE now() END,
      replied_by = CASE WHEN v_reply = '' THEN replied_by ELSE v_actor.id END
  WHERE id = v_complaint.id
  RETURNING * INTO v_complaint;

  PERFORM public._notify_user(
    v_complaint.warga_id,
    'Tanggapan pengaduan ' || v_complaint.code,
    CASE WHEN v_reply = '' THEN 'Status pengaduan Anda: ' || p_status || '.' ELSE v_reply END,
    'complaint'
  );

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_complaint));
END;
$$;

-- ─── 13. update_app_settings (TPS/Admin) ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.update_app_settings(
  p_points_per_kg integer,
  p_bonus_min_kg numeric,
  p_bonus_points integer,
  p_cukup_percent integer,
  p_daily_quota_kg numeric,
  p_max_active_orders integer,
  p_redemption_valid_days integer,
  p_time_slots text[],
  p_banjar_list text[],
  p_service_days smallint[],
  p_admin_phone text,
  p_office_address text,
  p_office_hours text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_old public.app_settings%ROWTYPE;
  v_new public.app_settings%ROWTYPE;
  v_rate_changed boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role NOT IN ('tps', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Anda tidak berhak mengubah pengaturan.');
  END IF;

  IF p_points_per_kg <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Poin per kg harus lebih dari 0.');
  END IF;
  IF p_cukup_percent < 0 OR p_cukup_percent > 100 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Persentase kualitas Cukup harus 0–100.');
  END IF;
  IF p_daily_quota_kg <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Kuota harian harus lebih dari 0.');
  END IF;
  IF p_max_active_orders <= 0 OR p_redemption_valid_days <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Batas setoran aktif dan masa berlaku kode harus lebih dari 0.');
  END IF;
  IF cardinality(p_time_slots) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Minimal harus ada satu jam penjemputan.');
  END IF;
  IF cardinality(p_banjar_list) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Minimal harus ada satu banjar.');
  END IF;
  IF cardinality(p_service_days) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Pilih minimal satu hari layanan.');
  END IF;

  SELECT * INTO v_old FROM public.app_settings WHERE id = 1 FOR UPDATE;
  v_rate_changed := (
    p_points_per_kg <> v_old.points_per_kg
    OR p_bonus_min_kg <> v_old.bonus_min_kg
    OR p_bonus_points <> v_old.bonus_points
    OR p_cukup_percent <> v_old.cukup_percent
  );

  -- Petugas TPS 3R tidak boleh mengubah tarif poin maupun kontak desa.
  IF v_actor.role <> 'admin' AND v_rate_changed THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Hanya Admin Desa yang dapat mengubah tarif poin.');
  END IF;

  UPDATE public.app_settings
  SET points_per_kg = p_points_per_kg,
      bonus_min_kg = p_bonus_min_kg,
      bonus_points = p_bonus_points,
      cukup_percent = p_cukup_percent,
      daily_quota_kg = p_daily_quota_kg,
      max_active_orders = p_max_active_orders,
      redemption_valid_days = p_redemption_valid_days,
      time_slots = p_time_slots,
      banjar_list = p_banjar_list,
      service_days = p_service_days,
      admin_phone = CASE WHEN v_actor.role = 'admin' THEN trim(p_admin_phone) ELSE admin_phone END,
      office_address = CASE WHEN v_actor.role = 'admin' THEN trim(p_office_address) ELSE office_address END,
      office_hours = CASE WHEN v_actor.role = 'admin' THEN trim(p_office_hours) ELSE office_hours END
  WHERE id = 1
  RETURNING * INTO v_new;

  IF v_rate_changed THEN
    INSERT INTO public.rate_versions (
      points_per_kg, bonus_min_kg, bonus_points, cukup_percent, changed_by_id, changed_by
    ) VALUES (
      p_points_per_kg, p_bonus_min_kg, p_bonus_points, p_cukup_percent, v_actor.id, v_actor.name
    );

    PERFORM public._notify_role(
      'warga',
      'Tarif poin diperbarui',
      'Mulai hari ini: ' || p_points_per_kg::text || ' poin/kg (kualitas Baik). Bonus ' ||
        p_bonus_points::text || ' poin untuk setoran ≥ ' || round(p_bonus_min_kg, 1)::text || ' kg.',
      'points'
    );
  END IF;

  RETURN jsonb_build_object('ok', true, 'data', to_jsonb(v_new));
END;
$$;

-- ─── 14. broadcast_announcement (Admin) ─────────────────────────────────────
CREATE OR REPLACE FUNCTION public.broadcast_announcement(p_announcement_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_actor public.users%ROWTYPE;
  v_ann public.announcements%ROWTYPE;
  v_count integer := 0;
BEGIN
  SELECT * INTO v_actor
  FROM public.users
  WHERE id = v_uid AND is_active = true AND deleted_at IS NULL;
  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RAISE EXCEPTION 'Hanya Admin Desa yang dapat mengirim siaran pengumuman.';
  END IF;

  SELECT * INTO v_ann
  FROM public.announcements
  WHERE id = p_announcement_id AND is_active = true;
  IF NOT FOUND THEN
    RETURN 0;
  END IF;

  INSERT INTO public.notifications (user_id, title, body, type)
  SELECT u.id, v_ann.title, v_ann.body, 'info'
  FROM public.users u
  WHERE u.role IN ('warga', 'driver') AND u.is_active = true AND u.deleted_at IS NULL;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

-- ─── 15. delete_own_account (Kepatuhan Google Play Account Deletion) ────────
-- Menghapus PII aktif pengguna dan menganonimkan nama/HP/alamat pada histori
-- transaksi TPS agar laporan & audit Desa Baha tetap utuh.
CREATE OR REPLACE FUNCTION public.delete_own_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_user public.users%ROWTYPE;
  v_active_admins integer;
  v_order public.pickup_orders%ROWTYPE;
  v_red public.redemptions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Sesi berakhir, silakan masuk kembali.');
  END IF;

  SELECT * INTO v_user
  FROM public.users
  WHERE id = v_uid
  FOR UPDATE;
  IF NOT FOUND OR v_user.deleted_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Akun tidak ditemukan atau sudah dihapus.');
  END IF;

  IF v_user.role = 'admin' THEN
    SELECT count(*) INTO v_active_admins
    FROM public.users
    WHERE role = 'admin' AND is_active = true AND deleted_at IS NULL AND id <> v_uid;
    IF v_active_admins < 1 THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Admin Desa terakhir tidak dapat menghapus akun sendiri.');
    END IF;
  END IF;

  -- Batalkan penukaran hadiah yang belum diambil dan kembalikan stok desa.
  FOR v_red IN
    SELECT * FROM public.redemptions
    WHERE warga_id = v_uid AND status = 'menunggu'
    FOR UPDATE
  LOOP
    UPDATE public.redemptions
    SET status = 'dibatalkan',
        completed_at = now(),
        handled_by = 'Akun dihapus'
    WHERE id = v_red.id;
    UPDATE public.rewards SET stock = stock + 1 WHERE id = v_red.reward_id;
  END LOOP;

  -- Batalkan setoran yang belum dijemput agar kuota harian TPS kembali.
  FOR v_order IN
    SELECT * FROM public.pickup_orders
    WHERE warga_id = v_uid AND status IN ('menunggu', 'ditugaskan')
    FOR UPDATE
  LOOP
    UPDATE public.pickup_orders
    SET status = 'dibatalkan',
        cancel_reason = 'Akun warga dihapus'
    WHERE id = v_order.id;

    INSERT INTO public.order_status_logs (order_id, status, actor_id, actor, note)
    VALUES (v_order.id, 'dibatalkan', v_uid, 'Warga Dihapus', 'Akun warga dihapus');

    IF v_order.driver_id IS NOT NULL THEN
      PERFORM public._notify_user(
        v_order.driver_id,
        'Tugas ' || v_order.code || ' dibatalkan',
        'Setoran dibatalkan karena akun warga dihapus.',
        'order'
      );
    END IF;
  END LOOP;

  -- Anonimisasi PII pada riwayat transaksi (pertahankan banjar, berat, poin, tanggal).
  UPDATE public.pickup_orders
  SET warga_name = 'Warga Dihapus',
      warga_phone = '',
      address = '',
      photo_warga = NULL
  WHERE warga_id = v_uid;

  UPDATE public.pickup_orders
  SET driver_name = 'Driver Dihapus'
  WHERE driver_id = v_uid;

  UPDATE public.redemptions
  SET warga_name = 'Warga Dihapus'
  WHERE warga_id = v_uid;

  UPDATE public.complaints
  SET warga_name = 'Warga Dihapus'
  WHERE warga_id = v_uid;

  -- Hapus data perangkat & notifikasi pribadi.
  DELETE FROM public.user_fcm_tokens WHERE user_id = v_uid;
  DELETE FROM public.notifications WHERE user_id = v_uid;

  -- Scrub PII di tabel users & nonaktifkan akun.
  PERFORM set_config('app.bypass_user_guard', 'on', true);
  UPDATE public.users
  SET name = 'Warga Dihapus',
      phone = 'deleted-' || v_uid::text,
      banjar = '',
      address = '',
      vehicle = '',
      points = 0,
      is_active = false,
      is_available = false,
      deleted_at = now()
  WHERE id = v_uid;

  RETURN jsonb_build_object(
    'ok', true,
    'message', 'Akun dan data pribadi Anda telah dihapus. Riwayat timbangan dianonimkan untuk laporan Desa Baha.'
  );
END;
$$;

-- ─── Hak eksekusi RPC ───────────────────────────────────────────────────────
REVOKE ALL ON FUNCTION public.create_pickup_order(numeric, date, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_pickup_order(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.assign_order_driver(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.driver_update_order_status(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verify_order_and_award_points(uuid, numeric, text, text[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reject_order(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.redeem_reward(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_redemption(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_redemption(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.expire_overdue_redemptions() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.adjust_user_points(uuid, integer, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_complaint(text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reply_complaint(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_app_settings(integer, numeric, integer, integer, numeric, integer, integer, text[], text[], smallint[], text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.broadcast_announcement(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delete_own_account() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_pickup_order(numeric, date, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_pickup_order(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.assign_order_driver(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.driver_update_order_status(uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_order_and_award_points(uuid, numeric, text, text[], text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reject_order(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.redeem_reward(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_redemption(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_redemption(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.expire_overdue_redemptions() TO service_role;
GRANT EXECUTE ON FUNCTION public.adjust_user_points(uuid, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_complaint(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reply_complaint(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_app_settings(integer, numeric, integer, integer, numeric, integer, integer, text[], text[], smallint[], text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.broadcast_announcement(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_own_account() TO authenticated;
