# Checklist QA & Kesiapan Rilis Production — GoBaha

Uji pada minimal **3–4 HP Android fisik** berbeda (Android 10–16, termasuk minimal 1 perangkat layar lebar/tablet bila tersedia).

## 1. Verifikasi Build & Keamanan
- [ ] `flutter analyze` menghasilkan `No issues found!`.
- [ ] `flutter test` lulus 100%.
- [ ] `android/key.properties` terisi dengan upload keystore produksi (bukan debug key).
- [ ] **Play App Signing** aktif di Play Console.
- [ ] Build `.aab` menggunakan `scripts/build_playstore_release.ps1` dengan `--dart-define=APP_ENV=prod`.
- [ ] Tidak ada akun bawaan PIN `123456` di mode produksi.
- [ ] Menu Admin → Data aplikasi **tidak** menampilkan tombol "Isi data contoh", daftar kredensial bawaan, maupun "Hapus semua data".
- [ ] `admin_phone` di Supabase `app_settings` sudah memakai nomor WhatsApp resmi Desa Baha (`082276939986`).
- [ ] Logo `gobaha.png` tampil tajam di Splash, Onboarding, Login, dan dialog Tentang Aplikasi.
- [ ] Font `Plus Jakarta Sans` tampil konsisten bahkan dalam mode pesawat (offline).

## 2. Pengujian Alur End-to-End Lintas Perangkat (Real-Time)
- [ ] **Warga (HP 1):** Daftar akun baru → langsung masuk tanpa verifikasi email → cek tautan *Kebijakan Privasi* terbuka di browser.
- [ ] **Warga (HP 1):** Buat setoran kompos + ambil foto via kamera & galeri → muncul di daftar aktif.
- [ ] **Petugas TPS 3R (HP 2):** Setoran baru langsung muncul → foto warga bisa dibuka → tugaskan ke Driver.
- [ ] **Driver (HP 3):** Tugas baru muncul → tes tombol Telepon, WhatsApp, dan Peta → klik *Mulai jemput* → ambil foto bukti → *Sudah diambil* → *Sudah diantar ke TPS 3R*.
- [ ] **Petugas TPS 3R (HP 2):** Terima & timbang kompos → kualitas Baik ≥ 15 kg → cek poin + bonus terhitung benar.
- [ ] **Warga (HP 1):** Saldo & mutasi poin bertambah real-time → tukar hadiah → dapat kode `TKR-XXXX` → stok berkurang.
- [ ] **Admin Desa (HP 4):** Cek kode `TKR-XXXX` → serahkan hadiah → status menjadi *Sudah diambil*.
- [ ] **Admin Desa (HP 4):** Ekspor laporan bulanan → tes tombol **Bagikan CSV** ke WhatsApp / Drive.

## 3. Edge Cases & Ketahanan Lapangan
- [ ] Pembatalan setoran oleh warga mengembalikan kuota harian TPS 3R.
- [ ] Pembatalan penukaran hadiah mengembalikan saldo poin & stok hadiah.
- [ ] Uji sinyal lemah/offline: muncul pesan Bahasa Indonesia yang jelas (tidak crash / layar blank).
- [ ] Uji rotasi/resize layar pada tablet/foldable (Android 16 compatibility).
- [ ] Aktifkan ukuran huruf **Sangat besar** di Profil (+ perbesar font sistem Android) — pastikan tidak ada `RenderFlex overflowed`.
- [ ] Uji **Hapus akun saya** dengan akun tes warga (verifikasi PIN salah ditolak; PIN benar menghapus data & mengembalikan ke Login; nomor yang dihapus tidak bisa login lagi).
- [ ] Uji FCM Push Notification setelah `android/app/google-services.json` dipasang (notifikasi diterima saat app di background).

## 4. Kepatuhan Play Console & Rollout
- [ ] `https://candragnawn.github.io/KomposBahaPrototype/legal/privacy.html` aktif (HTTP 200).
- [ ] `https://candragnawn.github.io/KomposBahaPrototype/legal/delete-account.html` aktif (HTTP 200).
- [ ] Formulir *Data Safety*, *Content Rating*, *Target Audience*, *Ads*, dan *App Access* terisi lengkap.
- [ ] Surat otorisasi Pemerintah Desa Baha siap jika diminta Google Play Review.
- [ ] **Internal Testing** lulus → **Closed Testing** (min. 12 tester × 14 hari berturut-turut untuk akun Developer Personal baru) → **Production staged rollout** (`20% → 50% → 100%`).
- [ ] Pantau **Android Vitals**: Crash rate `< 1,09%`, ANR rate `< 0,47%`.
