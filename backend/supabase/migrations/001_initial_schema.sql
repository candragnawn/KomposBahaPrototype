-- ============================================================================
-- GoBaha — 001_initial_schema.sql
-- Target: Supabase PostgreSQL 15+
-- Skema tabel ternormalisasi, constraint integritas, indeks, trigger, dan
-- publikasi Realtime yang selaras dengan model Dart di lib/data/models/.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ─── Sequences untuk kode ramah pengguna ────────────────────────────────────
CREATE SEQUENCE IF NOT EXISTS public.pickup_order_code_seq START WITH 401 INCREMENT BY 1;
CREATE SEQUENCE IF NOT EXISTS public.complaint_code_seq START WITH 1 INCREMENT BY 1;

-- ─── Helper trigger updated_at ──────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- ─── 1. users (profil publik; kredensial dikelola auth.users Supabase) ─────
CREATE TABLE IF NOT EXISTS public.users (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 2),
  phone text NOT NULL UNIQUE CHECK (char_length(trim(phone)) >= 6),
  role text NOT NULL DEFAULT 'warga' CHECK (role IN ('warga', 'driver', 'tps', 'admin')),
  banjar text NOT NULL DEFAULT '',
  address text NOT NULL DEFAULT '',
  points integer NOT NULL DEFAULT 0 CHECK (points >= 0),
  is_active boolean NOT NULL DEFAULT true,
  is_available boolean NOT NULL DEFAULT true,
  vehicle text NOT NULL DEFAULT '',
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.users IS 'Profil pengguna GoBaha; autentikasi & password/PIN di-hash oleh Supabase Auth (auth.users).';
COMMENT ON COLUMN public.users.points IS 'Saldo poin warga; hanya boleh diubah melalui RPC server agar sinkron dengan ledger_entries.';

-- ─── 2. pickup_orders (setoran & penjemputan kompos) ────────────────────────
CREATE TABLE IF NOT EXISTS public.pickup_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^KB-[0-9]{4,}$'),
  warga_id uuid NOT NULL REFERENCES public.users(id),
  warga_name text NOT NULL,
  warga_phone text NOT NULL,
  banjar text NOT NULL,
  address text NOT NULL,
  estimated_kg numeric(6,2) NOT NULL CHECK (estimated_kg >= 1 AND estimated_kg <= 100),
  pickup_date date NOT NULL,
  time_slot text NOT NULL CHECK (char_length(trim(time_slot)) > 0),
  notes text NOT NULL DEFAULT '',
  photo_warga text,
  driver_id uuid REFERENCES public.users(id),
  driver_name text,
  status text NOT NULL DEFAULT 'menunggu' CHECK (
    status IN ('menunggu', 'ditugaskan', 'dijemput', 'diantar', 'selesai', 'ditolak', 'gagal', 'dibatalkan')
  ),
  collected boolean NOT NULL DEFAULT false,
  photo_pickup text,
  official_kg numeric(6,2) CHECK (official_kg IS NULL OR (official_kg > 0 AND official_kg <= 200)),
  quality text CHECK (quality IS NULL OR quality IN ('baik', 'cukup')),
  checklist text[] NOT NULL DEFAULT '{}',
  photo_tps text,
  points_earned integer NOT NULL DEFAULT 0 CHECK (points_earned >= 0),
  bonus_points integer NOT NULL DEFAULT 0 CHECK (bonus_points >= 0),
  rejection_reason text,
  failure_reason text,
  cancel_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 3. order_status_logs (timeline perubahan status setoran) ───────────────
CREATE TABLE IF NOT EXISTS public.order_status_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.pickup_orders(id) ON DELETE CASCADE,
  status text NOT NULL CHECK (
    status IN ('menunggu', 'ditugaskan', 'dijemput', 'diantar', 'selesai', 'ditolak', 'gagal', 'dibatalkan')
  ),
  at timestamptz NOT NULL DEFAULT now(),
  actor_id uuid REFERENCES public.users(id),
  actor text NOT NULL DEFAULT '',
  note text NOT NULL DEFAULT ''
);

