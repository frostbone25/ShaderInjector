# Kalm lighting handoff (experimental)

Keep the game's original lighting for the Nibelheim flashback, the Kalm escape and the exit cinematic. After the party reaches the Grasslands, the selected Shader Injector preset takes over. This optional UE4SS mod uses the **whole injector** switch in 3.0.0. All injected effects, including volumetric clouds, stay off during the opening. The game's own sky and effects remain intact.

## Setup

1. With the game closed, back up ShaderInjector.ini in End/Binaries/Win64. Start with a working Shader Injector 3.0.0 installation and a compatible FFVII Rebirth UE4SS installation with Lua support. Keep your selected preset. Any moving sun or day length comes from that preset and its shaders. This companion does not install or reset a clock.
2. Copy the inner KalmHandoff folder to the active UE4SS Mods directory. Check for Mods/KalmHandoff/Scripts/main.lua and enabled.txt.
3. Merge these values into the existing sections of ShaderInjector.ini. Keep the remaining settings intact.

~~~ini
[InjectorSettings]
InjectorEnabled=false

[Logging]
DebugBridge=1
~~~

Starting disabled protects the opening before the first story sample. The debug bridge also exposes other injector controls to local processes. Enable it only on a trusted system. Avoid manual injector toggles while the companion is active. If the bridge never connects, the injector stays at its startup setting. If it disconnects later, the last accepted state can persist until reconnection. Check the UE4SS log for [KalmHandoff].

To remove, close the game, delete Mods/KalmHandoff and restore the backed-up INI.

## Trigger and limitations

The first known post-escape step is [Chapt_0002_100, sort value 2100](https://github.com/CaitGPT/FFVII-Rebirth-Story-Steps/blob/5a75dd383d7b641d62697a5fda3023cae8f9e415/data/step_groups.tsv). This is a story and control check, not a count of visible party members. The mod asks for one uninterrupted second of stable, unpaused field control with menu access and no playing or paused [cinema sequence](https://github.com/CaitGPT/FFVII-Rebirth-Weather/blob/6b2b6a720ba55e7fb5be9f0ac8a12db9be70d5fc/native/src/context.hpp). A temporary loss of control resets the timer.

On a continuous playthrough the camera dips toward black, the mod requests the switch near the darkest point, then reveals the field over 1.6 seconds. This masks a discrete change. The bridge runs asynchronously so the exact frame depends on shader readiness. The fade does not hold the screen black or fade audio. A direct load at or beyond 2100 skips the dip. Earlier progress re-arms the opening. The companion never writes story flags or save data.

## Verification

Run `lua test.lua` from this folder with Lua 5.4. The test uses simulated gameplay, UE4SS calls and pipe responses. It covers the opening, a cinema interruption, skipped time, lost control, world-time resets, late saves, replay and bridge startup.

Pending in-game checks on a compatible UE4SS build

- Watch the flashback, Kalm underground and exit without touching the injector toggle. Confirm original lighting and no injected clouds.
- Watch and skip the exit sequence separately. Record the reported step and verify the reveal happens once after control returns, including when the skip prompt is paused.
- Load a Grasslands save, enter combat and revisit Kalm. Check for unexpected switches. Start Chapter 1 again and confirm the opening is protected.
- Verify the pipe and fade timing on Windows and Proton. Check that the injector starts disabled again on the next launch.
