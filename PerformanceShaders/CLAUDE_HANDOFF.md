# FF7 Rebirth shader injector | Claude optimization handoff

**12 December 2026 · David’s machine · FINAL FANTASY VII REBIRTH 1.0.0.5 · Shader Injector 3.0.0.0 · D3D12**

## Start here

David wants aggressive optimization of both the shader code and the injector framework while retaining the visual quality of **Mod Author Preset (Quality)**. Keep the existing preset. Do not create a performance preset or quietly lower sample counts, effect resolution or quality overrides. There is no FPS ceiling. Measure the work in the running game through the MCP bridge, identify the bottleneck, keep validated improvements and document regressions. Read the project instructions, preserve the existing dirty tree and ask before deleting files. This is a native C++/HLSL project.

**First task for Claude — verify the third DLL on a fresh launch.** Round 3 is installed on disk and backed up. At handoff the game was still PID 39228, which launched with Round 2. The final shaders ran in that process. The Round 3 framework changes have build and configuration tests only. David does not need to recopy any shaders or run a script. Let him close and reopen the game normally if he has not already done so. Do not terminate his session.

| Question | Best current answer |
| --- | --- |
| Clean game at this overlook | About 44 FPS, 22.73 ms, from David’s unmodded Steam test |
| Original Quality preset, foreground | 28.47 and 28.44 FPS, about 35.14 ms |
| Last measured state, Round 2 DLL and Round 3 shaders | 29.66 FPS, about 33.71 ms, across four 10-second windows |
| Approximate start-to-last change | +1.21 FPS, +4.2%, about 1.43 ms saved per frame |
| Remaining gap to native | About 14.34 FPS or 10.98 ms per frame. Roughly a third of current frame time would need to come out to reach 44 FPS |
| Round 3 DLL and Round 3 shaders together | **Unmeasured**. Check 46 active passes and about 50 mip levels per present at 1080p |
| Main limit | Sustained GPU work. Intermittent VRAM capacity pressure in the first session. CPU costs remain worth profiling |

These are descriptive comparisons across launches. Camera framing, moving scenery, overlay focus, GPU residency, compilation and background activity varied. The native test used Steam and the injector tests used its own timing. The last shader round improved individual GPU timings while overall FPS fell from 30.08 to 29.66 in that session. No controlled test establishes the full 1.43 ms as a causal gain or assigns it to a particular DLL.

## David’s native reference

David initially estimated 60–70 FPS native and about 30 or less with the heavy preset. He then relaunched without **any mods or shader injector installed** and measured the same demanding coastal overlook using the Steam performance overlay. His updated estimate is **about 44 FPS**. Use this value for this area. The screenshot shows 43 FPS at capture with 41 and 45 alongside arrows. One screenshot alone does not establish a time average.

![David’s unmodded game at the coastal overlook with the Steam FPS overlay](Native-Coastal-Overlook-2026-12-12.png)

[Open the original full-size screenshot](Native-Coastal-Overlook-2026-12-12.png). Keep the PNG beside this Markdown file when sharing. The original attachment was `codex-clipboard-6dea5826-1f67-403b-b9a4-f2db51d2401b.png`. The permanent copy is in this directory. Its SHA-256 is `F4A5E65FA17DF4472F771B8C42F2C7BA3FC348F9E2C29D06AEE8BDAB803E83C3`.

Match the cliff edge, ocean on the left, industrial structure above the valley and green marker ahead. Use the same save, camera, time of day, display settings and overlay state. Keep the camera stationary for throughput tests. Also test camera pans, disocclusion, combat, water, cuts, dynamic resolution, resizing and a different area before claiming visual parity. The screenshot is a native reference. It cannot validate the intended modded appearance. Capture a Quality-on reference before new edits.

## Session timeline

