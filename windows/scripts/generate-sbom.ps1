$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $root 'artifacts\sbom'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Write-Host '1/3 npm CycloneDX SBOM'
Push-Location $root
try {
    $npmSbom = & npm sbom --sbom-format cyclonedx --sbom-type application --package-lock-only
    if ($LASTEXITCODE -ne 0) { throw 'npm sbom failed' }
    $npmSbom | Set-Content -LiteralPath (Join-Path $outDir 'xnook-npm.cdx.json') -Encoding utf8NoBOM
}
finally { Pop-Location }

Write-Host '2/3 Cargo CycloneDX SBOM'
if (-not (Get-Command cargo-cyclonedx -ErrorAction SilentlyContinue)) {
    throw 'cargo-cyclonedx is missing. Install it with: cargo install cargo-cyclonedx --locked'
}
Push-Location $root
try {
    & cargo cyclonedx --manifest-path 'src-tauri\Cargo.toml' -q -f json `
        --override-filename 'xnook-rust.cdx' --spec-version 1.5 `
        --target 'x86_64-pc-windows-msvc' --license-strict
    if ($LASTEXITCODE -ne 0) { throw 'cargo cyclonedx failed' }
    Move-Item -LiteralPath (Join-Path $root 'src-tauri\xnook-rust.cdx.json') `
        -Destination (Join-Path $outDir 'xnook-rust.cdx.json') -Force
}
finally { Pop-Location }

Write-Host '3/3 SHA-256 manifest'
$lines = Get-ChildItem -LiteralPath $outDir -File -Filter '*.json' |
    Sort-Object Name |
    ForEach-Object {
        $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $($_.Name)"
    }
$lines | Set-Content -LiteralPath (Join-Path $outDir 'SHA256SUMS.txt') -Encoding ascii
$lines
Write-Host "SBOM written to $outDir"
