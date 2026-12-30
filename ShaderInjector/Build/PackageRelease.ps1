# Package one prepared shader preset for both installation methods.
# Run after FinalizeRelease.ps1 so the two archives use the same finalized DLL.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PayloadDirectory,

    [string]$TargetPath,
    [string]$OutputDirectory,

    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_-]*$')]
    [string]$Variant,

    # Independent of product version. Keep this stable across compatible builds.
    [ValidatePattern('\A[A-Za-z0-9_-][A-Za-z0-9._-]{0,63}\z')]
    [string]$ShaderCacheRevision = "1"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

if (!$TargetPath) { $TargetPath = Join-Path $PSScriptRoot "..\..\x64\Release\dsound.dll" }
$dll = Get-Item -LiteralPath $TargetPath
if (!$OutputDirectory) { $OutputDirectory = Join-Path $dll.DirectoryName "Packages" }
$release = Get-Content -LiteralPath "$TargetPath.release.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$checksum = (Get-Content -LiteralPath "$TargetPath.sha256" -Raw).Trim()
$hash = (Get-FileHash -LiteralPath $dll.FullName -Algorithm SHA256).Hash
if ($dll.Name -ne "dsound.dll" -or $release.fileName -ne $dll.Name -or
    $release.productName -ne "Shader Injector" -or $release.productVersion -ne $dll.VersionInfo.ProductVersion -or
    $release.sha256 -ne $hash -or $checksum -ne "$hash  dsound.dll") {
    throw "DLL and release metadata do not match. Run FinalizeRelease.ps1 on the release build first."
}
if ($release.authenticode.valid -or $env:SHADER_INJECTOR_REQUIRE_SIGNING -eq "1") {
    if (!$release.authenticode.valid -or (Get-AuthenticodeSignature -LiteralPath $dll.FullName).Status -ne "Valid") {
        throw "Release signature verification failed."
    }
} else {
    Write-Warning "Unsigned DLL. These archives are for local testing only."
}

$version = [version]$release.productVersion
if ($version.Revision -eq 0) { $version = $version.ToString(3) }
$name = "shader-injector-" + $version.ToString().Replace(".", "-")
if ($Variant) { $name += "-$Variant" }

# Only take runtime data from the preset, never a previous DLL or a build directory.
$assets = Get-Item -LiteralPath (Join-Path $PayloadDirectory "ShaderInjector")
if (Test-Path -LiteralPath (Join-Path $assets.FullName "ShaderInjector.vcxproj")) {
    throw "Point -PayloadDirectory at the staged preset, not the source checkout."
}
$ini = Join-Path $PayloadDirectory "ShaderInjector.ini"
$files = [ordered]@{}
$folders = [Collections.Generic.List[string]]::new()
function Add-Assets([IO.DirectoryInfo]$Directory) {
    if ($Directory.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Linked directory in preset: $Directory"
    }
    $relative = $Directory.FullName.Substring($assets.FullName.Length).Replace("\", "/")
    $prefix = "ShaderInjector$relative/"
    $folders.Add($prefix)
    foreach ($item in Get-ChildItem -LiteralPath $Directory.FullName -Force) {
        if ($item.PSIsContainer) {
            Add-Assets $item
        } elseif ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Linked file in preset: $item"
        } else {
            $files.Add($prefix + $item.Name, $item.FullName)
        }
    }
}
Add-Assets $assets
if (!$files.Count) { throw "The ShaderInjector folder is empty." }
if (Test-Path -LiteralPath $ini -PathType Leaf) {
    $settings = Get-Item -LiteralPath $ini
    if ($settings.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked settings file: $ini" }
    $files.Add("ShaderInjector.ini.defaults", $settings.FullName)
}

$manifest = [ordered]@{
    schema = 2
    id = "shaderinjector"
    icon = "graphics"
    name = "Shader Injector"
    version = $version.ToString()
    description = "Loads shader replacements at startup."
    shaderCache = [ordered]@{ revision = $ShaderCacheRevision }
    management = [ordered]@{
        type = "native"
        phase = "preMount"
        adapter = "dualMode"
        binary = "dsound.dll"
        standaloneSha256 = $hash.ToLowerInvariant()
    }
} | ConvertTo-Json -Depth 3

$modRoot = "End/Mods/ShaderInjector/"
$dataRoot = "End/Binaries/Win64/"
function Write-Package([string]$Path, [bool]$Managed) {
    $binaryRoot = if ($Managed) { $modRoot } else { $dataRoot }
    $zip = [IO.Compression.ZipFile]::Open($Path, "Create")
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $dll.FullName, $binaryRoot + "dsound.dll")
        foreach ($suffix in ".sha256", ".release.json") {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $dll.FullName + $suffix, $modRoot + "dsound.dll" + $suffix)
        }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, (Join-Path $PSScriptRoot "..\Integration\reLink\sdk\LICENSE"), $modRoot + "reLink-SDK-LICENSE.txt")
        foreach ($folder in $folders) {
            $zip.CreateEntry($dataRoot + $folder).LastWriteTime = $dll.LastWriteTime
        }
        foreach ($file in $files.GetEnumerator()) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $file.Value, $dataRoot + $file.Key)
        }
        $entry = $zip.CreateEntry($modRoot + "reLink.json")
        $entry.LastWriteTime = $dll.LastWriteTime
        $stream = $entry.Open()
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes($manifest)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    } finally { $zip.Dispose() }
}