| Stage | DLL actually running | Measurements and caveats |
| --- | --- | --- |
| Initial 1,024-frame sample | Original | 27.39 FPS, median 35.04 ms, p95 44.36 ms. Foreground windows later gave the 28.45 FPS comparison baseline |
| Injector switch off | Original, still loaded | 37.86 FPS background and 38.96 foreground, about 25.67 ms foreground. This is a distinct condition from the clean boot. The roughly 3 ms difference from native merits a matched test |
| Round 1 shaders | Original | Intermediate 29.25, 29.21, 29.21 FPS. One over-budget window reached 27.0. After recompile, 26.20, 26.74, 27.56 with rolling p95 66.89 ms. Then 29.28, 29.31, 29.26, 29.32 with no new hitches. Final p95 37.54 ms |
| Round 2 start | Round 1 | 28.99, 28.95, 28.97 FPS over 10 seconds each. About 2–3.2 GiB local budget free |
| Round 2 shaders | Round 1 | 29.21, 29.70, 29.52 FPS overlapped compilation. Later 27.64–28.92 with foreground focus lost. Overall change inconclusive |
| Round 3 start | Round 2, verified | 30.10, 30.10, 30.05 FPS, about 33.24 ms. No new hitches. Rolling p95 36.44 ms |
| Round 3 final shaders | Round 2 | 29.63, 29.69, 29.66, 29.68 FPS. No new hitches in these windows. Last 1,024 frames averaged 33.70 ms, median 33.71, p95 36.38, p99 37.23, max 39.91 ms |
| Next launch | Round 3 | Measure first before editing. The on-disk hash changed while the previous process remained alive |

### What the counters tell us

- RTX 3080 10 GB, 1920×1080 display. Repeated samples reached 100% GPU utilization, about 310–317 W and 1,860–1,890 MHz. The game’s Windows 3D engine was around 86–87% in early sampling, with other GPU work present. An unrelated Unity instance used about 6% then. Do not change other applications without David’s consent.
- NVIDIA memory activity sampled around 16–17%. That counter alone cannot diagnose bandwidth saturation. Approximately 32 GB of system RAM was available. No strong evidence of a sustained CPU or system-RAM limit.
- Initial local DXGI usage was around 8,320 MiB with a changing budget, occasionally over budget. One stable 40-second sample had roughly 0–140 MiB free. In the last session 3,518 MiB remained free with the GPU still saturated. Capacity pressure might explain some spikes but does not explain the sustained cost by itself.
- Injector allocation fell **606.94 → 573.19 MiB**. Texture pool fell **419.94 → 386.19 MiB**. Verified saving **33.75 MiB**. Remaining DDS textures were 100.69 MiB and mip chains 86.31 MiB. These gauges are a breakdown of the total.
- The original telemetry and shader-patch toggle experiments showed no meaningful sustained improvement. Keep instrumentation comparable. CPU timings are sampled, nested and spread across recording threads. Never add them as serial time.
- One Round 2 DLL snapshot recorded 640,709 descriptor copies and 14,116,979 batched descriptors over 150 presents, roughly 4,271 copies and 94,113 batched descriptors per frame. Six mip passes issued 9,300 levels over 150 presents. Recheck these ratios each run.

## GPU measurements

Milliseconds per pass from the bridge GPU profiler, generally medians of recent five-second reporting windows. Dashes mean the same statistic was not recorded. Boundaries contain the member passes. Do not sum group and member rows. Different sessions and shader variants can move the totals.

| Work | Initial | Round 1 end | Round 2 end | Round 3 start | Round 3 end |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reflection boundary | 2.01–2.05 | 1.772 | 1.776 | 1.742 | 1.889 |
| SSR pyramid resolve | 0.819–0.892 | 0.681 | 0.648 | 0.645 | 0.644 |
| SSR trace | 0.538–0.546 | 0.518 | 0.516 | 0.522 | 0.517 |
| First SSR downsample | 0.132 | 0.081 | — | 0.076 | — |
| SSR full-resolution temporal | 0.160 | 0.165 | 0.168 | 0.167 | 0.165 |
| Global illumination boundary | 1.78–1.87 | 1.584 | 1.497 | 1.559 | 1.412 |
| Full-resolution SSGI temporal | 0.322–0.325 | 0.202 | 0.201 | 0.199 | 0.185 |
| SSGI upsample | — | 0.187 | 0.145 | 0.144 | 0.143 |
| ASVGF temporal | — | 0.145 | 0.145 | 0.143 | ~0.069 |
| Depth/normal mips | — | 0.135 | — | 0.134 | 0.134 |
| Velocity mips | — | 0.114 | — | 0.114 | 0.113 |

