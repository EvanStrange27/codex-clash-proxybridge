# Internal helpers for Windows PowerShell 5.1 and PowerShell 7.
function Get-LocalMixedPort {
    param([string]$Server)
    $entries = @{}
    foreach ($part in ($Server -split ';')) {
        if ($part.Trim() -match '^(?:(https|http|socks)=)?(?:(?:https?|socks5h?)://)?(?:127\.0\.0\.1|localhost):(\d{1,5})/?$') {
            $key = [string]$Matches[1]
            $number = [int]$Matches[2]
            if ($number -ge 1 -and $number -le 65535) { $entries[$key] = $number }
        }
    }
    foreach ($key in @('socks', '', 'https', 'http')) {
        if ($entries.ContainsKey($key)) { return $entries[$key] }
    }
    return 0
}

function Get-ClashPort {
    $inet = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($inet.ProxyEnable -eq 1) { return Get-LocalMixedPort $inet.ProxyServer }
    return 0
}

function Test-LocalSocks {
    param([int]$Port)
    if ($Port -lt 1 -or $Port -gt 65535) { return $false }
    $tcp = [Net.Sockets.TcpClient]::new()
    try {
        if (-not $tcp.ConnectAsync('127.0.0.1', $Port).Wait(1800)) { return $false }
        $stream = $tcp.GetStream()
        $stream.ReadTimeout = 2000
        $stream.WriteTimeout = 2000
        $stream.Write([byte[]](5,1,0), 0, 3)
        return (($stream.ReadByte() -eq 5) -and ($stream.ReadByte() -eq 0))
    } catch { return $false } finally { $tcp.Dispose() }
}

function Select-RecentLogs {
    param([object[]]$Files)
    $Files | Group-Object Name | ForEach-Object {
        $_.Group | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 20
}

function Get-RemoteEvidence {
    param([string[]]$Lines, [DateTimeOffset]$Since)
    $states = @{}
    $timeouts = 0
    $lastEvent = $null
    foreach ($line in $Lines) {
        if ($line -notmatch '^(\d{4}-\d\d-\d\dT[\d:.]+Z)\s') { continue }
        $when = [DateTimeOffset]::MinValue
        if (-not [DateTimeOffset]::TryParse($Matches[1], [ref]$when) -or $when -lt $Since) { continue }
        if ($line -match 'remote_control_websocket\.connect_failed_before_open.*Opening handshake has timed out') {
            $timeouts++
        } elseif ($line -match 'app_server_connection\.state_changed.*\bhostId=remote-control:([^\s]+)') {
            $key = $Matches[1]
            if (!$states.ContainsKey($key) -or $states[$key].Time -le $when) {
                $ready = ($line -match '\bnext=connected\b') -and ($line -match '\binitialized=true\b')
                $states[$key] = @{Time=$when; Ready=$ready}
            }
        } else { continue }
        if ($null -eq $lastEvent -or $when -gt $lastEvent) { $lastEvent = $when }
    }
    # Never emit device identifiers, paths, log text or authentication headers.
    [pscustomobject]@{
        LastEventUtc = $(if ($lastEvent) { $lastEvent.UtcDateTime.ToString('o') })
        InitializedHosts = @($states.Values | Where-Object { $_.Ready }).Count
        TimedOutAttempts = $timeouts
    }
}
