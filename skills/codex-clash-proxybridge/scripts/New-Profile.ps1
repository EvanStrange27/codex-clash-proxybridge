[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutFile,
    [ValidateRange(1,65535)][int]$Port,
    [ValidateSet('ChatGPT.exe','Codex.exe')][string]$App = 'ChatGPT.exe'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LocalProxy.ps1"
if (-not $Port) { $Port = Get-ClashPort }
if (-not $Port) { throw 'No enabled loopback proxy found. Confirm the Clash mixed port and pass -Port.' }
if (-not (Test-LocalSocks $Port)) {
    throw 'SOCKS5 without authentication is unavailable on this loopback port. Check the Clash mixed port.'
}
$file = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
if ([IO.Path]::GetExtension($file) -ne '.pbprofile') { throw 'Use a .pbprofile file name.' }
$profileData = [ordered]@{
    Version = '1.0'
    Name = [IO.Path]::GetFileNameWithoutExtension($file)
    Language = 'zh'
    CloseToTray = $true
    IsTrafficLoggingEnabled = $true
    AutoClearConnectionLogs = $true
    LogEveryConnection = $false
    FontZoom = 100
    NextProxyConfigId = 2
    DefaultProxyConfigId = 1
    ProxyConfigs = @([ordered]@{
        Id=1; Name='Clash Verge'; Type='SOCKS5'; Host='127.0.0.1'; Port=[string]$Port
        Username=''; Password=''; SendDomainToProxy=$true
    })
    ProxyRules = @([ordered]@{
        Name='Codex Remote'; ProcessName=$App; TargetHosts='*'
        TargetDomains='chatgpt.com;codex-cloud-backend.chatgpt.com'
        TargetPorts='443'; Protocol='TCP'; Action='PROXY'
        ProxyConfigId=1; IsEnabled=$true; LocalhostViaProxy=$false
    })
    LogFilters = @([ordered]@{
        Mode='Include'; ProcessName=$App; Ip=''; Port='443'; Protocol='TCP'; Action='All'
    })
}
$body = $profileData | ConvertTo-Json -Depth 6
if ([IO.File]::Exists($file) -and [IO.File]::ReadAllText($file) -ceq $body) {
    Write-Output 'Profile already matches.'
    return
}
$bytes = [Text.Encoding]::UTF8.GetBytes($body)
$out = [IO.File]::Open($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try { $out.Write($bytes,0,$bytes.Length) } finally { $out.Dispose() }
Write-Output "Profile created for $App TCP/443 via SOCKS5 127.0.0.1:$Port. Import it in ProxyBridge."
