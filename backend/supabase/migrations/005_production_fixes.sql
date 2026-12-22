-- ============================================================================
-- GoBaha — 005_production_fixes.sql
-- Target: Supabase PostgreSQL 15+
-- 1. RPC `get_daily_quota_usage` agar layar Setor Warga menampilkan sisa kuota
--    harian TPS 3R secara akurat tanpa membocorkan data order warga lain.
-- 2. Perbaikan warning Security Advisor:
--    - `set_updated_at()` memiliki `SET search_path = public`.
--    - Cabut hak EXECUTE dari role `anon` pada fungsi helper/trigger.
-- ============================================================================

-- ─── 1. RPC kuota harian agregat (tanpa PII) ────────────────────────────────
CREATE OR REPLACE FUNCTION public.get_daily_quota_usage(
  p_from date,
  p_to date
)
RETURNS TABLE (
  pickup_date date,
  booked_kg numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    o.pickup_date,
    COALESCE(sum(COALESCE(o.official_kg, o.estimated_kg)), 0)::numeric AS booked_kg
  FROM public.pickup_orders o
  WHERE o.pickup_date BETWEEN p_from AND p_to
    AND o.status NOT IN ('dibatalkan', 'gagal', 'ditolak')
  GROUP BY o.pickup_date
  ORDER BY o.pickup_date ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_daily_quota_usage(date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_daily_quota_usage(date, date) TO authenticated;

-- ─── 2. Perbaiki search_path pada trigger set_updated_at ────────────────────
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- ─── 3. Cabut hak EXECUTE dari anon untuk helper & trigger functions ────────
REVOKE EXECUTE ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.guard_user_sensitive_columns() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.guard_notification_update() FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_active_user() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_tps_or_admin() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_active_user() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tps_or_admin() TO authenticated;
