param(
  [switch]$SkipTests,
  [switch]$SkipSign
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$key = $env:SOFTWARE_LICENSE_PUBLIC_KEY
if ([string]::IsNullOrWhiteSpace($key)) {
  throw 'SOFTWARE_LICENSE_PUBLIC_KEY is required for a paid Windows release. Set the Base64 32-byte Ed25519 public key.'
}
try { $raw = [Convert]::FromBase64String($key.Trim()) }
catch { throw 'SOFTWARE_LICENSE_PUBLIC_KEY must be standard Base64.' }
if ($raw.Length -ne 32 -or ($raw | Where-Object { $_ -ne 0 }).Count -eq 0) {
  throw 'SOFTWARE_LICENSE_PUBLIC_KEY must contain a non-placeholder 32-byte Ed25519 public key.'
}
$env:SOFTWARE_LICENSE_PUBLIC_KEY = $key.Trim()
Set-Location $root
if (-not $SkipTests) {
  npm run check
  if ($LASTEXITCODE -ne 0) { throw 'npm run check failed' }
  npm test
  if ($LASTEXITCODE -ne 0) { throw 'npm test failed' }
  cargo test --manifest-path src-tauri/Cargo.toml
  if ($LASTEXITCODE -ne 0) { throw 'cargo test failed' }
  cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
  if ($LASTEXITCODE -ne 0) { throw 'cargo clippy failed' }
}
npm run tauri build
if ($LASTEXITCODE -ne 0) { throw 'tauri build failed' }
if (-not $SkipSign) {
  ./scripts/sign-local.ps1
  if ($LASTEXITCODE -ne 0) { throw 'sign-local.ps1 failed' }
}
Write-Output "Built signed Windows release with embedded SOFTWARE_LICENSE_PUBLIC_KEY."