Other Round 3 starting costs in ms included SSGI raw 0.106, ReSTIR spatial passes 0.104 and 0.101, local exposure blur 0.101, direct lighting mips 0.096 and four à-trous passes around 0.07 each. These timestamps do not cover all replacement-shader cost. The SSR boundary rose in the last comparison despite a stable resolve. Investigate its variance before attributing the frame-time change.

**The most useful isolated experiment was AO.** In Round 2, temporarily restoring the native AO target `ShaderTarget_PixelShader_1400EF2327AB1FB1` changed 28.75 FPS to 30.53 FPS and then 28.63 FPS when restored. That is roughly 2.1 ms of incremental cost in that scene. The custom target is enabled again. No similarly clean isolated measurements exist for contact shadows or water.

## Files and deployment state

Workspace root is `G:\work\david-custom-shader-injector\ShaderInjector`. Branch `main`, HEAD `f09cf57` at handoff. The working tree already contained extensive unrelated changes before this session. The commit alone does not contain the current state. Some files are ignored by Git. Preserve both local and live files, and do not reset or clean this checkout.

Game directory is `D:\SteamLibrary\steamapps\common\FINAL FANTASY VII REBIRTH\End\Binaries\Win64`. Below, `LIVE` means the `ShaderInjector` subfolder of this directory. `dsound.dll` and `ShaderInjector.ini` sit in Win64 itself.

- [Performance sources](Includes/) contain **13 changed HLSL includes**, verified byte-for-byte against `LIVE\ModifiedShaders\Includes` at handoff. The repository’s older `ModifiedShaders` tree is a different shader generation. Never copy that older directory over the game. The performance folder is a partial set. Keep the full live package, wrapper files, configuration and existing blob identifiers.
- Active preset file is `LIVE\ShaderConfiguration\Presets\mod_authors_preset.json`. Use the effective `values` overrides. Several source defaults differ from the running preset. Keep the preset selected and inspect any new compile variants.
- Render-pass packages are in `LIVE\RenderPasses\<name>\<name>.json`. The files also reference the associated HLSL wrappers and compiled blobs. Back up affected files before further edits. Changing only an include on disk may leave the previous compiled shader active.
- [Session report](README.md), [performance notes](../DeveloperDocs/PerformanceNotes.md) and [older GPU analysis](../DeveloperDocs/GpuEffectAnalysis.md) give additional detail. Earlier observations describe different builds and scenes. This handoff supersedes earlier installation status.
- Backups relative to the workspace are `Backups\Performance_20261212`, `Backups\Performance_20261212_Round2` and `Backups\Performance_20261212_Round3`. They contain the affected files for each stage, not full game packages. Work backwards by round when undoing overlapping changes. Keep the current blob references and recompile after restoring matching sources and settings.

### Three live JSON settings to preserve

| Pass | Exact change | Reason |
| --- | --- | --- |
| `SSGI_FullResolutionTemporal` | `runtimeResources` entry `RenderPass_136:Metadata` has `texture.format` **16** (RG32_FLOAT), originally 2. Both SH outputs remain 10 | Depth and accumulated age retain 32 bits each. No normal-history readers were found. Restore the original shader and format 2 together for a complete rollback |
| `Custom_PrePass_DepthNormalsMips` | Producer `RenderPass_79`, top-level `consumerMipPadding` **2** | Match enabled consumers and retain two spare levels |
| `Custom_PrePass_VelocityMips` | Producer `RenderPass_137`, same padding **2** | Same rule. Default -1 or absent means full chain |

The older DLL may drop unfamiliar JSON fields if it saves a pass again. Recheck the two padding fields after restart. The current Quality graph has SSR trace at 2× downscale and SSGI at 4×. Keep direct lighting unlimited because distance-dependent sampling can request up to four additional levels. Do not opt arbitrary shaders into inferred limits without checking their actual LOD reads.

### Framework builds and rollback

Release x64, Visual Studio 18 Community toolset v145, `ShaderInjector\ShaderInjector.vcxproj`. Build output is `dsound.dll`. Local builds are unsigned. The existing LNK4104 warnings concern `DllCanUnloadNow` and `DllGetClassObject`. The repository build step creates a SHA-256 file and release manifest. Check the manifest and live hash every time. Avoid overwriting a newer user build.

