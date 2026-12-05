# 采集 0.5.0 Windows 客户端启动、内存、安装包与前端包体预算。
# 仅测主进程；WebView2 子进程需在任务管理器中单独观察，不能拿主进程数字掩盖泄漏。
param(
  [string]$Exe = "$PSScriptRoot\..\src-tauri\target\release\xnook.exe",
  [int]$MaxStartupMs = 3000,
  [int]$MaxWorkingSetMb = 350,
  [int]$MaxInstallerMb = 12,
  [int]$MaxBundleKb = 360
)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Exe).Path
$installer = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..\src-tauri\target\release\bundle\nsis') -Filter 'XNook_*_x64-setup.exe' |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $installer) { throw '找不到 NSIS 安装包' }
$dist = Join-Path $PSScriptRoot '..\dist\assets'
$bundleKb = [math]::Round(((Get-ChildItem -LiteralPath $dist -File | Measure-Object Length -Sum).Sum / 1KB), 1)

Get-Process xnook -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 800
$watch = [Diagnostics.Stopwatch]::StartNew()
$process = Start-Process -FilePath $exe -PassThru
$startupMs = $null
while ($watch.ElapsedMilliseconds -lt 10000) {
  $process.Refresh()
  if ($process.HasExited) { throw "XNook 启动后退出了：$($process.ExitCode)" }
  if ($process.MainWindowHandle -ne [IntPtr]::Zero) { $startupMs = $watch.ElapsedMilliseconds; break }
  Start-Sleep -Milliseconds 50
}
if ($null -eq $startupMs) { Stop-Process -Id $process.Id -Force; throw 'XNook 10 秒内没有创建主窗口' }
Start-Sleep -Seconds 2
$process.Refresh()
$workingSetMb = [math]::Round($process.WorkingSet64 / 1MB, 1)
$installerMb = [math]::Round($installer.Length / 1MB, 2)
$result = [ordered]@{
  capturedAt = (Get-Date).ToUniversalTime().ToString('o')
  version = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
  startupMs = $startupMs
  workingSetMb = $workingSetMb
  installerMb = $installerMb
  bundleKb = $bundleKb
  budget = [ordered]@{ startupMs = $MaxStartupMs; workingSetMb = $MaxWorkingSetMb; installerMb = $MaxInstallerMb; bundleKb = $MaxBundleKb }
  pass = ($startupMs -le $MaxStartupMs -and $workingSetMb -le $MaxWorkingSetMb -and $installerMb -le $MaxInstallerMb -and $bundleKb -le $MaxBundleKb)
}
Stop-Process -Id $process.Id -Force
$outDir = Join-Path $PSScriptRoot '..\artifacts\perf'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $outDir 'windows-perf.json') -Encoding utf8
$result | Format-List
if (-not $result.pass) { exit 1 }
