# Mod Author Quality performance work

## Native reference for future sessions

Use **approximately 44 FPS (22.7 ms per frame)** at the coastal overlook for this machine. On 12 December 2026 David measured this area on a fresh launch without mods or the injector using the Steam overlay. The [original screenshot](Native-Coastal-Overlook-2026-12-12.png) shows 43 FPS with 41 and 45 beside the arrows. The approximate average comes from David's observation. This supersedes the earlier 60–70 FPS estimate for this scene.

Tested on 12 December 2026 in the running FF7 Rebirth 1.0.0.5 session at the coastal overlook, with the injector menu open, telemetry on and a GeForce RTX 3080 10 GB. The installed shaders use the newer render pass system. The checkout's original ModifiedShaders folder is an older generation, so the matching optimized sources live here. The game already has these changes. No extra preset is required.

## Applying the changes to another copy of the same shader package

1. Back up the affected includes and the SSGI full-resolution temporal pass JSON. This machine's originals are in `Backups/Performance_20261212`.
2. Copy the thirteen HLSL files from `Includes` into the installation's `ShaderInjector/ModifiedShaders/Includes`. Keep the remaining game-specific includes and wrappers.
3. In `ShaderInjector/RenderPasses/SSGI_FullResolutionTemporal/SSGI_FullResolutionTemporal.json`, change only the `texture.format` of the runtime resource with ID `RenderPass_136:Metadata` from 2 to 16 (RG32_FLOAT). Leave both SH colors at 10. Keep the installation's own blob names. The metadata shader and format must travel together.
4. Refresh render passes and force a shader recompile under Shader Configuration with the existing Mod Author Preset (Quality). Wait for active shaders before measuring, then let remaining variants complete. To roll back, restore the original includes, set the same metadata format back to 2 and recompile.

## Framework

The latest unsigned Release build is in `x64/Optimized_20261212_Round3`. It is already installed as Win64/dsound.dll for the next launch. Both hashes were verified. To roll back with the game closed, copy the adjacent `dsound.before-round3-20261212.bak` over `dsound.dll`. The thirteen includes are already in the game folder. No PowerShell policy changes are needed.

### Third pass on 12 December 2026

The game loaded the second DLL. Initial ten-second windows were 30.10, 30.10 and 30.05 FPS. The final shader windows were 29.63, 29.69, 29.66 and 29.68 FPS with no new hitches. Overall FPS did not improve in this comparison. GPU usage reached 100% with 3,518 MiB of local budget remaining. The full-resolution SSGI temporal pass went from 0.199 to 0.185 ms with an 8×8 group sharing a 10×10 neighborhood. ASVGF temporal went from 0.143 to about 0.069 ms by skipping the 48-neighbor filter below the lowest possible clamp. A tiled variant for that pass regressed to 0.175 ms and was withdrawn, along with a neutral velocity shader experiment. The 46 active passes succeeded with no blocked inputs or new logged errors. These were fixed-camera checks.

The third DLL reduces synchronization during mip generation. For this package only, set the top-level JSON field `consumerMipPadding` to 2 in Custom_PrePass_DepthNormalsMips and Custom_PrePass_VelocityMips. The installed files already contain it. The two extra levels extend beyond the smallest directly consuming pass resolution. Leave the default of -1 for chains with unknown or arbitrary sampling. The validation executable ConsumerMipLimitTests accepts the installed RenderPasses directory as its argument. Both chains tested at five levels. Check `mipLevelDraw / present` after restarting at 1080p, expecting 50 instead of 62. The new DLL still needs live frame-time and motion checks. Originals are in `Backups/Performance_20261212_Round3`.

### Second pass on 12 December 2026

The existing quality preset with the first optimized DLL measured 28.99, 28.95 and 28.97 FPS over three ten-second intervals at the overlook. The RTX 3080 reached 100% utilization while local memory had roughly 2–3.2 GiB of headroom. Reverting just AO to the game shader temporarily saved about 2 ms. The custom shader was re-enabled before comparisons.

The second DLL replaces a growable array with one page of thread-local pointers for scattered descriptor copies. The batch, registry and mirror tests passed. Across 17 alternating WARP trials of 32,000 copies each, changed-source single-destination metadata dropped from 0.2534 to 0.2298 microseconds per copy and the full mirror median from 0.8263 to 0.7692. Unchanged-source single-destination mirror rose slightly from 0.724 to 0.730. The second DLL still needs an in-game run.

The shader changes remove redundant bounds work in AO and contact shadows. All 1,089 visibility interval pairs passed. Coarse SSR levels reuse the unused distance field to store the unfolded normal. All 65,536 octahedral codes matched in a scalar check. Level zero retains distances. Recompile the full pyramid and resolve together. An upsample rewrite increased its GPU time from 0.189 to 0.196 ms and was withdrawn. Shared mip selection now stops when neither dimension can improve. It matched exhaustive searches across 20,000 randomized cases. Round two originals are in `Backups/Performance_20261212_Round2`.