# Read the completed archives back. Only the single DLL entry may move.
function Get-PackageIndex([string]$Path, [string]$ExpectedDll) {
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    $index = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    try {
        foreach ($entry in $zip.Entries) {
            $key = $entry.FullName
            if ($entry.Name -eq 'dsound.dll') {
                if ($key -cne $ExpectedDll) { throw "Unexpected DLL at $key" }
                $key = 'dsound.dll'
            }
            $stream = $entry.Open()
            try {
                $digest = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
            } finally { $stream.Dispose() }
            $index.Add($key, $digest)
        }
        if ($index['dsound.dll'] -ne $hash) { throw "Packaged DLL does not match the release." }
        return $index
    } finally {
        $sha.Dispose()
        $zip.Dispose()
    }
}

$output = New-Item -ItemType Directory -Path $OutputDirectory -Force
if ($output.FullName.StartsWith($assets.FullName + "\", [StringComparison]::OrdinalIgnoreCase) -or
    $output.FullName -eq $assets.FullName) {
    throw "Choose an output directory outside the ShaderInjector assets."
}
$standalone = Join-Path $output.FullName "$name-standalone.zip"
$managed = Join-Path $output.FullName "$name-reLink.zip"
if ((Test-Path -LiteralPath $standalone) -or (Test-Path -LiteralPath $managed)) {
    throw "An archive already exists for $name. Choose a new output directory."
}

$temp = Join-Path $output.FullName ([guid]::NewGuid().ToString())
try {
    Write-Package "$temp-standalone.tmp" $false
    Write-Package "$temp-reLink.tmp" $true
    $a = Get-PackageIndex "$temp-standalone.tmp" ($dataRoot + "dsound.dll")
    $b = Get-PackageIndex "$temp-reLink.tmp" ($modRoot + "dsound.dll")
    if ($a.Count -ne $b.Count) { throw "Archive entry counts differ." }
    foreach ($key in $a.Keys) {
        if (!$b.ContainsKey($key) -or $a[$key] -ne $b[$key]) { throw "Archive mismatch at $key" }
    }
    Write-Host "Verified $($a.Count) entries. Only dsound.dll changes location."
    [IO.File]::Move("$temp-standalone.tmp", $standalone)
    [IO.File]::Move("$temp-reLink.tmp", $managed)
} finally {
    [IO.File]::Delete("$temp-standalone.tmp")
    [IO.File]::Delete("$temp-reLink.tmp")
}
Get-Item -LiteralPath $standalone, $managed
