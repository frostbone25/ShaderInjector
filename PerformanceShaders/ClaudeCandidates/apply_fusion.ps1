#switches SSGI to the fused upsample (run with the game closed). -Revert restores the backups.
param([switch]$Revert)
$g = 'D:\SteamLibrary\steamapps\common\FINAL FANTASY VII REBIRTH\End\Binaries\Win64\ShaderInjector\RenderPasses'
$bk = 'G:\work\david-custom-shader-injector\ShaderInjector\PerformanceShaders\ClaudeCandidates\LiveBackup\UpsampleFusion'
$files = @('SSGI_FullResolutionTemporal\SSGI_FullResolutionTemporal.json', 'SSGI_FullResolutionTemporal\Compute.hlsl', 'SSGI_Upsample\Compute.hlsl')
if (Get-Process ff7rebirth* -ErrorAction SilentlyContinue) { 'GAME STILL RUNNING - nothing changed'; return }
if ($Revert) { foreach ($f in $files) { Copy-Item (Join-Path $bk ($f -replace '\\', '__')) (Join-Path $g $f) -Force }; 'reverted'; return }
New-Item -ItemType Directory -Force $bk | Out-Null
foreach ($f in $files) { $dst = Join-Path $bk ($f -replace '\\', '__'); if (-not (Test-Path $dst)) { Copy-Item (Join-Path $g $f) $dst } }
$utf8 = New-Object Text.UTF8Encoding($false)
$jsonPath = Join-Path $g $files[0]
$json = [IO.File]::ReadAllText($jsonPath)
if (-not $json.Contains('"resourceId": "RenderPass_96:SHColor0"')) { 'temporal JSON does not reference RenderPass_96 - already applied or changed; stopping'; return }
$json = $json.Replace('"resourceId": "RenderPass_96:SHColor0"', '"resourceId": "RenderPass_94:SHColor0"').Replace('"resourceId": "RenderPass_96:SHColor1"', '"resourceId": "RenderPass_94:SHColor1"')
[IO.File]::WriteAllText($jsonPath, $json, $utf8)
$null = $json | ConvertFrom-Json
[IO.File]::WriteAllText((Join-Path $g $files[1]), "//the temporal pass performs the SSGI upsample itself; t0/t1 read RenderPass_94 (quarter resolution).`n#define SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE`n#include ""RenderPass_SSGI_ComputeShaderPass_FullResolutionTemporal.hlsl""`n", $utf8)
[IO.File]::WriteAllText((Join-Path $g $files[2]), "//SSGI_FullResolutionTemporal performs this upsample; the pass stays for the SSGI enable property and writes nothing.`n#define SSGI_UPSAMPLE_FUSED_INTO_TEMPORAL`n#include ""RenderPass_SSGI_ComputeShaderPass_Upsample.hlsl""`n", $utf8)
'applied'
Select-String -Path $jsonPath -Pattern 'RenderPass_9[46]:SHColor' | ForEach-Object { '  json: ' + $_.Line.Trim() }