| Workspace folder under `x64` | SHA-256 of DLL |
| --- | --- |
| `Optimized_20261212` | `8AFBAE7A55C9D6C7E1A171182E5E8F79899575F609759063BC7441A083B5AAE4` |
| `Optimized_20261212_Round2` | `1114680C548DD99A1FADDAB790378B7DBCCB58A3B87BE389A6BD7B048F6B535B` |
| `Optimized_20261212_Round3` | `59F9DBF884FA1198E81CA87DBB793D612FE58140273710378B6F430CFF586560` |

Win64 currently contains the verified Round 3 DLL. Its neighbor `dsound.before-round3-20261212.bak` is Round 2 and `dsound.before-round2-20261212.bak` is Round 1. To roll back the framework, close the game, preserve the current DLL and copy the appropriate backup over `dsound.dll`. No script is needed. Windows blocked David’s direct PS1 execution. Do not change his execution policy. [InstallFramework.ps1](InstallFramework.ps1) is a version-specific helper with a hardcoded folder and known-build checks. Update it for any later build before relying on it.

## Implementation map

### Shaders in [Includes](Includes/)

| File | Retained changes |
| --- | --- |
| `LibraryGTVBGI.hlsl` | GT-VBAO, six independent depth loads per batch, union of visibility masks, unsigned bounds and legal shifts at bins 0 and 32. One slice, 24 steps per side, radius setting 1024 full-resolution pixels. Full-res tracing off, game SSAO path handles the filtering |
| `LibraryScreenSpaceContactShadows.hlsl` | Deterministic four-depth batches, ordered hit selection, one needed validation neighbor and cheaper bounds checks. The global psycho-quality override raises affected local and directional paths to 128 samples even when local defaults say 16 |
| `PixelShaderPass_OceanA.hlsl`, `PixelShaderPass_Water.hlsl` | Overlap four depth fetches and preserve original hit ordering |
| `RenderPass_PixelShaderPass_SSR_Trace.hlsl` | Earliest crossing in the existing eight-step DDA batch, preserve clipped ray bounds and sky behavior |
| `RenderPass_PixelShaderPass_SSR_PyramidResolve.hlsl` | Factor the guided 3×3 tent into horizontal and vertical weights |
| `RenderPass_PixelShaderPass_SSR_PyramidDownsample.hlsl`, `LibrarySSRPyramid.hlsl` | Reuse 16 similarity weights from the winning candidate. Levels 1–6 store unfolded normal components in three 9-bit fields in the former normal/distance word. Only level zero needs the distance to choose blur. Recompile every producer and consumer together |
| `LibrarySSRTemporalHistory.hlsl`, `RenderPass_PixelShaderPass_SSR_FullResolutionTemporal.hlsl` | Gather four history samples together, use branchless normal decoding in temporal history and reuse center color |
| `LibrarySSGI.hlsl` | Stop the nearest-mip search once both axes fit. Smaller levels cannot improve the error |
| `RenderPass_SSGI_ComputeShaderPass_FullResolutionTemporal.hlsl` | Gather history before validation, write one output triplet, reduce metadata as above. Round 3 added a 10×10 shared tile for two SH textures serving an 8×8 group. All lanes reach the barrier before early exits. Live `SSGI_FUL_RES_TEMPORAL_DISABLE=false`, motion vectors and clipping enabled, depth tolerance off, history limit 32 |
| `RenderPass_SSGI_ComputeShaderPass_ASVGF_Temporal.hlsl` | Reuse validated center geometry and skip 48 radius-3 firefly neighbors when finite center luminance is at or below the minimum of the absolute allowance and hard limit. Nonnegative weighted luminance cannot make the clamp smaller. Quality values are 1 and 32 respectively |

### Framework under `ShaderInjector\RenderPass`

