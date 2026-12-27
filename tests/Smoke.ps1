# Works without Clash, ProxyBridge, Pester or an internet connection.
$ErrorActionPreference = 'Stop'
$scripts = Join-Path $PSScriptRoot '..\skills\codex-clash-proxybridge\scripts'
. "$scripts\LocalProxy.ps1"
function Assert-Case([bool]$Condition, [string]$Case) {
    if (!$Condition) { throw "Failed: $Case" }
}
Assert-Case ((Get-LocalMixedPort '127.0.0.1:10810') -eq 10810) 'Read mixed port'
Assert-Case ((Get-LocalMixedPort 'http=localhost:8080;socks=127.0.0.1:1081') -eq 1081) 'Prefer SOCKS'
foreach ($value in @('proxy.example.invalid:8080','127.0.0.1:70000','localhost:0','localhost:8080/extra','')) {
    Assert-Case ((Get-LocalMixedPort $value) -eq 0) 'Reject remote or invalid server'
}
$since = [DateTimeOffset]::Parse('2025-01-01T12:00:00Z')
$logs = @(1..22 | ForEach-Object {
    [pscustomobject]@{Name=('a{0}.log' -f $_); LastWriteTimeUtc=$since.AddMinutes($_)}
})
$logs += [pscustomobject]@{Name='z.log'; LastWriteTimeUtc=$since.AddHours(1)}
$logs += [pscustomobject]@{Name='z.log'; LastWriteTimeUtc=$since}
$latest = @(Select-RecentLogs -Files $logs)
Assert-Case ($latest.Count -eq 20 -and $latest[0].Name -eq 'z.log' -and $latest[19].Name -eq 'a4.log') 'Newest unique desktop logs across duplicate paths'
$state = 'info [AppServerConnection] app_server_connection.state_changed'
$sample = @(
    "2025-01-01T11:59:00.000Z $state hostId=remote-control:old initialized=true next=connected",
    "2025-01-01T12:00:01.000Z $state hostId=durable initialized=true next=connected",
    "2025-01-01T12:00:05.000Z $state hostId=remote-control:first initialized=false next=error",
    "2025-01-01T12:00:02.000Z $state hostId=remote-control:first initialized=true next=connected",
    "2025-01-01T12:00:04.000Z $state hostId=remote-control:second initialized=true next=connected",
    '2025-01-01T12:00:03.000Z warning remote_control_websocket.connect_failed_before_open errorMessage="Opening handshake has timed out"'
)
$report = Get-RemoteEvidence -Lines $sample -Since $since
Assert-Case ($report.InitializedHosts -eq 1 -and $report.TimedOutAttempts -eq 1) 'Per-host state and failure count'
Assert-Case (($report | ConvertTo-Json) -notmatch 'first|second|remote-control:') 'No device identifiers'
$emptyReport = Get-RemoteEvidence -Lines @() -Since $since
Assert-Case ($emptyReport.InitializedHosts -eq 0 -and !$emptyReport.LastEventUtc) 'Missing log evidence'

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start()
$portNum = $listener.LocalEndpoint.Port
$worker = [PowerShell]::Create()
$path = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N') + '.pbprofile')
try {
    $null = $worker.AddScript({
        param($server)
        foreach ($auth in @(0,0,0,255)) {
            $client = $server.AcceptTcpClient()
            try {
                $stream = $client.GetStream()
                $stream.ReadTimeout = 2500
                if ($stream.ReadByte() -ne 5 -or $stream.ReadByte() -ne 1 -or $stream.ReadByte() -ne 0) {
                    throw 'Incorrect SOCKS greeting'
                }
                $stream.Write([byte[]](5,$auth),0,2)
            } finally { $client.Dispose() }
        }
    }).AddArgument($listener)
    $pending = $worker.BeginInvoke()
    & "$scripts\New-Profile.ps1" -OutFile $path -Port $portNum
    $profileDoc = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    $proxy = $profileDoc.ProxyConfigs[0]
    $rule = $profileDoc.ProxyRules[0]
    Assert-Case ($proxy.Host -eq '127.0.0.1' -and $proxy.Port -eq [string]$portNum -and $proxy.SendDomainToProxy) 'Use selected local port and remote DNS'
    Assert-Case ($rule.ProcessName -eq 'ChatGPT.exe' -and $rule.TargetPorts -eq '443' -and $rule.Protocol -eq 'TCP') 'Narrow desktop scope'
    Assert-Case ($rule.TargetDomains -eq 'chatgpt.com;codex-cloud-backend.chatgpt.com' -and !$rule.LocalhostViaProxy) 'Exact domains, no loopback'
    Assert-Case ($profileDoc.CloseToTray -and $rule.ProxyConfigId -eq $proxy.Id) 'Tray and linked proxy'
    & "$scripts\New-Profile.ps1" -OutFile $path -Port $portNum
    [IO.File]::WriteAllText($path,'keep existing profile')
    $refused = $false
    try { & "$scripts\New-Profile.ps1" -OutFile $path -Port $portNum } catch { $refused = $true }
    Assert-Case ($refused -and [IO.File]::ReadAllText($path) -eq 'keep existing profile') 'Never overwrite a different file'
    Assert-Case (!(Test-LocalSocks $portNum)) 'Reject SOCKS auth failure'
    if (!$pending.AsyncWaitHandle.WaitOne(3000)) { throw 'Loopback fixture timed out' }
    $null = $worker.EndInvoke($pending)
    Assert-Case (!$worker.HadErrors) 'Loopback server'
} finally {
    $listener.Stop()
    $worker.Dispose()
    if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
}
Write-Output 'All checks passed.'
