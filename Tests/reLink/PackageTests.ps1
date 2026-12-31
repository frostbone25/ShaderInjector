# Run with the same finalized DLL and preset used by PackageRelease.ps1.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PayloadDirectory,
    [Parameter(Mandatory)][string]$TargetPath
)

$ErrorActionPreference = 'Stop'
$packager = Join-Path $PSScriptRoot '..\..\ShaderInjector\Build\PackageRelease.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ("ShaderInjector-Packages-" + [guid]::NewGuid())
$common = @{PayloadDirectory=$PayloadDirectory; TargetPath=$TargetPath; OutputDirectory=$root}
foreach ($bad in '', '../escape', '.hidden', 'two words', ('x' * 65)) {
    try {
        & $packager @common -ShaderCacheRevision $bad
        throw "Accepted an invalid shader revision."
    } catch [Management.Automation.ParameterBindingException] {
        if ($_.Exception.ParameterName -ne 'ShaderCacheRevision') { throw }
    }
}

foreach ($case in 'default', 'custom') {
    $extra = @{}
    $expected = '1'
    if ($case -eq 'custom') {
        $expected = 'Materials_2.1-rc'
        $extra.ShaderCacheRevision = $expected
    }
    $files = @(& $packager @common @extra -Variant $case)
    if ($files.Count -ne 2) { throw 'Expected both packages.' }
    foreach ($file in $files) {
        $zip = [IO.Compression.ZipFile]::OpenRead($file.FullName)
        try {
            $entry = $zip.GetEntry('End/Mods/ShaderInjector/reLink.json')
            $reader = [IO.StreamReader]::new($entry.Open())
            try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
            finally { $reader.Dispose() }
            if ($manifest.shaderCache.revision -isnot [string] -or
                $manifest.shaderCache.revision -cne $expected -or
                $manifest.management.phase -ne 'preMount') {
                throw "Unexpected shader cache declaration in $file."
            }
        } finally { $zip.Dispose() }
        # Remove only the archives produced by this test.
        if ($file.DirectoryName -ne $root) { throw 'Unexpected package path.' }
        Remove-Item -LiteralPath $file.FullName
    }
}
[IO.Directory]::Delete($root, $false)
Write-Host 'Both package layouts passed default, custom, and invalid revision checks.'