-- ─── 4. rewards (katalog hadiah desa) ───────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.rewards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (char_length(trim(name)) > 0),
  description text NOT NULL DEFAULT '',
  price integer NOT NULL CHECK (price > 0),
  stock integer NOT NULL DEFAULT 0 CHECK (stock >= 0),
  category text NOT NULL DEFAULT 'sembako' CHECK (category IN ('sembako', 'rumah_tangga', 'lainnya')),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 5. redemptions (penukaran poin menjadi hadiah) ─────────────────────────
CREATE TABLE IF NOT EXISTS public.redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^TKR-[A-Z0-9]{4,}$'),
  warga_id uuid NOT NULL REFERENCES public.users(id),
  warga_name text NOT NULL,
  reward_id uuid NOT NULL REFERENCES public.rewards(id),
  reward_name text NOT NULL,
  price integer NOT NULL CHECK (price > 0),
  status text NOT NULL DEFAULT 'menunggu' CHECK (status IN ('menunggu', 'diambil', 'kedaluwarsa', 'dibatalkan')),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  completed_at timestamptz,
  handled_by_id uuid REFERENCES public.users(id),
  handled_by text NOT NULL DEFAULT '',
  CONSTRAINT redemptions_expires_after_created CHECK (expires_at > created_at)
);

-- ─── 6. ledger_entries (buku besar mutasi poin — append-only via RPC) ───────
CREATE TABLE IF NOT EXISTS public.ledger_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  warga_id uuid NOT NULL REFERENCES public.users(id),
  description text NOT NULL,
  delta integer NOT NULL CHECK (delta <> 0),
  balance_after integer NOT NULL CHECK (balance_after >= 0),
  type text NOT NULL CHECK (type IN ('setor', 'tukar', 'refund', 'koreksi')),
  ref_order_id uuid REFERENCES public.pickup_orders(id),
  ref_redemption_id uuid REFERENCES public.redemptions(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 7. complaints (pengaduan & masukan warga) ──────────────────────────────
CREATE TABLE IF NOT EXISTS public.complaints (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^PGD-[0-9]{3,}$'),
  warga_id uuid NOT NULL REFERENCES public.users(id),
  warga_name text NOT NULL,
  topic text NOT NULL CHECK (char_length(trim(topic)) > 0),
  description text NOT NULL CHECK (char_length(trim(description)) >= 10),
  order_code text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'baru' CHECK (status IN ('baru', 'diproses', 'selesai')),
  reply text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  replied_at timestamptz,
  replied_by uuid REFERENCES public.users(id)
);

-- ─── 8. notifications (notifikasi in-app per pengguna) ──────────────────────
CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title text NOT NULL,
  body text NOT NULL,
  type text NOT NULL DEFAULT 'info' CHECK (type IN ('order', 'points', 'reward', 'complaint', 'info')),
  is_read boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 9. announcements (pengumuman resmi desa) ──────────────────────────────
CREATE TABLE IF NOT EXISTS public.announcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (char_length(trim(title)) > 0),
  body text NOT NULL CHECK (char_length(trim(body)) > 0),
  is_active boolean NOT NULL DEFAULT true,
  is_pinned boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES public.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 10. app_settings (konfigurasi layanan — singleton id = 1) ──────────────
CREATE TABLE IF NOT EXISTS public.app_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  points_per_kg integer NOT NULL DEFAULT 10 CHECK (points_per_kg > 0),
  bonus_min_kg numeric(6,2) NOT NULL DEFAULT 15 CHECK (bonus_min_kg >= 0),
  bonus_points integer NOT NULL DEFAULT 20 CHECK (bonus_points >= 0),
  cukup_percent integer NOT NULL DEFAULT 75 CHECK (cukup_percent BETWEEN 0 AND 100),
  daily_quota_kg numeric(8,2) NOT NULL DEFAULT 150 CHECK (daily_quota_kg > 0),
  max_active_orders integer NOT NULL DEFAULT 2 CHECK (max_active_orders > 0),
  redemption_valid_days integer NOT NULL DEFAULT 7 CHECK (redemption_valid_days > 0),
  time_slots text[] NOT NULL DEFAULT ARRAY['08.00 - 10.00', '10.00 - 12.00', '14.00 - 16.00']
    CHECK (cardinality(time_slots) > 0),
  banjar_list text[] NOT NULL DEFAULT ARRAY[
    'Pengabetan', 'Kedua', 'Gegaran', 'Bedil', 'Busana Kaja', 'Busana Kelod', 'Cengkok'
  ] CHECK (cardinality(banjar_list) > 0),
  service_days smallint[] NOT NULL DEFAULT ARRAY[1, 2, 3, 4, 5, 6]::smallint[]
    CHECK (cardinality(service_days) > 0),
  -- SEMENTARA: ganti dengan nomor WhatsApp resmi Admin Desa Baha sebelum rilis Play Store.
  admin_phone text NOT NULL DEFAULT '081100000001',
  office_address text NOT NULL DEFAULT 'Kantor Desa Baha, Kec. Mengwi, Kab. Badung, Bali',
  office_hours text NOT NULL DEFAULT 'Senin – Jumat, 08.00 – 14.00 WITA',
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ─── 11. rate_versions (riwayat perubahan tarif poin) ───────────────────────
CREATE TABLE IF NOT EXISTS public.rate_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  points_per_kg integer NOT NULL CHECK (points_per_kg > 0),
  bonus_min_kg numeric(6,2) NOT NULL CHECK (bonus_min_kg >= 0),
  bonus_points integer NOT NULL CHECK (bonus_points >= 0),
  cukup_percent integer NOT NULL CHECK (cukup_percent BETWEEN 0 AND 100),
  effective_at timestamptz NOT NULL DEFAULT now(),
  changed_by_id uuid REFERENCES public.users(id),
  changed_by text NOT NULL DEFAULT ''
);

