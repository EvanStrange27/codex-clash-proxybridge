[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Directory,
    [ValidateRange(1,65535)][int]$Port
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LocalProxy.ps1"
$arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
if ($arch -ne 'AMD64') { throw 'This release is for x64 Windows only.' }

# Pin the tested Windows artifact, not the repository's cross-platform "latest" tag.
$name = 'ProxyBridge-Setup-4.4.0.exe'
$url = "https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.4.0_Windows/$name"
$pin = '9215b580de4e98e8d28c88273137aa642cda05a23eab5ff9fa7c3cf500d24a5a'
$dest = Join-Path (Resolve-Path -LiteralPath $Directory).ProviderPath $name
$file = $dest
if (-not (Test-Path -LiteralPath $dest)) {
    if (-not $Port) { $Port = Get-ClashPort }
    if (-not (Test-LocalSocks $Port)) { throw 'Confirm the local Clash mixed port first.' }
    $file = Join-Path (Split-Path -Parent $dest) ([guid]::NewGuid().ToString('N') + '.download')
    & curl.exe --disable --silent --show-error --fail --location --proto '=https' --proto-redir '=https' --noproxy 'unused.invalid' --proxy "socks5h://127.0.0.1:$Port" --connect-timeout 12 --max-time 90 --output $file $url
    if ($LASTEXITCODE -ne 0) { throw 'Download failed. Do not open the partial file.' }
}
if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $pin) {
    throw 'The file does not match the official Windows release. Do not run it.'
}
if ($file -ne $dest) {
    Set-Content -LiteralPath $file -Stream Zone.Identifier -Value @('[ZoneTransfer]','ZoneId=3',"HostUrl=$url") -Encoding ASCII
    [IO.File]::Move($file,$dest)
}
$signature = Get-AuthenticodeSignature -LiteralPath $dest
if ($signature.Status -ne 'Valid') { throw 'Windows could not validate the Authenticode signature. Do not run the installer.' }
Write-Output "Verified $name (SHA-256 and Windows signature). Nothing was launched."