1. [Registry](../ShaderInjector/RenderPass/RenderPassResourceRegistry.cpp) and [descriptor batch](../ShaderInjector/RenderPass/Registry/DescriptorCopyBatch.h). Round 1 gathered one-slot descriptors into reusable scratch storage for single-page destinations, stamped metadata epochs before publication and updated page counts once. The general path and native mirror remain. Round 2 changed the scratch vector to a page-sized thread-local array. Preserve null clears, heap lifetime and concurrency guarantees.
2. [Mip generation](../ShaderInjector/RenderPass/RenderPassMipChain.cpp). Round 3 consolidated the reset of readable single-plane mip textures into one all-subresources transition. Removed a redundant UAV barrier before the per-level UAV-to-readable transition. Individual completion transitions remain. Check format support, resize and reuse across frames on real hardware.
3. [Pass schema](../ShaderInjector/RenderPass/RenderPassDisk.h), [runtime snapshot](../ShaderInjector/RenderPass/RenderPassRuntime.cpp) and [limit helper](../ShaderInjector/RenderPass/MipChain/ConsumerMipLimit.h). Opt-in inference uses the largest downscale exponent across enabled direct consumers and their output policies, plus base level and padding. Unknown, explicit, reference-sized, invalid or absent consumer policies fall back to a full chain. The derived limit is runtime-only. Both resource allocation and reuse checks honor it.
4. [Consumer tests](../ShaderInjector/Validation/ConsumerMipLimitTests.cpp) and [project](../ShaderInjector/Validation/ConsumerMipLimitTests.vcxproj) cover old JSON, persistence, invalid and disabled consumers, runtime output policies and the installed reference graph. The optional argument is the live RenderPasses directory. The two reference-chain assertions assume this specific Quality setup.

### Evidence and rejected experiments

- Release descriptor batch, registry and mirror correctness suites passed. WARP changed-source, single-destination tests used 32,000 copies per trial. Round 1 medians across three trials were 0.476 → 0.313 µs metadata and 1.031 → 0.755 µs including native mirror. Round 2 used 17 fresh alternating trials, 0.2534 → 0.2298 µs and 0.8263 → 0.7692 µs. Unchanged-source mirror rose slightly from 0.724 to 0.730 µs. Compare within each test only. A source-page cache regressed scattered copies and was removed.
- DXC compiled the affected wrappers. Scalar checks covered AO intervals, crossing order, the separable tent, 65,536 normal codes, 20,000 mip searches, tile indices and clamp bounds. These checks cannot establish pixel-perfect visual equivalence under motion.
- A branchless decoder in the reflection pyramid regressed the resolve to roughly 0.81–0.90 ms. The later coarse-level encoding is distinct. A separate SSGI upsample rewrite with reordered loads and repeated squaring regressed 0.189 → 0.196 ms. Both were withdrawn.
- A 14×14 shared-memory ASVGF tile cost ~0.175 ms versus ~0.143 ms original. The luminance early-out replaced it. A velocity mip rewrite removed four integer divisions but stayed near 0.114 ms, so the original was restored. Inspect GPU timing even when instruction counts look better.
- The fog/cloud graph was already invalid at the outset. Fifteen enabled passes did not execute. The normal scene had 62 pass definitions, 46 active passes and 16 enabled targets. Do not count that pre-existing inactivity as a speedup. A first-round refresh added 39 transient missing-mirror/input errors. The last process began with 36 logged errors and ended at 36. Final stable windows had zero pass failures and zero blocked inputs. Compare deltas per launch.

## Reproduce the measurements

Use the local MCP server [Tools/mcp/shader_injector_mcp.py](../Tools/mcp/shader_injector_mcp.py). Check the local `.mcp.json` first. The bridge uses `\\.\pipe\ShaderInjectorDebugBridge`. Under `[Logging]` in `Win64\ShaderInjector.ini`, `DebugBridge=1` and `PerformanceTelemetry=1` supported the measurements. The menu was open with verbose logging and patches enabled. If MCP is not exposed in the client, this read-only Python snippet uses the same bridge from the workspace root. The names below are bridge methods. Client-facing MCP tool names may differ.