-- ─── 12. user_fcm_tokens (token push notification Firebase Cloud Messaging) ──
CREATE TABLE IF NOT EXISTS public.user_fcm_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  token text NOT NULL UNIQUE CHECK (char_length(trim(token)) > 0),
  platform text NOT NULL DEFAULT 'android' CHECK (platform IN ('android', 'ios', 'web')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ─── Indeks performa query utama ────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_users_role_active
  ON public.users (role, is_active) WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_pickup_orders_date_status
  ON public.pickup_orders (pickup_date, status);

CREATE INDEX IF NOT EXISTS idx_pickup_orders_warga_created
  ON public.pickup_orders (warga_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_pickup_orders_driver_date
  ON public.pickup_orders (driver_id, pickup_date) WHERE driver_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_pickup_orders_status_updated
  ON public.pickup_orders (status, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_order_status_logs_order_at
  ON public.order_status_logs (order_id, at);

CREATE INDEX IF NOT EXISTS idx_rewards_active_price
  ON public.rewards (is_active, price);

CREATE INDEX IF NOT EXISTS idx_redemptions_warga_created
  ON public.redemptions (warga_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_redemptions_status_expires
  ON public.redemptions (status, expires_at);

CREATE INDEX IF NOT EXISTS idx_ledger_entries_warga_created
  ON public.ledger_entries (warga_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_complaints_status_created
  ON public.complaints (status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_complaints_warga_created
  ON public.complaints (warga_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notifications_user_unread_created
  ON public.notifications (user_id, is_read, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_announcements_active_pinned_created
  ON public.announcements (is_active, is_pinned DESC, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_rate_versions_effective
  ON public.rate_versions (effective_at DESC);

CREATE INDEX IF NOT EXISTS idx_user_fcm_tokens_user
  ON public.user_fcm_tokens (user_id);

-- ─── Trigger updated_at otomatis ────────────────────────────────────────────
DROP TRIGGER IF EXISTS trg_users_updated_at ON public.users;
CREATE TRIGGER trg_users_updated_at
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_pickup_orders_updated_at ON public.pickup_orders;
CREATE TRIGGER trg_pickup_orders_updated_at
  BEFORE UPDATE ON public.pickup_orders
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_rewards_updated_at ON public.rewards;
CREATE TRIGGER trg_rewards_updated_at
  BEFORE UPDATE ON public.rewards
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_announcements_updated_at ON public.announcements;
CREATE TRIGGER trg_announcements_updated_at
  BEFORE UPDATE ON public.announcements
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_app_settings_updated_at ON public.app_settings;
CREATE TRIGGER trg_app_settings_updated_at
  BEFORE UPDATE ON public.app_settings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_user_fcm_tokens_updated_at ON public.user_fcm_tokens;
CREATE TRIGGER trg_user_fcm_tokens_updated_at
  BEFORE UPDATE ON public.user_fcm_tokens
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ─── Trigger sinkronisasi auth.users → public.users (role selalu 'warga') ───
-- Admin, Petugas TPS 3R, dan Driver wajib dipromosikan dari dashboard/SQL
-- atau Edge Function berhak service_role, bukan dari metadata signup klien.
CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_name text;
  v_phone text;
  v_banjar text;
  v_address text;
  v_email_local text;
BEGIN
  v_name := trim(COALESCE(NEW.raw_user_meta_data->>'name', ''));
  IF char_length(v_name) < 2 THEN
    v_name := 'Warga Desa Baha';
  END IF;

  v_email_local := split_part(COALESCE(NEW.email, ''), '@', 1);
  v_phone := regexp_replace(
    COALESCE(NULLIF(NEW.raw_user_meta_data->>'phone', ''), NULLIF(NEW.phone, ''), v_email_local),
    '[^0-9]',
    '',
    'g'
  );
  IF v_phone LIKE '62%' THEN
    v_phone := '0' || substring(v_phone FROM 3);
  ELSIF v_phone LIKE '8%' THEN
    v_phone := '0' || v_phone;
  END IF;
  IF char_length(v_phone) < 6 THEN
    v_phone := 'u-' || left(NEW.id::text, 12);
  END IF;

  v_banjar := trim(COALESCE(NEW.raw_user_meta_data->>'banjar', ''));
  v_address := trim(COALESCE(NEW.raw_user_meta_data->>'address', ''));

  INSERT INTO public.users (id, name, phone, role, banjar, address, points, is_active, is_available)
  VALUES (NEW.id, v_name, v_phone, 'warga', v_banjar, v_address, 0, true, true)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.notifications (user_id, title, body, type)
  VALUES (
    NEW.id,
    'Selamat datang, ' || v_name || '!',
    'Akun GoBaha Anda sudah aktif. Yuk setor kompos pertama Anda dan kumpulkan poin.',
    'info'
  );

  INSERT INTO public.notifications (user_id, title, body, type)
  SELECT
    u.id,
    'Warga baru terdaftar',
    v_name || CASE WHEN v_banjar <> '' THEN ' (Banjar ' || v_banjar || ')' ELSE '' END || ' baru saja mendaftar.',
    'info'
  FROM public.users u
  WHERE u.role = 'admin' AND u.is_active = true AND u.deleted_at IS NULL AND u.id <> NEW.id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

-- ─── Supabase Realtime Publication ──────────────────────────────────────────
DO $$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'pickup_orders',
    'notifications',
    'redemptions',
    'rewards',
    'announcements',
    'app_settings'
  ] LOOP
    BEGIN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
    EXCEPTION
      WHEN duplicate_object THEN NULL;
      WHEN undefined_object THEN NULL;
    END;
  END LOOP;
END;
$$;
