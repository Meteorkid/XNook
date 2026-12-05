param(
    [string[]]$Path = @(),
    [string]$Subject = 'CN=XNook Local Test, O=Meteorkid',
    [string]$Thumbprint = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$signingDir = Join-Path $root 'artifacts\signing'
New-Item -ItemType Directory -Force -Path $signingDir | Out-Null

if ($Path.Count -eq 0) {
    $package = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $version = $package.version
    $Path = @(
        (Join-Path $root 'src-tauri\target\release\xnook.exe'),
        (Join-Path $root "src-tauri\target\release\bundle\nsis\XNook_${version}_x64-setup.exe"),
        (Join-Path $root 'tools\caption-worker\bin\Release\caption-worker.exe')
    )
}

$files = foreach ($item in $Path) {
    if ($item -match '[*?[]') {
        Get-ChildItem -Path $item -ErrorAction SilentlyContinue -File -Force
    } else {
        Get-ChildItem -LiteralPath $item -ErrorAction SilentlyContinue -File -Force
    }
}
$files = @($files | Where-Object { $_.Extension -in '.exe', '.dll', '.msi' } | Sort-Object FullName -Unique)
if ($files.Count -eq 0) { throw 'No signable files found. Build the release first or pass -Path.' }

$cert = $null
if ($Thumbprint) {
    $cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object Thumbprint -eq $Thumbprint
}
if (-not $cert) {
    $cert = Get-ChildItem Cert:\CurrentUser\My |
        Where-Object { $_.Subject -eq $Subject -and $_.HasPrivateKey } |
        Sort-Object NotAfter -Descending |
        Select-Object -First 1
}
if (-not $cert) {
    Write-Host "Creating local code-signing certificate: $Subject"
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $Subject `
        -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy Exportable `
        -KeyUsage DigitalSignature -KeySpec Signature -NotAfter (Get-Date).AddYears(3)
}
if (-not $cert.HasPrivateKey) { throw 'The selected certificate has no private key.' }

Export-Certificate -Cert $cert -FilePath (Join-Path $signingDir 'local-test.cer') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $signingDir 'thumbprint.txt') -Value $cert.Thumbprint -Encoding ascii

$results = foreach ($file in $files) {
    $signature = Set-AuthenticodeSignature -FilePath $file.FullName -Certificate $cert `
        -HashAlgorithm SHA256
    [pscustomobject]@{
        File = $file.FullName
        Status = $signature.Status
        Thumbprint = $signature.SignerCertificate.Thumbprint
        Size = $file.Length
    }
}
$results | Format-Table -AutoSize
if ($results | Where-Object { $_.Status -notin 'Valid', 'UnknownError' }) {
    throw 'One or more files were not signed.'
}
Write-Host 'Signed with a local self-signed cert. UnknownError means the chain is not trusted;'
Write-Host 'this is expected for internal test builds. A purchased certificate is required for release.'