```python
from pathlib import Path
from collections import defaultdict
import re, statistics, sys, time
sys.path.insert(0, str(Path("Tools/mcp").resolve()))
from shader_injector_mcp import BRIDGE
call = BRIDGE.call
print(call("status"))
for window in range(4):
    start = call("frame_stats")
    time.sleep(10)
    end = call("frame_stats")
    fps = (end["framesObserved"] - start["framesObserved"]) / (end["sessionSeconds"] - start["sessionSeconds"])
    print(window + 1, round(fps, 2), round(1000 / fps, 3), "ms", end["hitches"] - start["hitches"], "hitches")
print("Rolling frame stats", end)
snapshot = call("snapshot")
metrics = snapshot["metrics"]
counters = metrics["counters"]
if counters.get("present"):
    print("Mip levels per present", counters.get("mipLevelDraw", 0) / counters["present"])
print("Gauges", {k:v for k,v in snapshot["gauges"].items() if k.startswith("vram.") or k == "log.errors"})
passes = metrics["renderPasses"]
print("Successful passes", sum(item["successes"] > 0 for item in passes))
print("Failures or blocked inputs", [item for item in passes if item["failures"] or item["blockedInputs"]])
print("Enabled targets", sum(item["enabled"] for item in call("shader_targets")))
print("CPU scopes", metrics["timings"][:8])
reports = defaultdict(list)
for line in call("log_tail", {"filter":"RenderPassGPUProfiler->Performance", "lines":1800}):
    hit = re.search(r"pass=(\S+) .*?averageMs=([\d.]+)", line)
    if hit:
        reports[hit[1]].append(float(hit[2]))
for ms, name, count in sorted(((statistics.median(samples[-8:]), name, len(samples[-8:])) for name, samples in reports.items()), reverse=True):
    print(round(ms, 3), "ms", name, count, "reports")
```

The FPS calculation uses fresh deltas. Percentiles in `frame_stats` are rolling over up to 1,024 frames. The log tail can contain pre-change samples or fewer than eight reports. Check timestamps and sample counts. Wait for all compilation, background variants and CPU builds to finish first. Confirm the foreground game remains focused. A fresh process and matching on-disk hash matter because replacing the file cannot update code already mapped into a running game.

For shader-only testing use the in-game **Render Passes → Recompile All** for changed render passes. Use **Shader Configuration → Force Recompile All** for replacement shaders or broad include changes. A full run previously showed 69 active and 326 total jobs. Avoid measuring during compilation. Verify updated blobs, active defines and error counts. Use `LIVE\Tools\dxc.exe` with the game’s wrappers, include path, entry point and shader profiles. A default source compile can silently strip costly preset-enabled paths.

## Suggested next work, in order

1. **Validate Round 3 before changing code.** Verify a fresh PID, DLL hash, active preset, both JSON padding fields, 46 successful passes, 16 targets and the actual mip counter. Check the two 11-level chains now produce five levels each at this resolution. The projected 62 → 50 reduction is a count of draws/dispatches. The smallest mips cover few pixels. Measure GPU and CPU results independently.
2. **Attribute the remaining ~11 ms.** Repeat native, injected-but-switched-off and enabled comparisons under matched conditions. Record overlay state, GPU clocks, other GPU processes, frame-time percentiles and memory headroom. Use multiple interleaved A/B/A runs. Restore temporary toggles even if a sample fails. Track individual replacement shader costs separately from custom render-pass boundaries.
3. **Prioritize AO and contact shadows.** Recheck the AO target delta. Inspect `PixelShaderPass_SSAO_Raw.hlsl`, `LibraryGTVBGI.hlsl`, the directional/local lighting wrappers, `GlobalPreprocessorMacros.hlsl` and `LibraryScreenSpaceContactShadows.hlsl`. Look for provably empty rays, redundant depth reads, repeated light-independent work and exact conservative skips. Count affected pixels and profile shader variants. Checkerboarding, lower counts and shortened rays carry image-quality risks.
4. **Investigate the expensive reflection boundary.** Resolve and trace remain the largest named passes. Profile register pressure, texture latency, divergence and missed rays before another rewrite. Explore sharing equivalent intermediate inputs or eliminating full-frame copies only after checking resource ownership, barriers, format, sampling and temporal lifetimes. Earlier per-pixel dynamic mip switching was slower according to the developer notes.
5. **Check stability and fidelity.** Compare fixed-camera Quality-on frames and motion sequences. Look at fine geometry, reflections near silhouettes, water, shadow contact, fireflies, flicker, ghost trails, camera cuts and view edges. Test a non-1080p or dynamic-resolution case for the mip changes. Keep the fog/cloud issue separate so repairing it does not invalidate the baseline without being recorded.
6. **Report honest deltas.** Keep GPU timestamps, CPU microbenchmarks, predicted work counts and measured full-frame changes separate. Save before/after data, artifact hashes, rollback paths and the exact configuration for the next session.

## Claude session state (12 December 2026, evening)

- Round 3 verified live in PID 39848 (hash `59F9DBF8…6560`): 30.6–31.4 FPS at the overlook with all 46 passes
  and 16 targets, 41.1 FPS with `injectorEnabled=false`. Attribution is in
  [GpuEffectAnalysis.md](../DeveloperDocs/GpuEffectAnalysis.md) (AO ~2.0 ms, SSR ~1.56, SSGI ~1.5, Ocean ~1.3).
