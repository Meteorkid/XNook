param(
    [Parameter(Mandatory = $true)][string]$Endpoint
)

# Forwards only Claude Code Stop events. The transcript is never read or uploaded.
try {
    $raw = [Console]::In.ReadToEnd()
} catch {
    exit 1
}
if ($raw.Length -gt 65536) { exit 1 }
try {
    $event = $raw | ConvertFrom-Json
} catch {
    exit 1
}
if ($null -eq $event -or $event.hook_event_name -ne 'Stop') { exit 0 }
if (-not (Test-Path -LiteralPath $Endpoint)) { exit 0 }

try {
    $config = Get-Content -LiteralPath $Endpoint -Raw -Encoding UTF8 | ConvertFrom-Json
    $port = [int]$config.port
    $token = [string]$config.token
} catch {
    exit 0
}
if ($port -lt 1 -or $port -gt 65535 -or [string]::IsNullOrWhiteSpace($token)) { exit 0 }

$session = [string]$event.session_id
$prompt = [string]$event.prompt_id
if ($session.Length -gt 0 -and $session.Length -le 128 -and $prompt.Length -gt 0 -and $prompt.Length -le 128) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($session + [char]0 + $prompt + [char]0 + 'Stop')
        $id = ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
} else {
    $id = [guid]::NewGuid().ToString()
}

$createdAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$payload = @{
    version = 1
    source = 'claude-code'
    id = $id
    title = 'Claude Code response completed'
    result = 'success'
    createdAt = $createdAt
    token = $token
} | ConvertTo-Json -Compress

$client = [System.Net.Sockets.TcpClient]::new()
try {
    $client.Connect('127.0.0.1', $port)
    $stream = $client.GetStream()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
} catch {
    # The app may be exiting or the receiver disabled; keep Claude quiet.
    exit 0
} finally {
    $client.Dispose()
}
exit 0
