-- ============================================================================
-- GoBaha — 002_rls_policies.sql
-- Target: Supabase PostgreSQL 15+
-- Row-Level Security (RLS) ketat per peran: warga, driver, tps, admin.
-- Prinsip utama:
--   - Saldo users.points, ledger_entries, pickup_orders, order_status_logs,
--     redemptions, dan rewards.stock akibat penukaran HANYA diubah via RPC.
--   - Warga hanya dapat mengakses data miliknya sendiri + katalog/info publik.
--   - Driver hanya dapat melihat order yang ditugaskan kepadanya.
-- ============================================================================

-- ─── Aktifkan RLS di seluruh 12 tabel ───────────────────────────────────────
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pickup_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_status_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rewards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.redemptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ledger_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.complaints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rate_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_fcm_tokens ENABLE ROW LEVEL SECURITY;

-- ─── Helper non-rekursif (SECURITY DEFINER agar bebas RLS recursion) ────────
CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT u.role
  FROM public.users u
  WHERE u.id = auth.uid()
    AND u.is_active = true
    AND u.deleted_at IS NULL
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.is_active_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.users u
    WHERE u.id = auth.uid()
      AND u.is_active = true
      AND u.deleted_at IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.current_user_role() = 'admin';
$$;

CREATE OR REPLACE FUNCTION public.is_tps_or_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.current_user_role() IN ('tps', 'admin');
$$;

REVOKE ALL ON FUNCTION public.current_user_role() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_active_user() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_tps_or_admin() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_active_user() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tps_or_admin() TO authenticated;

-- ─── Trigger proteksi kolom sensitif pada public.users ──────────────────────
CREATE OR REPLACE FUNCTION public.guard_user_sensitive_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_bypass boolean;
  v_jwt_role text;
  v_caller_role text;
  v_active_admins integer;
BEGIN
  v_bypass := current_setting('app.bypass_user_guard', true) = 'on';
  v_jwt_role := COALESCE(auth.role(), '');

  IF v_bypass OR v_jwt_role = 'service_role' OR current_user IN ('postgres', 'supabase_admin') THEN
    RETURN NEW;
  END IF;

  -- Tidak ada role klien (termasuk admin) yang boleh mengubah saldo poin secara langsung.
  IF NEW.points IS DISTINCT FROM OLD.points THEN
    RAISE EXCEPTION 'Saldo poin hanya dapat diubah melalui transaksi server (RPC).';
  END IF;

  v_caller_role := public.current_user_role();

  IF v_caller_role <> 'admin' OR v_caller_role IS NULL THEN
    IF NEW.role IS DISTINCT FROM OLD.role THEN
      RAISE EXCEPTION 'Anda tidak berhak mengubah peran akun.';
    END IF;
    IF NEW.is_active IS DISTINCT FROM OLD.is_active THEN
      RAISE EXCEPTION 'Anda tidak berhak mengubah status aktif akun.';
    END IF;
    IF NEW.phone IS DISTINCT FROM OLD.phone THEN
      RAISE EXCEPTION 'Nomor HP hanya dapat diubah oleh Admin Desa.';
    END IF;
    IF NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
      RAISE EXCEPTION 'Penghapusan akun harus melalui RPC delete_own_account.';
    END IF;
  ELSE
    -- Admin tidak boleh mengubah peran atau menonaktifkan akun sendiri.
    IF OLD.id = auth.uid() AND NEW.role IS DISTINCT FROM OLD.role THEN
      RAISE EXCEPTION 'Anda tidak bisa mengubah peran akun sendiri.';
    END IF;
    IF OLD.id = auth.uid() AND NEW.is_active IS DISTINCT FROM OLD.is_active AND NOT NEW.is_active THEN
      RAISE EXCEPTION 'Anda tidak bisa menonaktifkan akun sendiri.';
    END IF;
    IF OLD.role = 'admin' AND OLD.is_active AND (NOT NEW.is_active OR NEW.role <> 'admin') THEN
      SELECT count(*) INTO v_active_admins
      FROM public.users
      WHERE role = 'admin' AND is_active = true AND deleted_at IS NULL AND id <> OLD.id;
      IF v_active_admins < 1 THEN
        RAISE EXCEPTION 'Harus ada minimal satu Admin Desa yang aktif.';
      END IF;
    END IF;
    IF NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
      RAISE EXCEPTION 'Penghapusan akun harus melalui RPC delete_own_account.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_user_sensitive_columns ON public.users;
