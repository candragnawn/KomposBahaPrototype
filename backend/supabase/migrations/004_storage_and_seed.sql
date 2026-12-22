-- ============================================================================
-- GoBaha — 004_storage_and_seed.sql
-- Target: Supabase PostgreSQL 15+
-- 1. Bucket privat `compost-photos` beserta storage RLS policies per peran.
-- 2. Seed konfigurasi resmi Desa Baha, riwayat tarif awal, katalog hadiah,
--    dan pengumuman awal — TANPA membuat akun dummy atau PIN default.
-- ============================================================================

-- ─── 1. Storage bucket privat: compost-photos ───────────────────────────────
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'compost-photos',
  'compost-photos',
  false,
  5242880, -- 5 MB per foto (gambar sudah dikompres di klien)
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Konvensi path objek di bucket `compost-photos`:
--   warga/{warga_id}/{filename}
--   pickup/{driver_id}/{order_id}/{filename}
--   tps/{order_id}/{filename}

DROP POLICY IF EXISTS compost_photos_insert_warga ON storage.objects;
CREATE POLICY compost_photos_insert_warga
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'compost-photos'
    AND (storage.foldername(name))[1] = 'warga'
    AND (storage.foldername(name))[2] = auth.uid()::text
    AND public.current_user_role() = 'warga'
  );

DROP POLICY IF EXISTS compost_photos_insert_driver ON storage.objects;
CREATE POLICY compost_photos_insert_driver
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'compost-photos'
    AND (storage.foldername(name))[1] = 'pickup'
    AND (storage.foldername(name))[2] = auth.uid()::text
    AND public.current_user_role() = 'driver'
    AND EXISTS (
      SELECT 1
      FROM public.pickup_orders o
      WHERE o.id::text = (storage.foldername(name))[3]
        AND o.driver_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS compost_photos_insert_tps_admin ON storage.objects;
CREATE POLICY compost_photos_insert_tps_admin
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'compost-photos'
    AND (storage.foldername(name))[1] = 'tps'
    AND public.is_tps_or_admin()
  );

DROP POLICY IF EXISTS compost_photos_select_by_role ON storage.objects;
CREATE POLICY compost_photos_select_by_role
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'compost-photos'
    AND (
      public.is_tps_or_admin()
      OR (
        (storage.foldername(name))[1] = 'warga'
        AND (storage.foldername(name))[2] = auth.uid()::text
      )
      OR (
        (storage.foldername(name))[1] = 'pickup'
        AND (storage.foldername(name))[2] = auth.uid()::text
      )
      OR EXISTS (
        SELECT 1
        FROM public.pickup_orders o
        WHERE (o.photo_warga = name OR o.photo_pickup = name OR o.photo_tps = name)
          AND (
            (o.warga_id = auth.uid() AND public.is_active_user())
            OR (o.driver_id = auth.uid() AND public.current_user_role() = 'driver')
          )
      )
    )
  );

DROP POLICY IF EXISTS compost_photos_delete_admin_or_owner ON storage.objects;
CREATE POLICY compost_photos_delete_admin_or_owner
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'compost-photos'
    AND (
      public.is_admin()
      OR (
        (storage.foldername(name))[1] = 'warga'
        AND (storage.foldername(name))[2] = auth.uid()::text
      )
    )
  );

-- ─── 2. Seed app_settings resmi Desa Baha (idempoten) ───────────────────────
-- PENTING: admin_phone di bawah masih sementara ('081100000001').
-- Wajib diperbarui ke nomor WhatsApp resmi Admin Desa Baha sebelum rilis Play Store.
INSERT INTO public.app_settings (
  id,
  points_per_kg,
  bonus_min_kg,
  bonus_points,
  cukup_percent,
  daily_quota_kg,
  max_active_orders,
  redemption_valid_days,
  time_slots,
  banjar_list,
  service_days,
  admin_phone,
  office_address,
  office_hours
) VALUES (
  1,
  10,
  15,
  20,
  75,
  150,
  2,
  7,
  ARRAY['08.00 - 10.00', '10.00 - 12.00', '14.00 - 16.00'],
  ARRAY['Pengabetan', 'Kedua', 'Gegaran', 'Bedil', 'Busana Kaja', 'Busana Kelod', 'Cengkok'],
  ARRAY[1, 2, 3, 4, 5, 6]::smallint[],
  '081100000001',
  'Kantor Desa Baha, Kec. Mengwi, Kab. Badung, Bali',
  'Senin – Jumat, 08.00 – 14.00 WITA'
)
ON CONFLICT (id) DO NOTHING;

-- ─── 3. Seed riwayat tarif awal (idempoten) ─────────────────────────────────
INSERT INTO public.rate_versions (
  points_per_kg, bonus_min_kg, bonus_points, cukup_percent, changed_by
)
SELECT 10, 15, 20, 75, 'Sistem'
WHERE NOT EXISTS (SELECT 1 FROM public.rate_versions);

-- ─── 4. Seed katalog hadiah awal (idempoten per nama) ───────────────────────
INSERT INTO public.rewards (name, description, price, stock, category, is_active)
SELECT v.name, v.description, v.price, v.stock, v.category, true
FROM (VALUES
  ('Beras lokal 5 kg', 'Beras putih kualitas baik dari petani Desa Baha.', 550, 10, 'sembako'),
  ('Minyak goreng 1 liter', 'Minyak goreng kemasan pouch 1 liter untuk kebutuhan dapur.', 180, 15, 'sembako'),
  ('Gula pasir 1 kg', 'Gula pasir putih bersih kemasan 1 kg.', 140, 20, 'sembako'),
  ('Telur ayam 10 butir', 'Telur ayam segar dalam kemasan isi 10 butir.', 160, 12, 'sembako'),
  ('Kopi Baha 250 g', 'Kopi bubuk produksi UMKM Desa Baha.', 250, 10, 'sembako'),
  ('Sabun cuci piring 750 ml', 'Cairan pencuci piring kemasan pouch isi ulang 750 ml.', 100, 25, 'rumah_tangga'),
  ('Deterjen pakaian 800 g', 'Deterjen bubuk untuk mencuci pakaian sehari-hari.', 150, 20, 'rumah_tangga'),
  ('Sabun mandi isi 3', 'Paket 3 batang sabun mandi keluarga yang lembut dan harum.', 120, 20, 'rumah_tangga'),
  ('Pembersih lantai 780 ml', 'Cairan pembersih lantai harum segar kemasan pouch.', 130, 15, 'rumah_tangga')
) AS v(name, description, price, stock, category)
WHERE NOT EXISTS (
  SELECT 1 FROM public.rewards r WHERE lower(r.name) = lower(v.name)
);

-- ─── 5. Seed pengumuman awal (idempoten per judul) ──────────────────────────
INSERT INTO public.announcements (title, body, is_active, is_pinned)
SELECT v.title, v.body, true, v.is_pinned
FROM (VALUES
  (
    'Selamat datang di GoBaha',
    'Ubah sampah dapur menjadi kompos, setor lewat aplikasi, dan kumpulkan poin untuk ditukar hadiah di Kantor Desa Baha. Terima kasih sudah menjaga desa tetap bersih!',
    true
  ),
  (
    'Jadwal penjemputan',
    'Penjemputan kompos dilayani Senin – Sabtu pada jam yang Anda pilih. Siapkan kompos dalam karung/ember tertutup di depan rumah.',
    false
  )
) AS v(title, body, is_pinned)
WHERE NOT EXISTS (
  SELECT 1 FROM public.announcements a WHERE lower(a.title) = lower(v.title)
);
