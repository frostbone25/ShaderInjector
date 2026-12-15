param(
    [string]$gameDirectory = 'D:\SteamLibrary\steamapps\common\FINAL FANTASY VII REBIRTH\End\Binaries\Win64',
    [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'

$releaseDirectory = Join-Path $PSScriptRoot '..\x64\Optimized_20261212_Round3'
$candidatePath = Join-Path $releaseDirectory 'dsound.dll'
$installedPath = Join-Path $gameDirectory 'dsound.dll'
$manifest = Get-Content -LiteralPath "$candidatePath.release.json" -Raw | ConvertFrom-Json

#check both builds so a later injector update never gets overwritten by this local test
$candidateHash = (Get-FileHash -LiteralPath $candidatePath -Algorithm SHA256).Hash
$installedHash = (Get-FileHash -LiteralPath $installedPath -Algorithm SHA256).Hash

if ($candidateHash -ne $manifest.sha256)
{
    throw 'The local DLL does not match its release manifest.'
}

if ($installedHash -eq $candidateHash)
{
    Write-Output 'The optimized framework is already installed.'
    return
}

$knownBuilds = @(
    '1114680C548DD99A1FADDAB790378B7DBCCB58A3B87BE389A6BD7B048F6B535B'
    'CAE42B22122C99EF033EB362CF25BD5880DE687989AFACADF4E85414FFA8132C'
    '8AFBAE7A55C9D6C7E1A171182E5E8F79899575F609759063BC7441A083B5AAE4'
)

if ($installedHash -notin $knownBuilds)
{
    throw 'The installed injector changed since profiling. Check the builds before replacing it.'
}

if ($VerifyOnly)
{
    Write-Output 'Both builds verified. No files changed.'
    return
}

if (Get-Process -Name 'ff7rebirth_' -ErrorAction SilentlyContinue)
{
    throw 'Close FF7 Rebirth before installing the framework.'
}

#keep the previous proxy beside the game so rollback only needs a single file copy
$backupPath = Join-Path $gameDirectory ('dsound.before-performance-' + (Get-Date -Format 'yyyyMMdd-HHmmssfff') + '.bak')
Copy-Item -LiteralPath $installedPath -Destination $backupPath

if ((Get-FileHash -LiteralPath $backupPath).Hash -ne $installedHash)
{
    throw 'Backup verification failed. The game DLL is unchanged.'
}

try
{
    Copy-Item -LiteralPath $candidatePath -Destination $installedPath -Force

    if ((Get-FileHash -LiteralPath $installedPath).Hash -ne $candidateHash)
    {
        throw 'The installed DLL failed verification.'
    }
}
catch
{
    Copy-Item -LiteralPath $backupPath -Destination $installedPath -Force
    throw
}

Write-Output "Installed the optimized framework. Original saved at $backupPath"