- **Staged for the next launch** (not yet loaded): diagnostic DLL `x64/Claude_20261212_Diag`, SHA-256
  `6522E39245875C632747678BD11079B5F01EAB56FACD8622B57365BB62ADECB1`. Adds `TargetDraw:` GPU timing for replacement
  shaders that have no render-pass graph, one-time `ShaderTargetBindings` and command-queue log lines, and the bridge
  methods `recompile` / `compile_progress`. No rendering behaviour change.
- Rollback: delete `Win64\dsound.dll` and rename `dsound.before-claude-diag-20261212.bak` (Round 3) back to
  `dsound.dll`.
- Shader candidates waiting for measurement are in [ClaudeCandidates](ClaudeCandidates/Includes/). Live shaders are
  unchanged.
- Update (17:20): the diagnostic DLL `6522E392…` is now loaded in PID 44784 (backup `dsound.claude-diag1-20261212.bak`).
  Staged next: `x64/Claude_20261212_Diag2`, SHA-256 `0ECD60866B2B9C26B91E83B2ACC8096662868CD99D574F491AB92E9FDC0081B3`,
  which only adds up to 4 simultaneous debug-bridge clients. Live AO include backup:
  `ClaudeCandidates/LiveBackup/LibraryGTVBGI.hlsl` (hash `6184EF3E…9ED1`, same as Round 3).
- Measured per frame with `TargetDraw:`: SSAO 1.96–2.10 ms (runs at **full** 1920×1080 on a 32-bit depth plane,
  8.3 MB, larger than the 3080's 5 MB L2), OceanA 1.68 ms, DirectionalLight 0.29, StaticShadowmaps 0.28,
  PostProcessFog 0.08. The game submits on two direct and two copy queues and creates no compute queue.
- **Live shaders changed (17:50)**: `LIVE\ModifiedShaders\Includes\LibraryGTVBGI.hlsl` and
  `PixelShaderPass_SSAO_Raw.hlsl` are the `ClaudeCandidates` versions with `#define GT_VBAO_HZB_FAR_TAPS` **on** at
  256 px, compiled through the bridge (268/268, 0 failed). AO 2.03 → 0.93 ms, FPS ~31.7 → ~32.5. David has not yet
  judged it visually. To turn it off, untick it in the configuration UI (Lighting | Screen Space Ambient Occlusion)
  or restore both files from `ClaudeCandidates/LiveBackup/` and recompile.
- **Reverted (18:07) at David's request**: both AO files restored from `ClaudeCandidates/LiveBackup/` (hashes
  `6184EF3E…`, `567803E5…`), recompiled 268/268, AO back to 2.02–2.03 ms. Live shaders now match Round 3 again.
  Do not re-enable HZB far taps without asking; the candidate stays in `ClaudeCandidates/Includes/` for reference.
- **Re-enabled (18:10) at David's request**: he compared in game, saw no visual difference and wants it on. Live
  `LibraryGTVBGI.hlsl` (`64E418EE…`, `GT_VBAO_HZB_FAR_TAPS` on, 256 px) and `PixelShaderPass_SSAO_Raw.hlsl`
  (`41AAD8B6…`), recompiled 268/268, AO 0.94–0.98 ms. Both are copied into [Includes](Includes/) as the current
  performance sources. Rollback: `ClaudeCandidates/LiveBackup/` (Round 3 versions) and recompile.