CREATE TRIGGER trg_guard_user_sensitive_columns
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.guard_user_sensitive_columns();

-- ─── Trigger proteksi notifikasi: user hanya boleh menandai sudah dibaca ────
CREATE OR REPLACE FUNCTION public.guard_notification_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.role(), '') = 'service_role' OR current_user IN ('postgres', 'supabase_admin') THEN
    RETURN NEW;
  END IF;
  IF NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.title IS DISTINCT FROM OLD.title
     OR NEW.body IS DISTINCT FROM OLD.body
     OR NEW.type IS DISTINCT FROM OLD.type
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Isi notifikasi tidak dapat diubah.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_notification_update ON public.notifications;
CREATE TRIGGER trg_guard_notification_update
  BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public.guard_notification_update();

-- ─── 1. Policies: users ────────────────────────────────────────────────────
DROP POLICY IF EXISTS users_select_own_or_staff ON public.users;
CREATE POLICY users_select_own_or_staff
  ON public.users FOR SELECT TO authenticated
  USING (id = auth.uid() OR public.is_tps_or_admin());

DROP POLICY IF EXISTS users_update_own_or_admin ON public.users;
CREATE POLICY users_update_own_or_admin
  ON public.users FOR UPDATE TO authenticated
  USING ((id = auth.uid() AND is_active = true AND deleted_at IS NULL) OR public.is_admin())
  WITH CHECK ((id = auth.uid() AND is_active = true AND deleted_at IS NULL) OR public.is_admin());

-- INSERT & DELETE langsung ditolak (ditangani trigger auth.users & RPC delete_own_account).

-- ─── 2. Policies: pickup_orders ────────────────────────────────────────────
DROP POLICY IF EXISTS pickup_orders_select_by_role ON public.pickup_orders;
CREATE POLICY pickup_orders_select_by_role
  ON public.pickup_orders FOR SELECT TO authenticated
  USING (
    (warga_id = auth.uid() AND public.is_active_user())
    OR (driver_id = auth.uid() AND public.current_user_role() = 'driver')
    OR public.is_tps_or_admin()
  );

-- Seluruh mutasi pickup_orders wajib melalui RPC atomik agar kuota, log,
-- status transition, poin, dan notifikasi tidak bisa dilewati dari klien.

-- ─── 3. Policies: order_status_logs ────────────────────────────────────────
DROP POLICY IF EXISTS order_status_logs_select_by_order ON public.order_status_logs;
CREATE POLICY order_status_logs_select_by_order
  ON public.order_status_logs FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.pickup_orders o
      WHERE o.id = order_status_logs.order_id
        AND (
          (o.warga_id = auth.uid() AND public.is_active_user())
          OR (o.driver_id = auth.uid() AND public.current_user_role() = 'driver')
          OR public.is_tps_or_admin()
        )
    )
  );

-- ─── 4. Policies: rewards ──────────────────────────────────────────────────
DROP POLICY IF EXISTS rewards_select_active_or_staff ON public.rewards;
CREATE POLICY rewards_select_active_or_staff
  ON public.rewards FOR SELECT TO authenticated
  USING ((is_active = true AND public.is_active_user()) OR public.is_tps_or_admin());

DROP POLICY IF EXISTS rewards_admin_insert ON public.rewards;
CREATE POLICY rewards_admin_insert
  ON public.rewards FOR INSERT TO authenticated
  WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS rewards_admin_update ON public.rewards;
CREATE POLICY rewards_admin_update
  ON public.rewards FOR UPDATE TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS rewards_admin_delete ON public.rewards;
CREATE POLICY rewards_admin_delete
  ON public.rewards FOR DELETE TO authenticated
  USING (
    public.is_admin()
    AND NOT EXISTS (SELECT 1 FROM public.redemptions r WHERE r.reward_id = rewards.id)
  );

-- ─── 5. Policies: redemptions ──────────────────────────────────────────────
DROP POLICY IF EXISTS redemptions_select_own_or_admin ON public.redemptions;
CREATE POLICY redemptions_select_own_or_admin
  ON public.redemptions FOR SELECT TO authenticated
  USING ((warga_id = auth.uid() AND public.is_active_user()) OR public.is_admin());

