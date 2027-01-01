# Shader Injector
Shader Injector Mod for [FF7 Rebirth PC](https://store.steampowered.com/app/2909400/FINAL_FANTASY_VII_REBIRTH/). This is a DX12 *(D3D12)* based mod that intercepts the rendering API calls, and allows you to inject/replace the original shaders within the title with modified ones during runtime. This mod was built for [FF7 Rebirth](https://store.steampowered.com/app/2909400/FINAL_FANTASY_VII_REBIRTH/), however because it's primarly just a DX12 interceptor, theroetically this can be adapted to work with other D3D12 based titles.

[FF7 Rebirth Mod 1.0 Breakdown](https://frostbone25.github.io/p/ff7-rebirth-contact-shadows)
[FF7 Rebirth Mod 2.1 Breakdown](https://frostbone25.github.io/p/ff7-rebirth-global-illumination/)

---
# Download
### [Nexus Mods](https://www.nexusmods.com/finalfantasy7rebirth/mods/2153)
### [Github](https://github.com/frostbone25/ShaderInjector/releases)

---
# Guides
### [Installation Guide](https://github.com/frostbone25/ShaderInjector/blob/main/INSTALL.md)
### [Update Guide](https://github.com/frostbone25/ShaderInjector/blob/main/UPDATE.md)
### [ShaderInjector.ini](https://github.com/frostbone25/ShaderInjector/blob/main/InjectorSettings.md)
### [How to report an issue](https://github.com/frostbone25/ShaderInjector/blob/main/IssueReport.md)
### [Solutions / Fixes](https://github.com/frostbone25/ShaderInjector/blob/main/Solutions.md)
### [Live Shader Editing](https://github.com/frostbone25/ShaderInjector/blob/main/LiveShaderEditing.md) / [Configuration Guide](https://github.com/frostbone25/ShaderInjector/blob/main/ConfigurationGuide.md)
### *Building a Shader (coming soon...)*
---
#### *[Update Guide (Legacy Version)](https://github.com/frostbone25/ShaderInjector/blob/main/UPDATE-LegacyPreV2.md)*
#### *[Installation Guide (Legacy Version)](https://github.com/frostbone25/ShaderInjector/blob/main/INSTALL-LegacyPreV2.md)*
#### *[Live Shader Editing (Legacy Version)](https://github.com/frostbone25/ShaderInjector/blob/main/LiveShaderEditing-LegacyPreV2.md)*
---
# Showcase

- [Video Preview](https://www.youtube.com/watch?v=YEYi96A_dZY)
- [Video Gameplay](https://youtu.be/4dG2Av6-of4)
- [Video Installation](https://youtu.be/VQVaO2j4C4U)

<p float="left">
    <img src="GithubContent/Screenshots/2-0_b_on.jpg" width="49%" />
    <img src="GithubContent/Screenshots/2-0_b_off.jpg" width="49%" />
</p>

*Left Side: Shader Injector 2.0 On | Right Side: Shader Injector 2.0 Off*

<p float="left">
    <img src="GithubContent/Screenshots/2-0_a_on.jpg" width="49%" />
    <img src="GithubContent/Screenshots/2-0_a_off.jpg" width="49%" />
</p>

*Left Side: Shader Injector 2.0 On | Right Side: Shader Injector 2.0 Off*

<p float="left">
    <img src="GithubContent/Screenshots/2-0_c_on.jpg" width="49%" />
    <img src="GithubContent/Screenshots/2-0_c_off.jpg" width="49%" />
</p>

*Left Side: Shader Injector 2.0 On | Right Side: Shader Injector 2.0 Off*

---
# Issues

If you find any issues with the mod or general shader injector framework please report an [issue here on GitHub](https://github.com/frostbone25/ShaderInjector/issues), or whevever the mod is hosted. **Please be as descriptive as possible when reporting an issue, otherwise it will be ignored!**

In addition if you would like to do pull requests to improve or contribute features to Shader Injector feel free to do so!

---
# TODO
- Improvements to automatic shader discovery.
- Stability Improvements for Linux
- General Bug / Issue Fixing
- Shader Patch documentation.

---
# Sources / References
- [minhook (TsudaKageyu)](https://github.com/TsudaKageyu/minhook)
- [imgui (ocornut)](https://github.com/ocornut/imgui)
- [json (nlohmann)](https://github.com/nlohmann/json)
- [inifile-cpp (Rookfighter)](https://github.com/Rookfighter/inifile-cpp)
- [Universal-Dear-ImGui-Hook (Sh0ckFR)](https://github.com/Sh0ckFR/Universal-Dear-ImGui-Hook/tree/master)
- [RenderDoc](https://renderdoc.org/)

# Special Thanks

People who have aided in the development of this project with testing or other various tasks, big or small.

- [Izueh](https://github.com/Izueh) *[(Twitter / X)](https://x.com/Luma_izueh)*
- [Neocortex](https://www.nexusmods.com/profile/Neocoretx)
- [Stepheroth](https://www.nexusmods.com/profile/Stepheroth)
- [YIIS](https://www.nexusmods.com/profile/YIISx/mods)
- [smackedwookiee](url=https://www.youtube.com/@SmackedWookiee)
- sajittarius
- [Zaccachino](https://www.nexusmods.com/profile/Zaccachino)
- [Ninjagrime](https://www.nexusmods.com/profile/Ninjagrime)
- [Phroster](https://www.nexusmods.com/profile/Phroster)
- [William Germany](https://github.com/willywill)
- [faisalkindi](https://github.com/faisalkindi)
- [ShortFuse](https://github.com/clshortfuse/) *([ko-fi](https://ko-fi.com/shortfuse))* *([patreon](https://www.patreon.com/CLShortFuse))*
- [Musa](https://github.com/mqhaji)
- Joshua Senouf
- [Filippo Tarpini](https://github.com/Filoppi) *[(Twitter / X)](https://x.com/FilippoTarpini)*
- [TheGreatHmmmmm](https://github.com/TheGreatHMMMM) *([ko-fi](https://ko-fi.com/thegreathmmmmm))*
- [JoHien](https://ko-fi.com/johien)
- [RenoDX](https://github.com/clshortfuse/renodx)
- [Lilium](https://github.com/EndlesslyFlowering/ReShade_HDR_shaders) *(HDR RCAS sharpening)*
- [AMD FidelityFX](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK) *(RCAS)*
- [Luma](https://github.com/Filoppi/Luma-Framework)
- [Catalyst](https://x.com/naadrius)
- [Maximilian Dood](https://www.youtube.com/@Maximilian_Dood)