- **Relaunched 18:18 (PID 22056) with `0ECD6086…` loaded**: 16/16 targets, 46 active pass chains, 0 failures in the
  5-second reports, HZB AO on (0.96–0.99 ms), two simultaneous bridge clients verified. Steady state at the overlook
  31.8–32.6 FPS. The 36.4 FPS that `status` showed ~1 minute after launch is a startup artefact: the rolling window
  still held frames from before the replacement shaders finished compiling (the first SSAO sample at 18:18:32 was
  0.33 ms, the game's own shader) and a few first-frame SSR pass failures while `RenderPass_79:MipChain` did not
  exist yet. Always wait until compiles finish before reading FPS after a launch.
- **Installed 19:00 (PID 32000), live**: the multi-level mip generator below. `Win64\dsound.dll` = `41224D70…`,
  previous build backed up as `dsound.claude-bridge-20261212.bak` (`0ECD6086…`). Render-pass shaders were recompiled
  through the bridge (185 compiled, 0 failed); the log shows `generator=multi-level` for all four compute chains and
  no mip-pass failures. Mip passes 0.117/0.128/0.11/0.029 -> 0.062/0.049/0.044/0.015 ms; SSGI chain boundary
  1.51 -> 1.33-1.36 ms, prepass boundary 0.42 -> 0.26-0.27 ms. Rollback: restore both includes from `LiveBackup`,
  the `.bak` DLL, then recompile render passes.
- **Ocean footprint step cap kept (21:35), live**: David compared it in game and kept it. The live ocean include (also
  in [Includes](Includes/)) now has `#define WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS` **on by default** (Ocean
  category) with `..._PIXELS_PER_STEP` 1.0; the temporary comparison override is gone. Compiled 268/268; ocean
  1.15-1.38 ms vs ~2.2 before (~0.8 ms). It is a new define with no preset value, so every preset gets the default. The
  options are not in `Properties.json` yet (written at startup); confirm they appear in the Ocean category after the next
  launch. To undo: comment the define out and recompile.
- **Ocean (21:06, same launch), live**: `LIVE\ModifiedShaders\Includes\PixelShaderPass_OceanA.hlsl` = lazy ray-start
  parallax march (hash `A3F5B907…`, also in [Includes](Includes/)), compiled 268/268. Exact output, ~0.06 ms. Original:
  `ClaudeCandidates/LiveBackup/PixelShaderPass_OceanA.hlsl` (`AE1B7F59…`); restore it and Force Recompile to roll back.
  Breakdown and step-budget gauges are in GpuEffectAnalysis.md. Harness: `ClaudeCandidates/ocean_ab.py` / `ocean_gauge.py`
  (rewrite the include, recompile modified shaders through the bridge, wait for completion, time the target).
- **Reverted 19:26 (current launch)**: pass JSON, wrappers and both SSGI includes are the originals again; render
  passes recompiled (223, 0 failed), 0 of 62 passes failing, temporal 0.184 + upsample 0.143 ms, the multi-level mip
  generator still active on all four compute chains, overlook 32.6 FPS.
- **Upsample fusion (19:15 launch): measured slower (0.39-0.41 vs 0.347 ms), reverted.** While
  applied: `SSGI_FullResolutionTemporal.json` t0/t1 = RenderPass_94, both pass `Compute.hlsl` wrappers carry a define,
  and the live SSGI temporal/upsample includes have opt-in fused paths. Revert with the game closed:
  `apply_fusion.ps1 -Revert` (backups in `ClaudeCandidates/LiveBackup/UpsampleFusion`), restore both includes from
  `ClaudeCandidates/LiveBackup`, then recompile render passes after launch (cached blobs are the fused ones).
- **SSGI work (was staged)**: multi-level compute mip generator. DLL
  `ShaderInjector/x64/Claude_20261212_MipFusion/dsound.dll` (`41224D70…`) plus
  `ClaudeCandidates/Includes/RenderPass_ComputeShaderPass_MipChainDownsample.hlsl` and
  `RenderPass_ComputeShaderPass_PrePassVelocityMips.hlsl`. The DLL and shaders must go in together: the running DLL
  cannot build pipelines for shaders that declare u1-u4, and the new DLL still runs old single-UAV shaders.
  Originals: `ClaudeCandidates/LiveBackup/` (`913A3558…`, `0B85D976…`) and `dsound.dll` `0ECD6086…`.
  SSGI breakdown before (ms): FullResTemporal 0.20, Upsample 0.145, Raw 0.14, ReSTIR spatial 0.135 + 0.118,
  4 x a-trous 0.32, mips (direct light 0.13, depth/normals 0.12, velocity 0.13), the rest < 0.07 each.
- The interleaved-sides AO variant measured no gain (bandwidth-bound) and is archived, not installed.
- Ghidra: analysis finished; `RebirthGihidraProject/D3D12ApiSurvey-report.txt` and `scripts/`. Summary in
  [PerformanceNotes.md](../DeveloperDocs/PerformanceNotes.md) ("How FF7 Rebirth drives D3D12").
