# Panduan Formulir Kepatuhan Google Play Console — GoBaha

## 1. Data Safety (Keamanan Data)

| Pertanyaan | Jawaban |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (seluruh API Supabase, FCM, dan Sentry memakai HTTPS/TLS) |
| Which of the following methods of account creation does your app support? | **Username and password** (Nomor HP + PIN 6 angka) |
| Do you provide a way for users to request that their data is deleted? | **Yes** |
| Delete account URL | `https://candragnawn.github.io/KomposBahaPrototype/legal/delete-account.html` |
| Can users delete their account from inside the app? | **Yes** (`Profil → Akun → Hapus akun saya`) |

### Rincian Tipe Data yang Dikumpulkan

| Kategori | Tipe Data | Collected? | Shared? | Ephemeral? | Wajib/Opsional | Tujuan |
|---|---|---|---|---|---|---|
| Personal info | Name | Yes | No | No | Required | App functionality, Account management |
| Personal info | Phone number | Yes | No | No | Required | App functionality, Account management |
| Personal info | Address (banjar & alamat rumah) | Yes | No | No | Required | App functionality (penjemputan kompos) |
| Photos and videos | Photos | Yes | No | No | Required (saat setor/ambil) | App functionality (bukti kompos & penjemputan) |
| App info and performance | Crash logs | Yes *(if Sentry active)* | No | No | Optional/Automatic | App functionality / Diagnostics |
| Device or other IDs | Device or other IDs (FCM token) | Yes | No | No | Optional | App functionality (push notification status order) |

> **Catatan:** Data **tidak** dibagikan ke pihak ketiga untuk iklan/marketing (*Shared = No*; Supabase/Firebase/Sentry berstatus *service providers*). **Location (GPS)** = **No** (alamat diketik manual oleh warga).

---

## 2. Content Rating (IARC)
- **Category**: Utility, Productivity, Communication, or Other.
- Violence / Sexuality / Profanity / Controlled Substances / Gambling: **No** untuk semua.
- Does the app allow users to interact or exchange content with other users? **No** (hanya kirim setoran/pengaduan privat ke petugas desa).
- Does the app share user's physical location with other users? **No** (hanya alamat rumah yang diketik warga kepada driver yang ditugaskan).
- Does the app allow digital purchases? **No** (poin hanya diperoleh dari setor kompos fisik).
- **Hasil perkiraan**: `Everyone` / `3+`.

---

## 3. Target Audience & Content
- **Target age group**: **18 and over** (atau **13–15, 16–17, 18+** jika ingin remaja ikut membantu). Disarankan **18+** agar tidak terkena aturan *Designed for Families*.
- **Could your store listing appeal unintentionally to children?** **No**.

---

## 4. Ads & Financial / Health / Government Declarations
- **Ads**: **No** (tidak menampilkan iklan).
- **Financial features / Loans / Crypto**: **No** (poin kompos tidak bisa dicairkan menjadi uang tunai atau ditransfer antar warga).
- **Government apps**: Karena aplikasi mewakili layanan **Desa Baha / Kantor Desa Baha / TPS 3R Desa Baha**, jawab **Yes** jika diajukan sebagai aplikasi layanan resmi desa, dan unggah/siapkan surat otorisasi dari Pemerintah Desa Baha (gunakan template [government_authorization_letter_template.md](government_authorization_letter_template.md)).

---

## 5. App Access (Akun Demo untuk Tim Reviewer Google Play)
Karena login membutuhkan nomor HP + PIN 6 digit yang terdaftar, **wajib buat 1 akun demo Warga khusus reviewer** sebelum submit (jangan berikan akun Admin Desa!).

Instruksi yang ditempel di Play Console → *App access → All or some functionality is restricted → Add instructions*:
```text
Role: Resident (Warga)
Phone Number: <ISI_NOMOR_HP_DEMO_WARGA>
PIN (6 digits): <ISI_PIN_DEMO_WARGA>

Steps to test:
1. Open GoBaha app and tap "Lewati" / finish onboarding.
2. Enter the Phone Number and 6-digit PIN above, then tap "Masuk".
3. You can browse the home screen, view compost guidelines, rewards catalog, and test submitting a compost pickup or viewing account deletion under "Profil -> Akun -> Hapus akun saya".
Note: Please do not permanently delete the demo account during review.
```