-- Mutasi redemptions wajib melalui RPC redeem_reward / cancel_redemption /
-- complete_redemption / expire_overdue_redemptions.

-- ─── 6. Policies: ledger_entries ───────────────────────────────────────────
DROP POLICY IF EXISTS ledger_select_own_or_admin ON public.ledger_entries;
CREATE POLICY ledger_select_own_or_admin
  ON public.ledger_entries FOR SELECT TO authenticated
  USING ((warga_id = auth.uid() AND public.is_active_user()) OR public.is_admin());

-- Mutasi ledger_entries bersifat append-only dari dalam RPC server.

-- ─── 7. Policies: complaints ───────────────────────────────────────────────
DROP POLICY IF EXISTS complaints_select_own_or_admin ON public.complaints;
CREATE POLICY complaints_select_own_or_admin
  ON public.complaints FOR SELECT TO authenticated
  USING ((warga_id = auth.uid() AND public.is_active_user()) OR public.is_admin());

-- INSERT via RPC submit_complaint agar kode PGD-XXX atomik & notifikasi terkirim.
DROP POLICY IF EXISTS complaints_update_admin ON public.complaints;
CREATE POLICY complaints_update_admin
  ON public.complaints FOR UPDATE TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

-- ─── 8. Policies: notifications ────────────────────────────────────────────
DROP POLICY IF EXISTS notifications_select_own ON public.notifications;
CREATE POLICY notifications_select_own
  ON public.notifications FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS notifications_update_own_read ON public.notifications;
CREATE POLICY notifications_update_own_read
  ON public.notifications FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- ─── 9. Policies: announcements ────────────────────────────────────────────
DROP POLICY IF EXISTS announcements_select_active_or_admin ON public.announcements;
CREATE POLICY announcements_select_active_or_admin
  ON public.announcements FOR SELECT TO authenticated
  USING ((is_active = true AND public.is_active_user()) OR public.is_admin());

DROP POLICY IF EXISTS announcements_admin_insert ON public.announcements;
CREATE POLICY announcements_admin_insert
  ON public.announcements FOR INSERT TO authenticated
  WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS announcements_admin_update ON public.announcements;
CREATE POLICY announcements_admin_update
  ON public.announcements FOR UPDATE TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS announcements_admin_delete ON public.announcements;
CREATE POLICY announcements_admin_delete
  ON public.announcements FOR DELETE TO authenticated
  USING (public.is_admin());

-- ─── 10. Policies: app_settings ────────────────────────────────────────────
-- Dibuka SELECT untuk anon & authenticated karena hanya memuat informasi layanan
-- publik (daftar 7 banjar untuk layar Daftar, jam layanan, alamat kantor, tarif).
DROP POLICY IF EXISTS app_settings_select_public ON public.app_settings;
CREATE POLICY app_settings_select_public
  ON public.app_settings FOR SELECT TO anon, authenticated
  USING (true);

-- UPDATE pengaturan layanan melalui RPC update_app_settings agar rate_versions tercatat.

-- ─── 11. Policies: rate_versions ───────────────────────────────────────────
DROP POLICY IF EXISTS rate_versions_select_authenticated ON public.rate_versions;
CREATE POLICY rate_versions_select_authenticated
  ON public.rate_versions FOR SELECT TO authenticated
  USING (public.is_active_user());

-- ─── 12. Policies: user_fcm_tokens ─────────────────────────────────────────
DROP POLICY IF EXISTS fcm_tokens_select_own ON public.user_fcm_tokens;
CREATE POLICY fcm_tokens_select_own
  ON public.user_fcm_tokens FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS fcm_tokens_insert_own ON public.user_fcm_tokens;
CREATE POLICY fcm_tokens_insert_own
  ON public.user_fcm_tokens FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND public.is_active_user());

DROP POLICY IF EXISTS fcm_tokens_update_own ON public.user_fcm_tokens;
CREATE POLICY fcm_tokens_update_own
  ON public.user_fcm_tokens FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS fcm_tokens_delete_own ON public.user_fcm_tokens;
CREATE POLICY fcm_tokens_delete_own
  ON public.user_fcm_tokens FOR DELETE TO authenticated
  USING (user_id = auth.uid());
