param(
  [string]$SupabaseUrl = $env:SUPABASE_URL,
  [string]$SupabaseAnonKey = $env:SUPABASE_ANON_KEY,
  [string]$SentryDsn = $env:SENTRY_DSN,
  [switch]$SkipChecks
)

$ErrorActionPreference = 'Stop'

Write-Host '=== GoBaha Play Store Release Builder ===' -ForegroundColor Green

# 1. Validasi android/key.properties
$keyPropsPath = Join-Path $PSScriptRoot '..\android\key.properties'
if (-not (Test-Path $keyPropsPath)) {
  throw "File android/key.properties tidak ditemukan! Salin android/key.properties.example menjadi android/key.properties dan isi path keystore produksi."
}
$keyPropsContent = Get-Content $keyPropsPath -Raw
if ($keyPropsContent -match 'GANTI_DENGAN_PASSWORD') {
  throw "android/key.properties masih berisi nilai placeholder. Isi dengan password keystore asli."
}

# 2. Validasi environment produksi
if ([string]::IsNullOrWhiteSpace($SupabaseUrl) -or [string]::IsNullOrWhiteSpace($SupabaseAnonKey)) {
  throw "SUPABASE_URL dan SUPABASE_ANON_KEY wajib diisi (parameter atau environment variable)."
}

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
Push-Location $repoRoot
try {
  if (-not $SkipChecks) {
    Write-Host "`n[1/4] Menjalankan flutter analyze..." -ForegroundColor Cyan
    flutter analyze
    if ($LASTEXITCODE -ne 0) { throw "flutter analyze gagal." }

    Write-Host "`n[2/4] Menjalankan flutter test..." -ForegroundColor Cyan
    flutter test
    if ($LASTEXITCODE -ne 0) { throw "flutter test gagal." }
  } else {
    Write-Host "`n[1-2/4] SkipChecks aktif — melewati analyze & test." -ForegroundColor Yellow
  }

  Write-Host "`n[3/4] Build Android App Bundle (.aab) terobfuskasi..." -ForegroundColor Cyan
  $defines = @(
    "--dart-define=APP_ENV=prod",
    "--dart-define=SUPABASE_URL=$SupabaseUrl",
    "--dart-define=SUPABASE_ANON_KEY=$SupabaseAnonKey"
  )
  if (-not [string]::IsNullOrWhiteSpace($SentryDsn)) {
    $defines += "--dart-define=SENTRY_DSN=$SentryDsn"
  }

  flutter build appbundle --release --obfuscate --split-debug-info=build/symbols @defines
  if ($LASTEXITCODE -ne 0) { throw "flutter build appbundle gagal." }

  Write-Host "`n[4/4] Memverifikasi artefak .aab..." -ForegroundColor Cyan
  $aabPath = Join-Path $repoRoot 'build\app\outputs\bundle\release\app-release.aab'
  if (-not (Test-Path $aabPath)) {
    throw "Artefak app-release.aab tidak ditemukan di $aabPath"
  }

  $aabSizeMb = [math]::Round((Get-Item $aabPath).Length / 1MB, 2)
  Write-Host "  Ukuran AAB : $aabSizeMb MB"
  if ($aabSizeMb -gt 50) {
    Write-Warning "Ukuran AAB > 50 MB. Pertimbangkan optimasi tambahan."
  }

  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($aabPath)
  try {
    $hasArm64 = $zip.Entries | Where-Object { $_.FullName -like 'base/lib/arm64-v8a/*' } | Select-Object -First 1
    $hasLogo = $zip.Entries | Where-Object { $_.FullName -eq 'base/assets/flutter_assets/assets/images/gobaha.png' } | Select-Object -First 1
    if (-not $hasArm64) { throw "ABI 64-bit (arm64-v8a) tidak ditemukan di dalam .aab!" }
    if (-not $hasLogo) { throw "Asset logo lowercase gobaha.png tidak ditemukan di dalam .aab!" }
    Write-Host "  ABI 64-bit : OK (arm64-v8a)" -ForegroundColor Green
    Write-Host "  Asset Logo : OK (gobaha.png lowercase)" -ForegroundColor Green
  } finally {
    $zip.Dispose()
  }

  if (Get-Command keytool -ErrorAction SilentlyContinue) {
    $certOut = & keytool -printcert -jarfile $aabPath 2>&1 | Out-String
    if ($certOut -match 'CN=Android Debug') {
      throw "AAB ditandatangani dengan DEBUG KEY! Periksa android/key.properties."
    }
    Write-Host "  Signing    : OK (bukan debug key)" -ForegroundColor Green
  } else {
    Write-Warning "keytool tidak ditemukan di PATH — lewati inspeksi sertifikat."
  }

  Write-Host "`n=== BUILD RILIS BERHASIL ===" -ForegroundColor Green
  Write-Host "AAB          : $aabPath"
  Write-Host "Dart Symbols : $(Join-Path $repoRoot 'build\symbols')"
  Write-Host "R8 Mapping   : $(Join-Path $repoRoot 'build\app\outputs\mapping\release\mapping.txt')"
  Write-Host "Native Syms  : $(Join-Path $repoRoot 'build\app\outputs\native-debug-symbols\release\native-debug-symbols.zip')"
} finally {
  Pop-Location
}