The descriptor registry gathers one-slot sources into a reusable pointer array when the destination fits one page. It applies one page-count delta while preserving the native mirror, active heap checks, metadata collector stamps, null clears and the general path for other ranges. The Release batch, registry and mirror tests passed. Three alternating trials of 32,000 changed-source, single-destination copies gave the following median microseconds per call. The reference used the same working tree with the new path forced off.

| Work | Span reference | Optimized |
| --- | ---: | ---: |
| Metadata | 0.476 | 0.313 |
| Including native mirror | 1.031 | 0.755 |

These are controlled test timings. In-game CPU times include nested scopes on several recording threads, so adding them together overstates the critical path.

Round two GPU medians on the running first DLL showed the SSR resolve at 0.700 → 0.648 ms and SSGI upsample at 0.189 → 0.145 ms. All 46 previously active passes succeeded, with 16 enabled targets, zero blocked inputs and no new logged errors. The first three windows after the final shader reload measured 29.21, 29.70 and 29.52 FPS, overlapping background compilation. A separate run with foreground focus lost measured 27.64–28.92 FPS. The FPS change is inconclusive. Retest in the foreground after launching the installed second DLL, allowing shader compilation to finish. Validate motion and edges at the coast and in other areas.

## First round shader changes

- GT-VBAO batches six depth reads and unions the same visibility masks. The current configuration keeps 24 steps on each side.
- Deterministic contact shadows process four depths together and read the one required neighbor directly for surface validation. The preset keeps its 128-step quality override.
- Ocean and water marchers overlap four depth fetches and resolve the hits in the original order.
- SSR trace chooses the earliest crossing per eight-step batch. The guided resolve factors the 3×3 tent by axis. The pyramid reuses the winning candidate's 16 similarity weights. SSR temporal filtering gathers four packed history samples together, decodes their normals without a per-tap branch and reuses its center color. The pyramid keeps the original normal decoder because the branchless version made the resolve slower on this GPU.
- SSGI temporal filtering gathers history before validation and writes one final output triplet on every valid path. Only depth and accumulated age were read from history, so both stay at 32 bits and the unused normal channels are gone.

## First round measurement notes

The injector switch left the previous DLL loaded. Its off measurement was 38–39 FPS. The native reference used a separate launch and a different overlay, so the gap cannot be attributed solely to the framework. Budget overruns occurred intermittently.

The foreground starting windows measured 28.47 and 28.44 FPS. After the first shader changes and the history format update, three ten-second windows measured 29.25, 29.21 and 29.21 FPS. A later over-budget window fell to 27.0 FPS. The injector reported 606.94 MiB before and 573.19 MiB after, including a texture pool change from 419.94 to 386.19 MiB.

The first three ten-second windows after the last recompile measured 26.20, 26.74 and 27.56 FPS with a rolling 95th percentile frame time of 66.89 ms. The cause of those spikes is unresolved. Four subsequent consecutive ten-second windows with the same shaders measured 29.28, 29.31, 29.26 and 29.32 FPS with no new hitches. That gives a steady 34.14 ms per frame compared with about 35.14 ms before. The final 1,024 frames had a median of 34.11 ms and a 95th percentile of 37.54 ms. Local VRAM headroom sampled every two seconds ranged from roughly 0 to 140 MiB during those 40 seconds.

The GPU reached 100% utilization at about 310 W. Memory controller utilization sampled around 17% with roughly 32 GB of system memory available. GPU work is the most likely sustained limit. The evidence for VRAM capacity pressure is separate from bandwidth saturation. CPU overhead of the loaded injector still needs a clean-launch comparison.

GPU timestamps in milliseconds from the injector profiler follow. Final values are medians of the last eight reporting windows. Each group includes its member passes, so the rows overlap.

| GPU work | Before | Final |
| --- | ---: | ---: |
| Reflection group | 2.01–2.05 | 1.772 |
| Reflection resolve | 0.819–0.892 | 0.681 |
| Reflection trace | 0.538–0.546 | 0.518 |
| First reflection downsample | 0.132 | 0.081 |
| Reflection full-resolution temporal | 0.160 | 0.165 |
| Global illumination group | 1.78–1.87 | 1.584 |
| Global illumination full-resolution temporal | 0.322–0.325 | 0.202 |

All ten live includes matched the workspace files byte for byte. DXC compiled the affected wrappers and the final full-resolution SSGI shader emits three texture stores. Scalar comparisons covered the AO masks, earliest crossing and separable tent. Per-effect savings for the replacement water, contact shadow and AO shaders have not been isolated.

The fog and cloud chain was already invalid before editing. Its 15 enabled passes did not execute in this scene. Immediately after refreshing and re-enabling injection, 39 first-execution errors reported unavailable descriptor mirrors and downstream missing inputs. Later windows had all 46 active passes succeeding with no failures or blocked inputs. This was a fixed-camera check. Motion, camera cuts, resizing and other areas still need game testing.
