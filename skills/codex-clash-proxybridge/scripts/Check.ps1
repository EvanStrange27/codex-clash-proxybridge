[CmdletBinding()]
param(
    [ValidateRange(1,65535)][int]$Port,
    [ValidateSet('ChatGPT.exe','Codex.exe')][string]$App = 'ChatGPT.exe',
    [DateTimeOffset]$Since = [DateTimeOffset]::Now.AddMinutes(-10),
    [switch]$Probe
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LocalProxy.ps1"
$systemPort = Get-ClashPort
if (-not $Port) { $Port = $systemPort }
$socks = Test-LocalSocks $Port
$homeDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
$dotenv = Join-Path $homeDir '.env'
$keys = @()
if (Test-Path -LiteralPath $dotenv -PathType Leaf) {
    $keys = @(foreach ($line in [IO.File]::ReadAllLines($dotenv)) {
        if ($line -match '^\s*(?:export\s+)?((?:http|https|all|no)_proxy)\s*=') { $Matches[1] }
    })
}
$inherited = @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY' | Where-Object {
    [Environment]::GetEnvironmentVariable($_,'Process')
})
$processes = @(Get-Process -Name 'ChatGPT','Codex' -ErrorAction SilentlyContinue)
$client = Get-Process -Name 'ProxyBridge' -ErrorAction SilentlyContinue | Select-Object -First 1
$service = Get-Service -Name 'ProxyBridgeSvc' -ErrorAction SilentlyContinue
$startup = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'ProxyBridge' -ErrorAction SilentlyContinue).ProxyBridge
$approved = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' -Name 'ProxyBridge' -ErrorAction SilentlyContinue).ProxyBridge
$profileOk = $false
$tray = $null
$folder = Join-Path $env:APPDATA 'ProxyBridge'
try {
    $settings = Get-Content -LiteralPath "$folder\settings.json" -Encoding UTF8 -Raw | ConvertFrom-Json
    $name = $settings.ActiveProfileName
    if (!$name) { $name = 'Default' }
    if ($name -match '[/\\:]') { throw 'Invalid profile name' }
    $data = Get-Content -LiteralPath (Join-Path "$folder\profiles" "$name.pbprofile") -Encoding UTF8 -Raw | ConvertFrom-Json
    $tray = $data.CloseToTray
    $ids = @($data.ProxyConfigs | Where-Object {
        $_.Type -eq 'SOCKS5' -and $_.Host -eq '127.0.0.1' -and $_.Port -eq [string]$Port -and $_.SendDomainToProxy
    } | ForEach-Object { $_.Id })
    foreach ($r in $data.ProxyRules) {
        $hosts = @($r.TargetDomains -split '[;,\s]+' | Where-Object { $_ })
        $ref = if ($r.ProxyConfigId) { $r.ProxyConfigId } else { $data.DefaultProxyConfigId }
        if ($r.ProcessName -eq $App -and $r.IsEnabled -and
            $r.Protocol -eq 'TCP' -and $r.TargetPorts -eq '443' -and $r.Action -eq 'PROXY' -and
            !$r.LocalhostViaProxy -and $ids -contains $ref -and $r.TargetHosts -in @('*','') -and
            $hosts.Count -eq 2 -and $hosts -contains 'chatgpt.com' -and $hosts -contains 'codex-cloud-backend.chatgpt.com') {
            $profileOk = $true
        }
    }
} catch { $profileOk = $null }

# Read recent desktop logs only. Deduplicate names because a packaged app can show both paths.
$paths = @("$env:LOCALAPPDATA\Codex\Logs", "$env:LOCALAPPDATA\ChatGPT\Logs")
foreach ($pkg in @(Get-ChildItem -Path "$env:LOCALAPPDATA\Packages\OpenAI.Codex_*" -Directory -ErrorAction SilentlyContinue)) {
    $paths += Join-Path $pkg.FullName 'LocalCache\Local\Codex\Logs'
}
$logs = @(foreach ($dir in $paths) {
    if (Test-Path -LiteralPath $dir) {
        Get-ChildItem -LiteralPath $dir -File -Filter '*.log' -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTimeUtc -ge $Since.UtcDateTime -and $_.Length -gt 0 }
    }
})
$chosen = @(Select-RecentLogs -Files $logs)
$events = @(foreach ($file in $chosen) {
    Get-Content -LiteralPath $file.FullName -Encoding UTF8 -Tail 6000 -ErrorAction SilentlyContinue |
        Where-Object { $_ -match 'remote_control_websocket\.connect_failed_before_open|app_server_connection\.state_changed.*hostId=remote-control:' }
})
$remote = Get-RemoteEvidence -Lines $events -Since $Since
$connections = 0
$owners = @()
if ($Port) {
    $owners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue |
        ForEach-Object { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName } | Sort-Object -Unique)
    $ids = @(Get-Process -Name ProxyBridge,ProxyBridgeSvc -ErrorAction SilentlyContinue | ForEach-Object Id)
    $connections = @(Get-NetTCPConnection -RemoteAddress '127.0.0.1' -RemotePort $Port -State Established -ErrorAction SilentlyContinue |
        Where-Object { $_.OwningProcess -in $ids }).Count
}
$probeResult = 'Skipped'
if ($Probe -and $socks) {
    $url = 'https://chatgpt.com/backend-api/codex/remote/control/client'
    $key = [Convert]::ToBase64String([guid]::NewGuid().ToByteArray())
    $code = & curl.exe --disable --silent --connect-timeout 5 --max-time 12 --http1.1 --output NUL --write-out '%{http_code}' --noproxy 'unused.invalid' --proxy "socks5h://127.0.0.1:$Port" -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H "Sec-WebSocket-Key: $key" $url
    $probeResult = if ($LASTEXITCODE -eq 0) { "HTTP $code" } else { "curl exit $LASTEXITCODE" }
}
[pscustomobject]@{
    SystemLoopbackPort = $systemPort
    CheckedPort = $Port
    ListenerProcesses = $owners -join ','
    LocalSocks5 = $socks
    UnauthenticatedProbe = $probeResult
    DesktopAndCliProcessNames = ($processes.ProcessName | Sort-Object -Unique) -join ','
    ExpectedDesktopApp = $App
    DotEnvProxyKeys = $keys -join ','
    InheritedProxyKeys = $inherited -join ','
    ProxyBridgeRunning = [bool]$client
    EngineRunning = $service.Status -eq 'Running'
    ProfileRulePresent = $profileOk
    CloseToTray = $tray
    StartupMinimized = [bool]($startup -match '(?i)ProxyBridge\.exe"?\s+--minimized(?:\s|$)')
    StartupDisabledByWindows = [bool]($approved -and $approved[0] -in @(3,7))
    ProxyBridgeLoopbackSockets = $connections
    SinceUtc = $Since.UtcDateTime.ToString('o')
    RecentLogsScanned = $chosen.Count
    LastRemoteEventUtc = $remote.LastEventUtc
    RecentInitializedHosts = $remote.InitializedHosts
    RemoteTimeouts = $remote.TimedOutAttempts
}
