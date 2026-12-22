# Panduan Setup Backend Supabase — GoBaha

Project URL: `https://lhjqdcqnjganomjilqhw.supabase.co`
Kontak teknis: `kadekcandra1630@gmail.com`

Seluruh migrasi di folder ini dirancang untuk **Supabase PostgreSQL 15+**, tanpa akun dummy dan tanpa PIN default.

---

## 1. Struktur File Migrasi

Jalankan berurutan dari `001` hingga `004`:

| File | Isi |
|---|---|
| `migrations/001_initial_schema.sql` | 12 tabel ternormalisasi, sequence (`KB-XXXX`, `PGD-XXX`), constraint integritas, indeks, trigger `updated_at`, trigger `auth.users` → `public.users`, dan Realtime publication. |
| `migrations/002_rls_policies.sql` | RLS aktif di semua 12 tabel, helper non-rekursif, trigger proteksi kolom sensitif (`points`, `role`, `is_active`), dan policy ketat per peran (`warga`, `driver`, `tps`, `admin`). |
| `migrations/003_atomic_rpcs.sql` | RPC atomik dengan `FOR UPDATE` & advisory lock (`create_pickup_order`, `verify_order_and_award_points`, `redeem_reward`, `cancel_redemption`, `complete_redemption`, `expire_overdue_redemptions`, `delete_own_account`, + RPC operasional lain). |
| `migrations/004_storage_and_seed.sql` | Bucket privat `compost-photos` + storage RLS policy per peran, seed `app_settings` resmi Desa Baha, `rate_versions`, 9 hadiah, dan 2 pengumuman awal. |

---

## 2. Menjalankan Migrasi

### Opsi A — Supabase Dashboard (SQL Editor)
1. Buka **Dashboard Supabase → SQL Editor → New Query**.
2. Salin & jalankan seluruh isi file **satu per satu secara berurutan**:
   1. `001_initial_schema.sql`
   2. `002_rls_policies.sql`
   3. `003_atomic_rpcs.sql`
   4. `004_storage_and_seed.sql`
3. Pastikan setiap query berakhir `Success. No rows returned`.

### Opsi B — Supabase CLI
```bash
supabase login
supabase link --project-ref lhjqdcqnjganomjilqhw
supabase db push
```
*(Salin/arahkan `supabase/migrations` ke `backend/supabase/migrations` bila memakai struktur CLI standar.)*

---

## 3. Konfigurasi Supabase Auth

Karena warga Desa Baha masuk menggunakan **Nomor HP + PIN 6 digit** (dipetakan di aplikasi menjadi email sintetis `08xxxxxxxxxx@gobaha.id`), atur di **Authentication → Sign In / Providers → Email**:

- **Enable Email provider**: `ON`
- **Confirm email**: `OFF` *(penting agar warga bisa langsung masuk tanpa verifikasi email sintetis)*
- **Minimum password length**: `6`
- **Rate Limiting** (`Authentication → Rate Limits`): pastikan proteksi brute-force aktif (disarankan maks 5–10 percobaan gagal per menit per IP).

---

## 4. Setup `pg_cron` (Kedaluwarsa Kode Penukaran Otomatis)

Aktifkan ekstensi **`pg_cron`** di **Database → Extensions**, lalu jalankan di SQL Editor:

```sql
CREATE EXTENSION IF NOT EXISTS pg_cron;

SELECT cron.schedule(
  'gobaha-expire-redemptions',
  '*/15 * * * *',
  $$SELECT public.expire_overdue_redemptions();$$
);
```

Untuk memeriksa jadwal aktif:
```sql
SELECT jobid, jobname, schedule, command, active FROM cron.job;
```

---

## 5. Membuat Akun Admin Desa, Petugas TPS 3R & Driver (Aman)

Jangan pernah menaruh password/PIN staf di Git atau file SQL migrasi.

1. Buka **Authentication → Users → Add user → Create new user**:
   - Email: `<nomor_hp>@gobaha.id` (contoh format: `081234567890@gobaha.id`)
   - Password: PIN/password kuat minimal 6 karakter (simpan di password manager desa)
   - Centang **Auto Confirm User**
2. Trigger `on_auth_user_created` akan otomatis membuat baris di `public.users` dengan peran `warga`.
3. Promosikan peran & lengkapi data profil melalui SQL Editor (dijalankan dengan hak `postgres`):

```sql
SELECT set_config('app.bypass_user_guard', 'on', true);

UPDATE public.users
SET role = 'admin', -- ganti sesuai kebutuhan: 'admin' | 'tps' | 'driver'
    name = 'Admin Desa Baha',
    phone = '081234567890',
    banjar = 'Kantor Desa',
    address = 'Kantor Desa Baha, Kec. Mengwi, Kab. Badung, Bali',
    vehicle = '' -- isi plat nomor jika role = 'driver'
WHERE id = '<UUID_DARI_AUTH_USERS>';
```

---

## 6. Keamanan & Catatan Pra-Produksi

- **Ganti nomor WA admin sementara** (`081100000001`) di `public.app_settings` sebelum rilis Play Store:
  ```sql
  UPDATE public.app_settings
  SET admin_phone = '08xxxxxxxxxx'
  WHERE id = 1;
  ```
- **Jangan pernah menaruh `service_role` key di aplikasi Flutter.** Gunakan hanya `SUPABASE_URL` dan publishable/anon key lewat `--dart-define`.
- **Hapus akun dari sisi Auth (opsional/lengkap):** RPC `public.delete_own_account()` menghapus seluruh PII dari `public.users`, menganonimkan histori transaksi TPS, dan membatalkan setoran/penukaran yang belum berjalan. Untuk menghapus baris di `auth.users` sepenuhnya, jalankan Edge Function `delete-auth-user` dengan `service_role` setelah RPC sukses.
- **Backup:** Aktifkan Daily Backups pada proyek Supabase sebelum operasional penuh di Desa Baha.
