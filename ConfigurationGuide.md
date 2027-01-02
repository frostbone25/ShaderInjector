# Configuration Guide

#### NOTE: This guide can recieve updates in the future, keep that in mind.

#### [Configuration Guide for Legacy Versions Older than 3.0 Here](https://github.com/frostbone25/ShaderInjector/blob/main/ConfigurationGuide-Legacy.md)

Configuration Guide! This will not cover every property/category, but will highlight the most common properties that get asked about.

# Contents

- [Guide](#guide)
- [Presets](#presets)
    - [Preset: Performance](#preset-performance)
    - [Preset: Maximum Dood](#preset-maximum-dood)
    - [Preset: Mod Author](#preset-mod-author)
- [Brightness](#brightness)
    - [HDR](#hdr)
    - [Automatic Exposure](#automatic-exposure)
    - [Local Exposure](#local-exposure)
    - [Lighting](#lighting)
    - [Image Adjustments: Brightness](#image-adjustments-brightness)
- [Color](#color)
    - [Saturation](#saturation)
    - [Vibrance](#vibrance)
    - [White Balance / Tint](#white-balance--tint)
    - [Preserve Color Grading](#preserve-color-grading)
- [Tonemaps](#tonemaps)
- [Vignette](#vignette)
    - [Original Game Vignette](#original-game-vignette)
    - [Graduated ND Filter](#graduated-nd-filter)
- [Fog](#fog)
    - [Near Field Fog](#near-field-fog)
    - [Far Field Fog](#far-field-fog)
        - [Skybox Fog Disable](#skybox-fog-disable)
- [Bloom](#bloom)
    - [Physical Bloom](#physical-bloom)
    - [Additive Bloom](#additive-bloom)
- [Lens Flare / Glare](#lens-flare--glare)
- [Visual Blemishes](#visual-blemishes)
    - [Screen Space Global Illumination (SSGI) Ghosting/Trails](#screen-space-global-illumination-ssgi-ghostingtrails)
    - [Screen Space Filtered Reflections Ghosting/Trails](#screen-space-filtered-reflections-ghostingtrails)
        - [Screen Space Stohastic Reflections](#screen-space-stohastic-reflections)
        - [Screen Space Reflections (Sharp)](#screen-space-reflections-sharp)
    - [Flickering Contact Shadows](#flickering-contact-shadows)
    - [Contact Shadows Falloff](#contact-shadows-falloff)

# Guide

This is a configuration guide to help assist you with any tweaks you wish to make, either to fix problems or blemishes with the existing presets, or for building your own preset.

When making changes every single property/category has a description in the form of a tooltip when you mouse over with a cursor. Be sure to read them!

![](GithubContent/ConfigurationGuide300/tooltip.png)

When you make property changes each time you will need to click apply changes which will highlight for you when you make adjustments.

![](GithubContent/ConfigurationGuide300/apply-changes.png)

When a property change is occuring you will see a progress bar at the top showing you the progress of shader recompilation.

![](GithubContent/ConfigurationGuide300/progress.png)

During this time you might recieve some performance hitches as it compiles the active variants. Some shader properties may compile 2 or less shader variants, but some may require quite a dozen variants. To reduce the time needed to wait for changes, Shader Injector focuses on compiling "active" shader variants first. These usally take a second or a little more to compile first.

![](GithubContent/ConfigurationGuide300/progress-active-done.png)

When active shader variants are compiled, changes you make should display very quickly, but in the background the remaining shader variants will continue compiling. This can induce performance hitches as it continues compilation but should not be as severe as the first batch. **You do not have to wait for the rest to finish compiling**, you can continue adjusting properties or play the game in the background but keep this in mind.

![](GithubContent/ConfigurationGuide300/progress-done.png)

When all shader variants are compiled, performance hitches from compilation should vanish and you can continue playing the game without any hitches of compilation in the background.

**IMPORTANT NOTE 1:** Shader Injector is designed to be standalone, not combo'd with ReShade. You can run both together, and ReShade does offer a wealth of image effects and filters over Shader Injector but it's critical to note that you don't need to have ReShade if you want to make any adjustments to the image rendered by Shader Injector. This is because many of the effects within Shader Injector that you add are already implemented and integrated properly within the Rendering Pipeline of the game. If further adjustments are needed to the final image the mod already offers a suite of tools and effects natively that you can adjust/enable to make it exactly how you want it to be. Fortunately that is what this guide is here to help with!

**IMPORTANT NOTE 2:** Any changes to configuration applies across the whole game. So beware that tweaks made to a certain area might not look as good when you are in another area. All presets have been intentionally tuned/tweaked to look the best across a wide variety of areas.

# Presets

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/preset-none.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/preset-perfornance.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/preset-dood.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/preset-author.jpg" width="24%" />
</p>

*Left to Right: None | Performance | Maximum Dood | Mod Author*

*NOTE: You can open each image in a tab group and compare directly flipping back and fourth between them if needed*

## Preset: Performance

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/preset-none.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/preset-perfornance.jpg" width="49%" />
</p>

*Left: Original | Right: Performance Preset*

***This is the default preset that is used in Shader Injector 3.0.***

It is tuned to be as ***lightweight as possible performance wise*** while still offering substantial visual enhancements to the base game. The preset is also tuned to be very ***faithful to the original game*** and it's artistic decisions, so no dramatic changes to color/boosting of sunlight or disabling of color grading. Whatever material/light/color properties are authored within scenes are what's authored, those don't change. 

Performance also is the cleanest and simplest of the presets, and as a result in terms of visual stability is better

## Preset: Maximum Dood

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/preset-none.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/preset-dood.jpg" width="49%" />
</p>

*Left: Original | Right: Maximum Dood*

This builds on the Performance Preset from earlier by enabling more advanced lighting effects to the base game. It enables SSGI *(screen-space global illumination)*, Filters SSR *(Screen-Space Reflections )*, and Automatic Exposure and Local Exposure to better help balance the image in more varied lighting conditions. ***It is more demanding than the Performance Preset*** with these enabled effects so expect a hit.

Just like performance preset, it is tuned to be very **faithful to the original game** and it's artistic decisions, so no dramatic changes to color/boosting of sunlight or disabling of color grading. Whatever material/light/color properties are authored within scenes are what's authored, those don't change.

## Preset: Mod Author

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/preset-none.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/preset-author.jpg" width="49%" />
</p>

*Left: Original | Right: Mod Author*

This is my own personal preset *(hence Mod Author)* that is tuned for my preferences. It offers a lot more visual enhancements than Maximum Dood, but does make artistic changes to the game. Sunlight Intensity boosted; Color Grading disabled; Psycho Tonemap; Graduated ND Filter; Bloom Increasd and composited with energy-conservation; Lens Flares/Glare enabled; Contact Shadows Maxed out *(Psycho Quality)*; Fog density increased, etc.

***The larger amount of visual enhancements over Maximum Dood does make this preset more demanding performance wise***, but also some of these enhancements can be prone to visual flaws and blemishes to the final image. *(More flickers/noise/artifacts in the final image, or other potential visual bugs)*.

# Brightness

If you are not satisfied with Image Brightness, either it's too bright or too dark then this section is for you. The final rendered image "brightness" issues many players have can be attributed to many things *(i.e. actual exposure effects, corrections to lighting/reflection accuracy that can leaves certain areas darker than the original, etc.)*

- [HDR](#hdr)
- [Automatic Exposure](#automatic-exposure)
- [Local Exposure](#local-exposure)
- [Lighting](#lighting)
- [Image Adjustments: Brightness](#image-adjustments-brightness)

## HDR

![](GithubContent/ConfigurationGuide300/hdr-category.png)

By default HDR post process shader variants are be used when it is enabled in your game. The settings for adjusting it are located here in this category.

![](GithubContent/ConfigurationGuide300/hdr-props.png)

## Automatic Exposure

![](GithubContent/ConfigurationGuide300/auto-expose-category.png)

Automatic Exposure gradually changes over time the brightness of the entire image to balance the final image. If an image is too overexposed *(bright)* Auto Exposure knocks it down *(darkens)*, and If an image is too underexposed *(dark)* it raises it *(brightens)* to a more even level. 

This is enabled by default on Maximum Dood and Mod Author. You can control how much it brightens/darkens and how fast it does it.

![](GithubContent/ConfigurationGuide300/auto-expose-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/auto-expose-off1.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/auto-expose-on1.jpg" width="49%" />
</p>

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/auto-expose-off2.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/auto-expose-on2.jpg" width="49%" />
</p>

*Left: Auto Exposure Off | Right: Auto Exposure On*

## Local Exposure

![](GithubContent/ConfigurationGuide300/local-expose-category.png)

Local Exposure changes the brightness of specific parts of the image. Overexposed highlights get dropped in exposure, and areas in shadow get raised in exposure. 

This functions almost like inverse bloom, and retains contrast in many areas but it can be prone to dark "halos" around bright highlights or particles so beware.

![](GithubContent/ConfigurationGuide300/local-expose-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/local-expose-off1.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/local-expose-on1-low.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/local-expose-on1-high.jpg" width="32%" />
</p>

*Left: Local Exposure Off | Middle: Local Exposure On 0.315 | Right: Local Exposure On 1.0*

## Lighting

![](GithubContent/ConfigurationGuide300/lighting-category.png)

In the lighting category these are controls over the different lighting aspects of the games rendering. For instance you can boost the directional light *(sun)* intensity, or the intensity of local lights *(lamps, flashlights, torches, etc.)*, or the intensity of the baked ambient lighting or reflections.

![](GithubContent/ConfigurationGuide300/lighting-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/lighting-default.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/lighting-sun.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/lighting-sun-amb.jpg" width="32%" />
</p>

*Left: Lighting Defaults*
*Middle: Directional/Sun Brightness Boosted to 2.25*
*Right: Directional/Sun Brightness Boosted to 2.25 + Ambient Irradiance/Radiance Brightness boosted 3.0*

***Author Tip:*** *If you are wanting to boost/brighten shadows I recomend intensifying both the AMBIENT_IRRADIANCE and AMBIENT_RADIANCE as these control the intensity of the game's baked global illumination directly and looks better. AMBIENT_TOTAL boosts the entire ambient lighting term including reflections and even SSGI which might make it look funky in certain conditions.*

## Image Adjustments: Brightness

![](GithubContent/ConfigurationGuide300/image-adjust-category.png)

In the Image Adjustments category there are controls over overall image brightness, gamma, and contrast that you can adjust to suit your needs. By default none of the presets make any adjustments to brightness/contrast/gamma/etc. 

![](GithubContent/ConfigurationGuide300/image-adjust-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/image-adjust-none.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/image-adjust-brightness.jpg" width="32%" />
    <img src="GithubContent/ConfigurationGuide300/image-adjust-gamma.jpg" width="32%" />
</p>

*Left: No Image Adjustments | Middle: Brightness set to 1 | Right: Gamma set to 1.4*

# Color

- [Saturation](#saturation)
- [Vibrance](#vibrance)
- [White Balance / Tint](#white-balance--tint)
- [Preserve Color Grading](#preserve-color-grading)

![](GithubContent/ConfigurationGuide300/image-adjust-props.png)

## Saturation

![](GithubContent/ConfigurationGuide300/image-adjust-category.png)

Saturation controls how "strong" colors can be in an image. ***By default none of the presets make any adjustments to saturation***. 

If you want to reduce or increase the level of saturation the controls are here.

![](GithubContent/ConfigurationGuide300/saturation.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/color-none.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/color-saturation.jpg" width="49%" />
</p>

*Left: Saturation 1.0 | Right: Saturation 2.0*

## Vibrance

![](GithubContent/ConfigurationGuide300/image-adjust-category.png)

Vibrance is similar to saturation, but more controls how "many" colors can appear in an image *(not really making colors stronger)*. ***By default none of the presets make any adjustments to vibrance***. 

If you want to reduce or increase the level of vibrance the controls are here.

![](GithubContent/ConfigurationGuide300/vibrance.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/color-none.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/color-vibrance.jpg" width="49%" />
</p>

*Left: Vibrance 0.0 | Right: Vibrance 1.0*

## White Balance / Tint

![](GithubContent/ConfigurationGuide300/image-adjust-category.png)

White Balance gives you control over how warm *(yellow/orange)* or cold *(blue)* the final image has. ***By default none of the presets make any adjustments to white balance/tint***. 

If the image is too cold *(blue)* for you, you can increase the white balance value to make it warmer *(more yellow/orange)*. If the image is too warm for you *(yellow/orange)*, you can increase the white balance value to make it colder *(blue)*.

![](GithubContent/ConfigurationGuide300/white-balance-tint.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/white-balance-warm.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/white-balance-cold.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Warmer White Balance Adjustment | Right: Mod Author Preset with Colder White Balance Adjustment*

## Preserve Color Grading

![](GithubContent/ConfigurationGuide300/tonemap-category.png)

By default color grading is preserved in both Performance and Maximum Dood presets. ***In Mod Author color grading is disabled.*** Some areas in the game have a unique color grade applied to them so if you wish to preserve it you can enable the property.

![](GithubContent/ConfigurationGuide300/tonemap-preserve-grade.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/color-grade-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/color-grade-on.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Color Grade Off | Right: Mod Author Preset with Color Grade On*

# Tonemaps

![](GithubContent/ConfigurationGuide300/tonemap-category.png)

***NOTE:*** In HDR Psycho Tonemap is used by default. However in SDR Performance and Maximum Dood revert to the original game tonemapping.

Tonemapping is about compressing the values of the final rendered HDR image buffer into a range that can be displayed best. There are a whole suite of tonemapping options you can choose from and all have their own unique styles and looks.

By default the original game uses ACES_FITTED

![](GithubContent/ConfigurationGuide300/tonemap.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/tonemap-none.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/tonemap-psycho.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/tonemap-gt7.jpg" width="24%" />
    <img src="GithubContent/ConfigurationGuide300/tonemap-reinhard.jpg" width="24%" />
</p>

*Left to Right: None | Psycho (ACES Curve) | Gran Turismo 7 | Reinhard*

*NOTE 1: In these screenshots Preserve Color Grade is off. You can swap the tonemap for anything and still preserve the color grade if you wish.*

*NOTE 2: The Psycho Tonemap has an additional toggle enabled by default which matches it to an ACES curve, close to the original game ACES_FITTED*

# Vignette

- [Original Game Vignette](#original-game-vignette)
- [Graduated ND Filter](#graduated-nd-filter)

## Original Game Vignette

![](GithubContent/ConfigurationGuide300/vignette-category.png)

The original game uses a more common radial vignette darkening corners of the image. Enabled by default on Performance preset; disabled on Maximum Dood and Mod Author.

![](GithubContent/ConfigurationGuide300/vignette-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/grad-nd-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/vignette-on.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Vignette Off | Right: Mod Author Preset with Vignette On*

## Graduated ND Filter

![](GithubContent/ConfigurationGuide300/grad-nd-category.png)

***On Mod Author this is on by default.*** This is a filter based on [actual filters within photography](https://en.wikipedia.org/wiki/Graduated_neutral-density_filter) that are used to knock down the exposure often of skies or top portions of an image. You have control over how much it can drop the exposure, how sharp/soft the gradient can be and how high or low the gradient starts.

![](GithubContent/ConfigurationGuide300/grad-nd-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/grad-nd-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/grad-nd-on.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Graduated ND Off | Right: Mod Author Preset with Graduated ND On*

# Fog

- [Near Field Fog](#near-field-fog)
- [Far Field Fog](#far-field-fog)
    - [Skybox Fog Disable](#skybox-fog-disable)

![](GithubContent/ConfigurationGuide300/fog-category.png)

This controls vanillia game fog and how it's rendered/composited.

![](GithubContent/ConfigurationGuide300/fog-props.png)

## Near Field Fog

Near field fog refers to a close range volumetric fog near the player that supports volumetric shadows from the sun and light sources/surrounding environment. By default Performance and Maximum Dood presets don't touch fog density, Mod Author bumps near field density to 2.

![](GithubContent/ConfigurationGuide300/fog-near.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/fog-near2.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/fog-near8.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Near Fog Density 2 | Right: Mod Author Preset with Near Fog Density 8*

## Far Field Fog

Far field fog refers to a distant fog far from player that is much simpler. By default Performance and Maximum Dood presets don't touch fog density, Mod Author bumps far field density to 8.

![](GithubContent/ConfigurationGuide300/fog-near.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/fog-default.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/fog-far-8.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Far Fog Density 1 | Right: Mod Author Preset with Far Fog Density 8*

#### Skybox Fog Disable

Default behavior of far field fog is that increased density will obscure the skybox. This is physically accurate but increased fog density can obscure the original skybox if turned up too high. You can disable this behavior using this toggle which will have the fog only affect geometry.

![](GithubContent/ConfigurationGuide300/fog-skybox-disable.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/fog-far-8.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/fog-far-8-skybox-off.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Far Fog Density 8 | Right: Mod Author Preset with Far Fog Density 8 with Skybox Fog Disabled*

# Bloom

![](GithubContent/ConfigurationGuide300/bloom-category.png)

Bloom controls. Can be enabled or disabled. Compositing can be changed to Physical/Additive with controls over it's intensity. By default on Performance and Maximum Dood bloom uses the original game behavior, but in Mod Author bloom is set to Physical Bloom compositing with intensity turned up a bit for a more natural final image.

![](GithubContent/ConfigurationGuide300/bloom-props.png)

## Physical Bloom

Bloom is composited into the final image in an energy conserving manner. So highlights don't become brighter compared to an additive composite, giving a softer and more naturalistic image.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/bloom-default.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/bloom-physical.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Default Bloom | Right: Mod Author Preset with Physical Bloom and Intensity Boosted for Demonstration*

## Additive Bloom

Bloom is composited into the final image using a classic add. Tradditional bloom approach, but highlights will become brighter compared to the physical composite. The upside is image can appear to retain it's sharpness.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/bloom-default.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/bloom-additive.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Default Bloom | Right: Mod Author Preset with Additive Bloom and Intensity Boosted for Demonstration*

# Lens Flare / Glare

![](GithubContent/ConfigurationGuide300/glare-category.png)

Lens Flare, or Glare. This is an 8 pointed per-pixel starburst lens flare that gives you extra pizzazz to the final rendered image! By default on Performance and Maximum Dood has this disabled, but Mod Author has this enabled at low intensity.

![](GithubContent/ConfigurationGuide300/glare-props.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/glare-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/glare-on.jpg" width="49%" />
</p>

*Left: Mod Author Preset with Glare Off | Right: Mod Author Preset with Glare On with Intensity Boosted for Demonstration*

# Visual Blemishes

This is a section where if you run into any "artifacts" or "blemishes" to the image, they can hopefully be cured through tuning/adjustments which these will walk you through.

## Screen Space Global Illumination (SSGI) Ghosting/Trails

By default both Maximum Dood and Mod Author have SSGI enabled, which helps enhance the lighting presentation of the game significantly by calculating bounce light from screen-space information to improve global illumination. Glowing/Emissive surfaces also can cast actual light now onto the environment.

Now despite that, the filtering/denoising pipeline is very agressive to supress the noise generated from the algorithim. Unfortunately the denoising is prone to ghosting/smearing that can appear on the final image. 

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssgi-still.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssgi-ghost.jpg" width="49%" />
</p>

*SSGI Debug View*

The culprit of much of this ghosting/trails is due to the Full Resolution Temporal filter, which is the last pass for the SSGI denoising pipeline.

![](GithubContent/ConfigurationGuide300/ssgi-full-res-temporal-category.png)

If you are OCD about ghosting/trails, the simplest and fastest way to get rid of a large majority of the ghosting/trails that can happen is by disabling the Full Resolution Temporal Pass of the SSGI Denoising pipeline.

![](GithubContent/ConfigurationGuide300/ssgi-full-res-temporal-prop.png)

This will resolve much of the ghosting/trails that can come from the SSGI pass significantly in motion, but this comes with a tradeoff...

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssgi-no-ghost1.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssgi-no-ghost2.jpg" width="49%" />
</p>

*SSGI Debug View*

***The tradeoff is quite significant with more visible shimmering/flickering in portions of the image especially during movement.*** This is very prevelant with foliage, hair, or the borders between geometry. This is a side effect of the denoising algorithims and cannot fully be solved due to the nature of how the game handles much of it's rendering *(camera jittering via TAA also another factor)*. 

So to find a better middle ground re-enable the full resolution temporal filter and reduce this property which by default is set to 32 frames of history. 

![](GithubContent/ConfigurationGuide300/ssgi-full-res-temporal-history-prop.png)

This property controls how many historical/past frames get blended and reprojected back into the final image. Reducing this will reduce the amount of ghosting/trails gradually but will bring shimmering/flickering as a consequence. Play with the value until you are happy finding a middle ground.

Despite that though, if the artifacts bother you that much then the only other solution is just simply disabling the SSGI to begin with. Or you can switch to performance preset which has SSGI disabled and overall is a much cleaner final image.

![](GithubContent/ConfigurationGuide300/ssgi-enable.png)

**The denoising is required** as without it the SSGI will be adding a signifcant amount of noise to the final image *(which unfortunately plauged 2.x versions since a dedicated denoising pipeline couldn't be implemented due to older framework limitations)*. The tradeoff for the noise is a smoother filtered image, but prone to ghosting/trails which in my opinon is much more desirable than having no denoising to begin with. Pick your poison.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssgi-filtered.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssgi-raw.jpg" width="49%" />
</p>

*SSGI Debug View | Left: Denoised SSGI | Right: Undenoised SSGI*

## Screen Space Filtered Reflections Ghosting/Trails

SSR Alternatives elaborated on later.
- [Screen Space Stohastic Reflections](#screen-space-stohastic-reflections)
- [Screen Space Reflections (Sharp)](#screen-space-reflections-sharp)

3.0 Shipped with Screen-Space Filtered Reflections, which is an old-school style approach of doing SSR by blurring the traced reflection buffer afterwards to simulate glossy/blurry reflections on rough materials. The reflections are not as accurate as ```SSR_STOHASTIC``` but they are noiseless and the end result is very coherent/smooth reflections on surfaces.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-filtered-still.jpg" width="100%" />
</p>

Now similar to the [SSGI](#screen-space-global-illumination-ssgi-ghostingtrails), with how the game handles much of it's rendering there are issues that create instability in the image during motion that creep into the SSR and can cause shimmering/flickering to reflections. To combat this, in the filtering pipeline of the SSR buffer there is a full resolution temporal filter to stabilize the image during motion. It works quite well but just like with SSGI this full resolution temporal filter can be prone to ghosting/trails or smears that can muddy up reflection quality.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-filtered-still.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssr-filtered-move.jpg" width="49%" />
</p>

*Screen Space Filtered Reflections: Left is a still frame, right is movement within the scene revealing ghosting/trails/smears in reflections*

To manage this, the easiest solution is to disable this full resolution temporal filter which will help mitigate much of the ghosting/smearing, but not entirely.

![](GithubContent/ConfigurationGuide300/ssr-full-res-temporal-disable.png)

The downside however *(just like with the SSGI)* disabling this will reduce the stability of the reflections and cause more shimmering/flickering to occur in the final reflections as a consequence. So for finer control, re-enable the full resolution temporal filter and the settings to adjust the amount of blended historical frames are these two sections.

![](GithubContent/ConfigurationGuide300/ssr-full-res-temporal-frames.png)

*SSR Filtered: Full Resolution Temporal History Frames*

![](GithubContent/ConfigurationGuide300/ssr-temporal-frames.png)

*SSR Filtered: First Low-Res Temporal Pass History Frames*

As usual reducing these values will improve the ghosting/trails that can occur, but comes with the downside/consequence of increased shimmering/flickering that can occur during motion. This is just a side effect of filtering. Now unlike SSGI you fortunately have more options to deal with the artifacts that can come about from screen-space reflections.

### Screen Space Stohastic Reflections

The other option you have is to switch the SSR Filtered Reflections *(enabled by default on Maximum Dood and Mod Author)* to SSR Stohastic Reflections. *(enabled by default on Performance)*

***NOTE: SSR Stohastic is enabled by default on Performance Preset***

![](GithubContent/ConfigurationGuide300/ssr-stohastic-toggle.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-filtered.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssr-stohastic.jpg" width="49%" />
</p>

*Left: SSR Filtered | Right: SSR Stohastic*

Stohastic Reflections are the same as what shipped in 2.x versions and are technically higher quality and more accurate than the filtered SSR. The filtering artifacts from SSR are not present so in motion you won't get any smearing/trails. However, the Stohastic SSR does have it's own tradeoffs...

![](GithubContent/ConfigurationGuide300/ssr-stohastic-noise1.jpg)

In-motion noise can creep into the reflections. Not as extreme as the SSGI noise in 2.x versions but certainly there. Now there is still good news here in that with SSR Stohastic you can increase the amount of rays to reduce the noise during motion. This also of course has the added benifit of improving the quality of the SSR Stohastic Reflections, but comes at a large performance cost.

![](GithubContent/ConfigurationGuide300/ssr-stohastic-category.png)

![](GithubContent/ConfigurationGuide300/ssr-stohastic-rays-prop.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-stohastic.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssr-stohastic-max.jpg" width="49%" />
</p>

*Left: SSR Stohastic 1 ray per pixel | Right: SSR Stohastic 64 ray per pixel*

*NOTE: If you are pumping the amount of rays I recomend switching to white noise from blue noise for SSR Stohastic. As blue noise will only have the samples converge at a specific point since there is only so many slices in the blue noise texture.*

![](GithubContent/ConfigurationGuide300/ssr-stohastic-white-noies.png)

Now increasing the rays per pixel for SSR Stohastic will impact performance signifcantly. Quality and noise will be dramatically improved but if you don't have the performance headroom for it and are still OCD about noise then there is another option for you.

### Screen Space Reflections (Sharp)

This is the last option for Screen-Space Reflections that you can have with the mod. This does not have any filtering or any noise, and the unfortunate side effect is that it does not support rough/glossy reflections so reflections are always perfectly sharp. Despite that it is the most artifact "free" SSR that you could have.

![](GithubContent/ConfigurationGuide300/ssr-sharp-toggle.png)

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-stohastic.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssr-sharp.jpg" width="49%" />
</p>

*Left: SSR Stohastic | Right: SSR Sharp*

SSR Sharp reflections are much simpler, and quite similar to how the original game does it except coverage is increased *(because fallback reflection quality in the game is quite poor, so have to overcompensate with SSR)* but as mentioned earlier with it being much simpler there is no support for "glossy/blurry" reflections for rough materials. With rougher surfaces the intensity of these reflections are reduced to give the impression of a rougher material.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/ssr-sharp2.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/ssr-filtered2.jpg" width="49%" />
</p>

*Left: SSR Sharp | Right: SSR Filtered*

Now... despite all of that, if you are not satisfied with the results or any of the alternatives then the only other option is to disable SSR. So pick your poison.

## Flickering Contact Shadows

![](GithubContent/ConfigurationGuide300/contact-shadow-psycho.png)

***On Mod Author Preset*** especially contact shadows have the following property enabled that effectively maxes out the quality/precision of screen-space contact shadows and switches to a per-pixel-step march. The visual uplift from this property is very significant. 

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/contact-shadow-psycho-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/contact-shadow-psycho-on.jpg" width="49%" />
</p>

*Left: Contact Shadows Psycho Quality Off | Contact Shadows Psycho Quality On*

But... just like with any effects it comes with tradeoffs. The increased precision can cause visible flickering/shimmering with shadows from hair especially on characters during motion, or sometimes the environment itself. 

If this is undesired you can disable this property which will undo the max settings for the contact shadows. Relinquishing control back to the following regular properties that you can adjust to refine the quality/look of the contact shadows with reduced shimmering.

![](GithubContent/ConfigurationGuide300/contact-shadow-sun.png)

*Screen Space Contact Shadow Settings for Directional/Sun Light*

![](GithubContent/ConfigurationGuide300/contact-shadow-local.png)

*Screen Space Contact Shadow Settings for Local Lights (Lamps, Flashlights, Torches, Spotlights, etc)*

## Contact Shadows Falloff

Contact Shadows in Performance and Maximum Dood preset have a falloff option enabled by default. ***On Mod Author preset this falloff option is disabled.*** *(The reason being that it reduces the influence of the precise contact shadows in this preset, but the falloff introduces light leaking)*. Despite that it's understandable the downsides that this can create visually.

<p float="left">
    <img src="GithubContent/ConfigurationGuide300/contact-shadow-falloff-off.jpg" width="49%" />
    <img src="GithubContent/ConfigurationGuide300/contact-shadow-falloff-on.jpg" width="49%" />
</p>

*Left: Contact Shadows Falloff Off | Contact Shadows Falloff On*

The falloff is an option where as the contact shadow gets further from it's primary occluder, will drop/fade in intensity the further the contact shadow travels. For integration this works really well transitioning into the regular game shadowmaps, but can introduce light leaking as the shadow does not fully block out light that might bleed through it. 

Despite that, with it off it can give the impression of a flawed and artifacty shadow as it appears incomplete since the contact shadow rays can only travel so far. If you prefer to have the falloff on then this is how you can re-enable.

![](GithubContent/ConfigurationGuide300/contact-shadow-category.png)

![](GithubContent/ConfigurationGuide300/contact-shadow-fallof-props.png)