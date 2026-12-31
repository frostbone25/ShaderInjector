//LibraryVolumetricClouds.hlsl

#ifndef LIBRARY_VOLUMETRIC_CLOUDS
//[NO CONFIG]
#define LIBRARY_VOLUMETRIC_CLOUDS

#include "LibraryRandom.hlsl"
#include "LibraryVolumeRendering.hlsl"

//||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||
//fair-weather cumulus field. distances are kilometers, altitudes are above the atmosphere ground height.
//density follows an fbm-threshold model (density grows with how far the noise exceeds a height-dependent threshold),
//biased by two procedural grids of cumulus cells: scattered small clouds and sparse large masses. each cell is a
//central dome with lobes around it and a thin wispy skirt underneath. shadow consumers (directional light, aerial
//perspective) evaluate the same cells with the mean noise value, without textures.

//|||||||||||||||||||||||||||||||||| GENERAL ||||||||||||||||||||||||||||||||||

//Overall amount of cloud in the sky. 0 is a clear sky, 0.5 is the tuned fair-weather cumulus field, 1 is a crowded,
//nearly broken sky. Fills or empties cloud cells and swells or shrinks every cloud; shadows follow automatically.

//how cloudy the sky is overall (cloud shadows follow along)
//0 is a clear sky, 0.5 is your typical nice weather clouds, 1 is pretty much fully covered
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D
#define VOLUMETRIC_CLOUD_COVERAGE 0.5

//Turns the volumetric cumulus clouds on or off.

//(DYNAMIC_SKY_ENABLE ONLY)
//adds full 3D clouds that have actual depth, catch sunlight, and drift with the wind
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_VOLUMETRIC_CLOUDS

//Wind velocity (x, y) in km per second. Moves the whole cloud field; also sets the direction clouds stretch and lean.

//wind direction and speed (x, y) in kilometers per second, this moves all of the clouds and also controls which way they stretch and lean
//bigger numbers means faster clouds, negative numbers flips the direction
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float2
// [CONFIG DEFAULT]: float2(0.05, 0.006)
// [CONFIG RANGE]: [-0.2, 0.2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D
#define VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND float2(0.05, 0.006)

//How fast the cloud noise rises, so billows slowly churn instead of only drifting.

//how fast the cloud detail rises up, this makes the clouds slowly change shape over time instead of just sliding past (0 = off)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.002
// [CONFIG RANGE]: [0, 0.02]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D
#define VOLUMETRIC_CLOUD_UPDRAFT_KM_PER_SECOND 0.002

//Furthest distance at which clouds are drawn toward the horizon.

//how far towards the horizon the 3D clouds get drawn, in kilometers
//HIGHER VALUES: clouds reach farther into the distance
//LOWER VALUES: the sky in the distance stays clear
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 200.0
// [CONFIG RANGE]: [20, 400]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D
#define VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM 200.0

//Fraction of the draw distance over which distant clouds fade out, avoiding a hard cut-off.

//how gradually clouds far away fade out
//HIGHER VALUES: long soft fade
//LOWER VALUES: clouds stay solid longer, but the cut-off is more visible
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D
#define VOLUMETRIC_CLOUD_HORIZON_FADE_FRACTION 0.35

//|||||||||||||||||||||||||||||||||| MODELING: LAYER ||||||||||||||||||||||||||||||||||

//how high up the flat bottom of the clouds is, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.5
// [CONFIG RANGE]: [0.2, 5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LAYER_BASE_KM 1.5

//how thick the whole cloud layer is in kilometers, no cloud can grow taller than this
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.2
// [CONFIG RANGE]: [0.5, 6]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LAYER_DEPTH_KM 2.2

//Opacity of fully formed cloud (extinction per km). Higher looks denser and more solid.

//how solid the clouds look
//HIGHER VALUES: dense solid clouds with crisp edges
//LOWER VALUES: light misty clouds that you can see through
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 60.0
// [CONFIG RANGE]: [5, 200]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_DENSITY_PER_KM 60.0

//|||||||||||||||||||||||||||||||||| MODELING: SMALL CLOUDS ||||||||||||||||||||||||||||||||||

//Spacing of the grid that places the scattered small clouds. Smaller packs more, smaller clouds.

//how far apart the small clouds are, in kilometers
//HIGHER VALUES: less clouds, but bigger
//LOWER VALUES: more clouds, but smaller and packed closer together
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.5, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CELL_PITCH_KM 2.0

//Fraction of small-cloud grid cells that contain a cloud.

//how many of the spots for small clouds actually get one, 0 is none and 1 is every spot
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.55
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CELL_FILL 0.55

//Smallest small-cloud radius, as a fraction of the grid spacing.

//how big the smallest of the small clouds are, compared to their spacing
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.06
// [CONFIG RANGE]: [0.02, 0.45]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CELL_SIZE_MIN 0.06

//Largest small-cloud radius, as a fraction of the grid spacing.

//how big the largest of the small clouds are, compared to their spacing
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.32
// [CONFIG RANGE]: [0.02, 0.45]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CELL_SIZE_MAX 0.32

//Skews small-cloud sizes toward the minimum. Higher gives more tiny puffs and fewer medium clouds.

//controls the mix of small cloud sizes
//HIGHER VALUES: mostly tiny puffs, only a few medium ones
//LOWER VALUES: more even mix, more medium ones
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.6
// [CONFIG RANGE]: [0.5, 5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CELL_SIZE_BIAS 2.6

//breaks up the small clouds even more so they turn into ragged puffs, while the big ones stay solid
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.4
// [CONFIG RANGE]: [1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CLOUD_EROSION_BOOST 1.4

//Clouds smaller than this radius receive the small-cloud erosion boost.

//any cloud smaller than this (radius in kilometers) counts as small, and gets the extra break-up from VOLUMETRIC_CLOUD_SMALL_CLOUD_EROSION_BOOST
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.9
// [CONFIG RANGE]: [0.1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SMALL_CLOUD_SIZE_KM 0.9

//|||||||||||||||||||||||||||||||||| MODELING: LARGE CLOUDS ||||||||||||||||||||||||||||||||||

//adds a second layer with a few big clouds in between all of the small ones
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define ENABLE_VOLUMETRIC_CLOUD_LARGE_LAYER

//Spacing of the large-cloud grid relative to the small one. Higher makes large clouds wider and rarer.

//how far apart the big clouds are, compared to the small ones
//HIGHER VALUES: bigger, but less of them
//LOWER VALUES: not as big, but closer together
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.4
// [CONFIG RANGE]: [1, 6]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LARGE_CELL_PITCH_SCALE 2.4

//Fraction of large-cloud grid cells that contain a cloud.

//how many of the spots for big clouds actually get one, 0 is none and 1 is every spot
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.16
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LARGE_CELL_POPULATION 0.16

//Smallest large-cloud radius, as a fraction of its grid spacing.

//how big the smallest of the big clouds are, compared to their spacing
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.3
// [CONFIG RANGE]: [0.05, 0.45]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LARGE_CELL_SIZE_MIN 0.3

//Largest large-cloud radius, as a fraction of its grid spacing.

//how big the largest of the big clouds are, compared to their spacing
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.44
// [CONFIG RANGE]: [0.05, 0.45]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LARGE_CELL_SIZE_MAX 0.44

//|||||||||||||||||||||||||||||||||| MODELING: CLOUD SHAPE ||||||||||||||||||||||||||||||||||

//Stretches cloud footprints along the wind direction.

//stretches the clouds along the direction of the wind (1 = no stretching)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.15
// [CONFIG RANGE]: [1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CELL_STRETCH 1.15

//Lowest height of a cloud's central dome, relative to its radius.

//how tall the flattest clouds are, compared to how wide they are
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.45
// [CONFIG RANGE]: [0.1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CENTER_RISE_MIN 0.45

//Tallest height of a cloud's central dome, relative to its radius.

//how tall the tallest clouds are, compared to how wide they are
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0.1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CENTER_RISE_MAX 1.0

//Hard cap on central dome height, so large clouds spread out instead of up.

//max height a cloud can have in kilometers, this makes big clouds spread out instead of turning into towers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.9
// [CONFIG RANGE]: [0.1, 5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM 0.9

//Number of lobes around each cloud's centre; more lobes give lumpier, more irregular outlines (costs performance).

//how many extra bulges every cloud gets around its middle
//HIGHER VALUES: lumpier, more natural looking clouds
//LOWER VALUES: simple rounder clouds
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 4
// [CONFIG RANGE]: [0, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBES 4

//Closest lobe distance from the centre, relative to the cloud radius.

//how close the bulges can sit to the middle of the cloud, compared to the size of the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.7
// [CONFIG RANGE]: [0, 1.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_OFFSET_MIN 0.7

//Furthest lobe distance from the centre, relative to the cloud radius.

//how far the bulges can sit from the middle of the cloud, compared to the size of the cloud
//HIGHER VALUES: more spread out, ragged clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.1
// [CONFIG RANGE]: [0, 1.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_OFFSET_MAX 1.1

//Smallest lobe radius, relative to the cloud radius.

//how big the smallest bulges are, compared to the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.4
// [CONFIG RANGE]: [0.1, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_SCALE_MIN 0.4

//Largest lobe radius, relative to the cloud radius.

//how big the largest bulges are, compared to the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.7
// [CONFIG RANGE]: [0.1, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_SCALE_MAX 0.7

//Lowest lobe height, relative to the central dome.

//how tall the flattest bulges are, compared to the middle of the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.45
// [CONFIG RANGE]: [0.1, 1.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_HEIGHT_MIN 0.45

//Tallest lobe height, relative to the central dome.

//how tall the tallest bulges are, compared to the middle of the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.85
// [CONFIG RANGE]: [0.1, 1.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_HEIGHT_MAX 0.85

//Lobe bases sit up to this far above the cloud base, giving stepped, uneven undersides.

//how far the bulges can sit above the flat bottom of the cloud, in kilometers
//HIGHER VALUES: uneven, stepped undersides
//LOWER VALUES: flat undersides
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.15
// [CONFIG RANGE]: [0, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_LOBE_BASE_LIFT_KM 0.15

//How strongly cloud footprints are distorted from ellipses into irregular blobs.

//how much the outline of a cloud gets bent out of shape
//HIGHER VALUES: irregular, natural looking outlines
//LOWER VALUES: smooth oval outlines
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_FOOTPRINT_WARP 0.35

//Frequency of the footprint distortion; higher gives smaller, busier wobbles.

//size of those bends in the cloud outline
//HIGHER VALUES: small busy wobbles
//LOWER VALUES: big gentle bends
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.9
// [CONFIG RANGE]: [0.1, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_FOOTPRINT_WARP_SCALE 0.9

//How far cloud tops lean downwind, in km per km of height.

//how far the top of the clouds lean over because of the wind (0 = straight up)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_WIND_SHEAR 0.25

//Size of the regions that make some areas cloudier and others clearer.

//some areas of the sky are cloudier or clearer than others, this is how big those areas are in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 22.0
// [CONFIG RANGE]: [2, 100]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_REGION_SIZE_KM 22.0

//How much cloudiness varies between regions. 0 spreads clouds evenly.

//how different those cloudier/clearer areas are from each other
//HIGHER VALUES: clear areas right next to really cloudy ones
//LOWER VALUES: clouds are spread evenly over the sky
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.7
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_REGION_VARIATION 0.7

//|||||||||||||||||||||||||||||||||| MODELING: BASE AND SKIRT ||||||||||||||||||||||||||||||||||

//Height over which the flat cloud base fades in; smaller gives crisper bases.

//how soft the flat bottom of the clouds is, in kilometers
//HIGHER VALUES: soft misty undersides
//LOWER VALUES: crisp flat undersides
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.12
// [CONFIG RANGE]: [0.01, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_BASE_FADE_KM 0.12

//Density at the bottom of each cloud relative to its core, for thinner, wispier undersides.

//how solid the bottom of a cloud is, compared to its middle
//HIGHER VALUES: solid undersides
//LOWER VALUES: thin wispy undersides
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_BASE_DENSITY 0.35

//Extra erosion near the bottom of each cloud.

//how much more the bottom of a cloud gets broken up into wisps (1 = same as the rest of the cloud)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.4
// [CONFIG RANGE]: [1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_BASE_EROSION_BOOST 1.4

//Fraction of the cloud height over which the thinner, more eroded base blends into the full cloud.

//how far up the thinner/broken up bottom of the cloud reaches, as a fraction of the cloud height
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0.05, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_BASE_PROFILE_HEIGHT 0.35

//Width of the thin, wispy skirt under each cloud, relative to the cloud radius.

//how wide the wispy bits under each cloud are, compared to the size of the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.4
// [CONFIG RANGE]: [1, 2.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SKIRT_REACH 1.4

//Height of the skirt above the cloud base.

//how tall the wispy bits under each cloud are, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.12
// [CONFIG RANGE]: [0.02, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SKIRT_DEPTH_KM 0.12

//How torn and broken the skirt is.

//how torn up the wispy bits under each cloud are
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 5.0
// [CONFIG RANGE]: [1, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SKIRT_EROSION 5.0

//How much skirt forms; higher leaves fewer wisps.

//how many of the wispy bits show up under each cloud
//HIGHER VALUES: less wisps
//LOWER VALUES: more wisps
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.15
// [CONFIG RANGE]: [-0.5, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SKIRT_THRESHOLD 0.15

//Density of the skirt relative to the cloud core.

//how visible the wispy bits are, compared to the solid part of the cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_SKIRT_OPACITY 0.25

//|||||||||||||||||||||||||||||||||| MODELING: NOISE AND EROSION ||||||||||||||||||||||||||||||||||

//Size of the cloud noise; the largest billows are about a quarter of this.

//size of the billows that shape the clouds in kilometers (the biggest billows are about a quarter of this)
//HIGHER VALUES: big smooth billows
//LOWER VALUES: small busy billows
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 4.0
// [CONFIG RANGE]: [0.5, 16]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_NOISE_TILE_KM 4.0

//How strongly noise carves the clouds. Higher gives more holes, wisps and broken edges.

//how much the clouds get carved up
//HIGHER VALUES: more holes, wisps and broken edges
//LOWER VALUES: smooth solid clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.6
// [CONFIG RANGE]: [0.5, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_EROSION 3.6

//How strongly the cloud cells decide where cloud forms, versus the noise alone.

//how strict the clouds stick to their round shape
//HIGHER VALUES: clearly separated clouds
//LOWER VALUES: looser, more random clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.75
// [CONFIG RANGE]: [0, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CELL_INFLUENCE 0.75

//Limits how solid cloud cores become, so noise still breaks up their insides.

//limits how solid the middle of a cloud can get
//HIGHER VALUES: solid middle
//LOWER VALUES: the middle stays broken up with detail
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CELL_COVERAGE_CAP 0.5

//How quickly cloud stops forming outside a cell; higher keeps the gaps between clouds clean.

//how quickly a cloud ends at its outline
//HIGHER VALUES: clean gaps between the clouds
//LOWER VALUES: loose bits of cloud drift into the gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_CELL_FALLOFF 3.0

//Overall condensation threshold. Lower makes everything cloudier, higher thins all clouds.

//fine tuning for how easy it is for clouds to form anywhere
//HIGHER VALUES: thinner clouds, less of them
//LOWER VALUES: thicker clouds, more of them
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [-1, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_THRESHOLD_BASE 0.0

//Extra threshold toward the top of the layer, rounding and thinning cloud tops.

//how much harder it is for clouds to form towards the top of the layer
//HIGHER VALUES: rounder, thinner tops
//LOWER VALUES: fuller, flatter tops
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.3
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_THRESHOLD_TOP 0.3

//Size of the finest noise detail on cloud edges.

//size of the finest detail on the cloud edges, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0.05, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_WISP_TILE_KM 0.35

//Strength of the fine edge detail.

//how strong the finest detail on the cloud edges is (0 = smooth edges)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.2
// [CONFIG RANGE]: [0, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Modeling
#define VOLUMETRIC_CLOUD_WISP_WEIGHT 0.2

//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||

//Brightness of sunlight on the clouds.

//how bright the sun lights up the 3D clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 400000.0
// [CONFIG RANGE]: [0, 2000000]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH 400000.0

//Brightness of moonlight on the clouds.

//how bright the moon lights up the 3D clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 100]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH 1.0

//Amount of blue sky light the clouds receive; mainly brightens shadowed sides and tops.

//how much light the clouds get from the sky
//HIGHER VALUES: the shaded side is brighter and bluer
//LOWER VALUES: the shaded side is darker, more contrast
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.7
// [CONFIG RANGE]: [0, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_SKYLIGHT_SCALE 0.7

//Sunlight reflected up from the ground onto cloud undersides.

//how much sunlight the ground bounces back up onto the underside of the clouds
//HIGHER VALUES: brighter undersides
//LOWER VALUES: darker undersides
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.12
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_GROUND_BOUNCE_ALBEDO 0.12

//How much the cloud itself blocks sky and ground light; higher gives darker undersides and deeper interiors.

//how much a cloud blocks the light from the sky and ground from getting inside of it
//HIGHER VALUES: darker undersides, clouds look deeper
//LOWER VALUES: flatter, brighter clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.2
// [CONFIG RANGE]: [0, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_AMBIENT_SHADOWING 2.2

//Forward scattering strength: bright silver linings when looking toward the sun.

//how strong the glowing edges are when you look towards the sun (silver lining)
//HIGHER VALUES: brighter, tighter glow around the sun
//LOWER VALUES: more even brightness
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.8
// [CONFIG RANGE]: [0, 0.99]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_PHASE_G_FORWARD 0.8

//Back scattering strength: keeps sunlit faces bright with the sun behind you.

//keeps the clouds bright when the sun is behind you, closer to -1 is stronger and 0 is off
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: -0.25
// [CONFIG RANGE]: [-0.99, 0]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_PHASE_G_BACKWARD -0.25

//Balance between forward (1) and back (0) scattering.

//balance between the glow towards the sun and the brightness away from it
//HIGHER VALUES: more glow when you look towards the sun
//LOWER VALUES: brighter clouds when the sun is behind you
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.55
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_PHASE_FORWARD_BLEND 0.55

//Strength of light bouncing around inside the cloud. Higher gives brighter, softer clouds.

//how much light bounces around inside of the clouds
//HIGHER VALUES: brighter, softer, fluffier clouds
//LOWER VALUES: darker clouds with harder shading
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.2
// [CONFIG RANGE]: [0, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_MS_STRENGTH 3.2

//How quickly bounced light fades deeper inside. Higher gives stronger contrast between lit and shadowed sides.

//how quickly that bounced light fades deeper into the cloud
//HIGHER VALUES: more contrast between the lit and shaded side
//LOWER VALUES: light spreads through the whole cloud
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0.01, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_MS_DIFFUSION 0.35

//Forward bias of the bounced light.

//how much the bounced light keeps going away from the sun, higher values make the clouds glow a bit more when you look towards the sun
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 0.9]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_MS_PHASE_G 0.35

//Darkens thin wisps and crevices facing the sun ("powdered sugar" look).

//darkens thin wisps and creases on the sunny side, gives the clouds a "powdered sugar" kind of look (0 = off)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_POWDER_DARKENING 0.35

//Depth into the cloud over which the powder darkening fades.

//how deep into the cloud the "powdered sugar" darkening goes, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.06
// [CONFIG RANGE]: [0.005, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shading
#define VOLUMETRIC_CLOUD_POWDER_DEPTH_KM 0.06

//Darkness of cloud shadows cast on the ground and into the atmosphere (light shafts).

//how dark the shadows from the clouds are, both on the ground and in the air (light shafts)
//HIGHER VALUES: darker shadows
//LOWER VALUES: lighter shadows (0 = none)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.6
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shadows
#define VOLUMETRIC_CLOUD_SHADOW_DENSITY_SCALE 0.6

//Shadows include each cloud's side lobes, so ground shadows and light shafts match the full cloud outline instead of
//only its central dome. Costs more in the directional light and inner atmosphere passes.

//ON: cloud shadows follow the full lumpy outline of every cloud
//OFF: cloud shadows are just simple round shapes
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shadows
#define ENABLE_VOLUMETRIC_CLOUD_SHADOW_LOBES

//|||||||||||||||||||||||||||||||||| QUALITY ||||||||||||||||||||||||||||||||||

//Maximum ray-march steps per pixel. Higher is more accurate but slower.

//max number of steps each pixel takes through the clouds
//HIGHER VALUES: cleaner, more accurate clouds, but slower
//LOWER VALUES: faster, but clouds can look noisy or have bits missing
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 96
// [CONFIG RANGE]: [16, 256]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_VIEW_STEPS 96

//Smallest ray-march step near the camera.

//how long the shortest step through the clouds is when they are close to the camera, in kilometers
//HIGHER VALUES: faster, but clouds up close lose detail
//LOWER VALUES: more detail, but slower
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.04
// [CONFIG RANGE]: [0.01, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_VIEW_MIN_STEP_KM 0.04

//How much the ray-march step grows with distance.

//how much longer the steps get for clouds that are farther away
//HIGHER VALUES: faster, but clouds in the distance get rougher
//LOWER VALUES: cleaner clouds in the distance, but slower
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.006
// [CONFIG RANGE]: [0.001, 0.05]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_VIEW_STEP_PER_KM 0.006

//Step multiplier through empty sky between clouds. Higher is faster but can miss small clouds.

//how fast the empty sky between the clouds gets skipped
//HIGHER VALUES: faster, but small clouds can get missed
//LOWER VALUES: finds every small cloud, but slower
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_VIEW_EMPTY_STRIDE_SCALE 3.0

//Random offset of ray-march samples; trades banding for noise that the temporal pass smooths.

//adds randomness to the steps through the clouds, this trades visible banding for noise (which gets blended away over time)
//HIGHER VALUES: no banding, bit more noise
//LOWER VALUES: less noise, but you can get banding
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_VIEW_JITTER 1.0

//Angular size of a reconstructed pixel, used to choose noise detail level. Lower is sharper but can shimmer.

//how much of the fine detail gets kept on clouds in the distance
//HIGHER VALUES: smoother clouds, more stable in motion
//LOWER VALUES: sharper clouds, but they can shimmer
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0015
// [CONFIG RANGE]: [0.0002, 0.01]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_PIXEL_FOOTPRINT 0.0015

//Distance beyond which the fine edge detail is skipped.

//past this distance (in kilometers) the finest edge detail gets skipped
//HIGHER VALUES: you can see the detail from farther away, but slightly slower
//LOWER VALUES: only clouds up close have the fine detail
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 30.0
// [CONFIG RANGE]: [1, 200]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_DETAIL_FADE_DISTANCE_KM 30.0

//Samples toward the sun for self-shadowing. Each step doubles in length.

//how many steps are used to figure out how much sunlight gets inside of a cloud (every step is twice as long as the last one)
//HIGHER VALUES: more accurate shading inside of the clouds, but slower
//LOWER VALUES: faster, but flatter shading
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 4
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_LIGHT_STEPS 4

//Length of the first self-shadowing step.

//how long the first step towards the sun is, in kilometers
//HIGHER VALUES: shading reaches deeper into big clouds
//LOWER VALUES: finer shading on the small shapes
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.06
// [CONFIG RANGE]: [0.01, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_LIGHT_STEP_KM 0.06

//Dense samples recompute self-shadowing only every Nth sample; 1 is the most accurate and slowest.

//how often the sunlight inside of a cloud gets recalculated, 1 is on every step, 3 is on every third step
//HIGHER VALUES: faster, but slightly rougher shading
//LOWER VALUES: more accurate, but slower
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 3
// [CONFIG RANGE]: [1, 6]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_LIGHT_MARCH_EVERY 3

//Samples thinner than this reuse nearby self-shadowing instead of recomputing it.

//parts of a cloud thinner than this just reuse the light that was calculated right next to them
//HIGHER VALUES: faster, but less accurate on thin wisps
//LOWER VALUES: more accurate, but slower
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_LIGHT_REUSE_OPTICAL_DEPTH 0.05

//Furthest distance at which self-shadowing may be reused.

//how far apart two points in a cloud can be and still share the same light, in kilometers
//HIGHER VALUES: faster, but less accurate
//LOWER VALUES: more accurate, but slower
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_LIGHT_REUSE_DISTANCE_KM 0.25

//Rays stop once the cloud in front is this opaque (remaining transmittance). Higher is faster.

//how solid a cloud has to be before we stop caring about anything behind it
//HIGHER VALUES: stops earlier, faster
//LOWER VALUES: stops later, slightly more accurate edges
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.04
// [CONFIG RANGE]: [0.001, 0.2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_OPAQUE_CUTOFF 0.04

//Longest distance a shadow ray is traced through the cloud layer.

//the longest distance that gets checked for cloud shadows on the way to the sun, in kilometers (mostly matters when the sun is low)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 200.0
// [CONFIG RANGE]: [10, 400]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_MAX_TRACE_DISTANCE_KM 200.0

//|||||||||||||||||||||||||||||||||| STORMS ||||||||||||||||||||||||||||||||||
//a slow, wind-driven "storm" noise over the cloud field. inside it clouds crowd together, grow taller and much denser
//(dark rain clouds), rain curtains hang from their bases down to the ground, and the ground turns wet and glossy.

//Master switch for everything storm related: storm clouds, storm fog, rain curtains, rain
//particles, wet surfaces and storm ambient blocking. Off forces all of them off, whatever their own toggles say.

//main switch for everything storm related (storm clouds, storm fog, rain, wet surfaces, darker ambient light)
//OFF: turns all of it off, no matter what the other storm switches say
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky
#define STORMS_ENABLE

#if defined(STORMS_ENABLE)
//[NO CONFIG]
//the internal switch every storm feature checks.
#define ENABLE_VOLUMETRIC_CLOUD_STORMS
#endif

//how much of the sky is covered by storms, 0 is no storms and 1 is storms everywhere
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_COVERAGE 0.25

//Typical size of a storm system. Storms drift with the cloud wind.

//how big a storm typically is in kilometers (storms drift with the wind)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 14.0
// [CONFIG RANGE]: [2, 60]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_SIZE_KM 14.0

//How gradually a storm fades into the fair-weather sky around it.

//how gradually a storm fades into the calmer sky around it
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.12
// [CONFIG RANGE]: [0.01, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_SOFTNESS 0.12

//Cloud coverage inside a storm (same meaning as the overall coverage); storms fill in the gaps between clouds.

//how closed up the clouds are inside of a storm, higher values fill in the gaps between clouds
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.85
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_CLOUD_COVERAGE 0.85

//How much denser storm clouds are. Denser clouds block more light, giving dark grey bases and deep shadows.

//how much denser storm clouds are than normal ones
//HIGHER VALUES: dark grey undersides and deep shadows
//LOWER VALUES: lighter storm clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG RANGE]: [1, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_DENSITY 3.0

//How much taller storm clouds grow than fair-weather cumulus.

//how much taller storm clouds get than normal ones (1 = same height)
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [1, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_HEIGHT_SCALE 2.0

//Tallest a storm cloud can grow above the cloud base (never more than the layer thickness).

//max height for storm clouds, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.8
// [CONFIG RANGE]: [0.5, 6]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_HEIGHT_LIMIT_KM 1.8

//Share of the sky light that still reaches the ground under a storm, which sets how much light bounces back up onto the
//undersides of storm clouds. Only affects the clouds: the sky, fog and rain are not darkened. 1 = no darkening.

//how much light still makes it to the ground under a storm, and bounces back up to the clouds
//HIGHER VALUES: brighter storm cloud undersides
//LOWER VALUES: darker undersides
//NOTE: this only changes the clouds, not the sky, fog or rain
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_SKY_LIGHT 0.25

//How much darker the undersides of storm clouds get: thick storm clouds block the sky light above them.

//how much darker the underside of storm clouds gets (1 = no extra darkening)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.5
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define VOLUMETRIC_CLOUD_STORM_BASE_SHADOWING 2.5

//|||||||||||||||||||||||||||||||||| STORM FOG ||||||||||||||||||||||||||||||||||

//Thickens the outdoor fog while a storm rolls over (around the camera and along the view), fading in and out with the
//storm's edges. The rain curtains under storm cores have their own density (Storms | Rain).

//(STORMS_ENABLE AND ENABLE_INNER_ATMOSTPHERE ONLY)
//makes the air thicker and mistier while a storm is over you, it fades in and out along with the storm
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Fog
#define ENABLE_STORM_FOG

//Storm haze density per km at ground level under a full storm, added on top of the area's own fog. 0.5 lets you see
//about 6 km, 1 about 3 km, 3 about 1 km. 0 = only the multiplier below.

//how thick the storm mist is (0 = off)
//to give you an idea, at 0.5 you can see about 6 km, at 1 about 3 km, and at 3 about 1 km
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Fog
#define STORM_FOG_DENSITY_PER_KM 0.5

//Height over which the storm haze thins out above the ground. Lower keeps it hugging the ground, higher fills the air
//up to the clouds.

//how high up the storm mist goes, in kilometers
//HIGHER VALUES: fills the air all the way up to the clouds
//LOWER VALUES: stays close to the ground
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0.1, 5]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Fog
#define STORM_FOG_HEIGHT_KM 1.0

//Multiplies the density of the area's own (game) fog under a full storm. 1 = unchanged, 2 = twice as dense.

//makes the fog that an area already has thicker during a storm, 1 is unchanged and 2 is twice as thick
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.5
// [CONFIG RANGE]: [0, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Fog
#define STORM_FOG_DENSITY_MULTIPLIER 1.5

//Only the core of a storm rains: 0 rains under the whole storm, higher values keep rain to its darkest middle.

//what part of a storm actually rains, 0 means it rains under the whole storm, higher values keep the rain to the dark middle
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.4
// [CONFIG RANGE]: [0, 0.95]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_THRESHOLD 0.4

//Density of the rain curtain (haze per km). Heavy rain at 1.5 lets you see roughly 2 km through it.

//how thick the curtains of rain in the distance are (0 = off), at 1.5 you can see about 2 km through heavy rain
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.5
// [CONFIG RANGE]: [0, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_DENSITY_PER_KM 1.5

//How far rain drifts downwind while falling, per km of fall; slants the curtains.

//how much the rain gets blown sideways as it falls (0 = straight down)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_SLANT 0.35

//Brightness of the rain curtain. Rain under a storm is lit mostly by the sky. Lower for darker rain.

//how bright the curtains of rain in the distance are, lower values for darker and gloomier rain
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_BRIGHTNESS 0.5

//Samples of the rain along each view ray (quarter resolution).

//how many points get checked for rain in the distance along each view direction
//HIGHER VALUES: smoother rain curtains, but slower
//LOWER VALUES: faster, but rougher rain
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 12
// [CONFIG RANGE]: [4, 32]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_SAMPLES 12

//Furthest distance at which rain curtains are drawn.

//how far away the rain curtains still get drawn, in kilometers
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 80.0
// [CONFIG RANGE]: [5, 200]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain
#define VOLUMETRIC_CLOUD_RAIN_MAX_DISTANCE_KM 80.0

//Surfaces under rain turn wet and glossy (lower roughness) in every lighting and reflection pass.

//(STORMS_ENABLE ONLY)
//makes the ground and objects look wet and shiny while it's raining on them
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Wet Surfaces
#define ENABLE_STORM_WET_SURFACES

//Roughness of fully wet surfaces, relative to dry. 0.3 makes rough ground about three times smoother.

//how shiny wet surfaces get
//HIGHER VALUES: barely wet (1 = same as dry)
//LOWER VALUES: smoother, more mirror-like
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.3
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Wet Surfaces
#define STORM_WET_ROUGHNESS_SCALE 0.3

//Overall strength of the wetness under rain.

//how strong the wet look is overall, 0 is dry and 1 is fully wet
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Wet Surfaces
#define STORM_WET_STRENGTH 1.0

//Wetness of walls and other vertical surfaces compared to the ground (rain mostly hits surfaces facing up).

//how wet walls and other upright surfaces get compared to the ground, 0 is dry walls and 1 is just as wet as the ground
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.4
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Wet Surfaces
#define STORM_WET_VERTICAL_SURFACES 0.4

//Metallic added to fully wet surfaces (scaled by how wet they are), raising their reflectivity. Like a water film,
//it also darkens the diffuse color a little. Skin, hair and eyes are left alone. 0 = roughness change only.

//makes wet surfaces reflect more, like there is a thin film of water on top (0 = off)
//this also darkens their color a little, skin/hair/eyes are left alone
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Wet Surfaces
#define STORM_WET_METALLIC_OFFSET 0.25

//Visible falling rain streaks around the camera while it is under a storm's rain.

//(STORMS_ENABLE AND DYNAMIC_SKY_ENABLE ONLY)
//shows falling rain around the camera when you are standing under a storm that rains
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_RAIN_PARTICLES

//How many raindrops there are. Heavier rain under the storm core always shows more drops.

//how many falling drops you see around the camera (heavier rain always shows more)
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_DENSITY 0.5

//Length of each rain streak in meters (the motion-blurred trail of a falling drop).

//how long each falling streak is, in meters
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.45
// [CONFIG RANGE]: [0.05, 1.5]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_LENGTH_M 0.45

//Thickness of each streak in millimeters. Thicker streaks read as heavier rain; distant ones thin out on their own.

//how thick each falling streak is in millimeters, thicker streaks look like heavier rain
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.5, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_WIDTH_MM 2.0

//How fast the drops fall, in meters per second (real rain falls at about 6 to 9).

//how fast the drops fall in meters per second (real rain is around 6 to 9)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 8.0
// [CONFIG RANGE]: [0.5, 20]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_SPEED_M_PER_S 8.0

//Brightness of the streaks: drops refract and reflect the sky around them, so they read as light grey lines.

//how bright the falling streaks are
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_BRIGHTNESS 1.0

//How much a streak hides what is behind it. Low values look like clear water, higher values like white rain.

//how solid the falling streaks look
//HIGHER VALUES: white, thick looking rain
//LOWER VALUES: clear see-through water
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.35
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_OPACITY 0.35

//How far from the camera rain streaks are drawn, in meters. Rain beyond it is covered by the rain curtain haze.

//how far from the camera the falling streaks get drawn in meters, past that the rain curtain takes over
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 60.0
// [CONFIG RANGE]: [5, 200]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_DISTANCE_M 60.0

//Depth layers of streaks (1 = only close drops, 3 = close, middle and far). Fewer layers cost less.

//how many depth layers of falling rain there are, 1 is only drops up close, 3 is close, middle and far drops
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 3
// [CONFIG RANGE]: [1, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Storms | Rain Particles
#define RAIN_PARTICLE_LAYERS 3

//with storms off, the individual storm features are forced off too (their code is not compiled in at all).
#if !defined(STORMS_ENABLE)
    #undef ENABLE_STORM_FOG
    #undef ENABLE_STORM_WET_SURFACES
    #undef ENABLE_RAIN_PARTICLES
#endif

//|||||||||||||||||||||||||||||||||| CLOUDS 2D (SHARED) ||||||||||||||||||||||||||||||||||

//Sky light on the 2D cloud layers (cirrus/altocumulus), as a fraction of the average sky brightness.

//how much light from the sky brightens up the flat (2D) clouds
//HIGHER VALUES: brighter and softer clouds
//LOWER VALUES: darker clouds, mostly lit by the sun
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG RANGE]: [0, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define VOLUMETRIC_CLOUD_AMBIENT_STRENGTH 0.05

//the cloud field is reusable before the sky draw; the caller supplies time and the common curvature reference.
//positions and distances use kilometers in the game's z-up world coordinates.
struct VolumetricCloudContext
{
    float3 cameraPositionKm;
    float gameTimeSeconds;
    float planetRadiusKm;
    float groundAltitudeKm;
};

VolumetricCloudContext CreateVolumetricCloudContext(float3 cameraPositionKm, float gameTimeSeconds, float planetRadiusKm, float groundAltitudeKm)
{
    VolumetricCloudContext cloudContext;
    cloudContext.cameraPositionKm = cameraPositionKm;
    cloudContext.gameTimeSeconds = gameTimeSeconds;
    cloudContext.planetRadiusKm = planetRadiusKm;
    cloudContext.groundAltitudeKm = groundAltitudeKm;

    return cloudContext;
}

//|||||||||||||||||||||||||||||||||| NOISE HELPERS ||||||||||||||||||||||||||||||||||

float CloudValueNoise2D(float2 noisePosition)
{
    int2 noiseCell = (int2)floor(noisePosition);
    float2 cellFraction = frac(noisePosition);
    float2 smoothFraction = cellFraction * cellFraction * (3.0 - 2.0 * cellFraction);

    float cornerNoise00 = GenerateHashedRandomFloat(noiseCell + int2(0, 0));
    float cornerNoise10 = GenerateHashedRandomFloat(noiseCell + int2(1, 0));
    float cornerNoise01 = GenerateHashedRandomFloat(noiseCell + int2(0, 1));
    float cornerNoise11 = GenerateHashedRandomFloat(noiseCell + int2(1, 1));
    return lerp(lerp(cornerNoise00, cornerNoise10, smoothFraction.x), lerp(cornerNoise01, cornerNoise11, smoothFraction.x), smoothFraction.y);
}

//|||||||||||||||||||||||||||||||||| LAYER GEOMETRY ||||||||||||||||||||||||||||||||||

void GetCloudLayerBoundsKm(out float baseAltitudeKm, out float topAltitudeKm, VolumetricCloudContext cloudContext)
{
    baseAltitudeKm = cloudContext.groundAltitudeKm + VOLUMETRIC_CLOUD_LAYER_BASE_KM;
    topAltitudeKm = baseAltitudeKm + VOLUMETRIC_CLOUD_LAYER_DEPTH_KM;
}

float CloudAltitudeKm(float3 worldPositionKm, VolumetricCloudContext cloudContext)
{
    float2 horizontalOffsetKm = worldPositionKm.xy - cloudContext.cameraPositionKm.xy;
    float curvatureDropKm = dot(horizontalOffsetKm, horizontalOffsetKm) / (2.0 * cloudContext.planetRadiusKm);
    return worldPositionKm.z + curvatureDropKm;
}

float2 GetCloudWindOffsetKm(VolumetricCloudContext cloudContext)
{
    return VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND * cloudContext.gameTimeSeconds;
}

float2 GetCloudWindAxis()
{
    float2 windAxis = VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND;
    return dot(windAxis, windAxis) > 1.0e-12 ? normalize(windAxis) : float2(1.0, 0.0);
}

//|||||||||||||||||||||||||||||||||| WEATHER (PROCEDURAL CUMULUS CELLS) ||||||||||||||||||||||||||||||||||

//fields below this are treated as empty air: only the rarest noise peaks would condense there, and skipping them keeps
//the empty-space strides effective.
//[NO CONFIG]
#define VOLUMETRIC_CLOUD_EMPTY_FIELD -0.75

//[NO CONFIG]
//cloud bodies never rise higher than this above the base (dome height limit plus lobe lift), so shadow rays only need
//to step through this band instead of the whole layer depth.
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    #define VOLUMETRIC_CLOUD_SHADOW_BAND_KM min(VOLUMETRIC_CLOUD_LAYER_DEPTH_KM, max(VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM, VOLUMETRIC_CLOUD_STORM_HEIGHT_LIMIT_KM) + VOLUMETRIC_CLOUD_LOBE_BASE_LIFT_KM)
#else
    #define VOLUMETRIC_CLOUD_SHADOW_BAND_KM min(VOLUMETRIC_CLOUD_LAYER_DEPTH_KM, VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM + VOLUMETRIC_CLOUD_LOBE_BASE_LIFT_KM)
#endif

//how far the dark underside of a storm cloud fades out past its domes, in footprint units (0 = at the dome's outline).
//[NO CONFIG]
#define VOLUMETRIC_CLOUD_STORM_SHADE_REACH 0.55

//storm clouds thinner than this are shaded as if they were this thick, so their rim does not count as a lit cloud top.
//[NO CONFIG]
#define VOLUMETRIC_CLOUD_STORM_SHADE_THICKNESS_KM 0.5

struct CloudWeatherSample
{
    float field;        //hemi-ellipsoid field: 1 at a base center, 0 on the ellipsoid, negative outside
    float coverage;     //largest footprint value at this column (0 outside every cell, 1 at a center)
    float footprint;    //the same value without the clamp: it keeps falling below 0 outside the cells
    float thicknessKm;  //height of the tallest dome over this column
    float skirtField;   //field of the wide, thin base skirts (same convention as field)
    float sizeKm;       //footprint radius of the cell that dominates this sample
};

//slowly varying weather inputs: regional clustering and the footprint warp change over kilometers, so a light march
//can reuse the values of the view sample it starts from instead of re-evaluating six value noises per light sample.
struct CloudWeatherFrame
{
    float2 warpCells;           //footprint warp, in cell units
    float presenceThreshold;    //fraction of cells populated here
    float largePresenceThreshold; //fraction of large-layer cells populated here
    float storm;                //0 = fair weather, 1 = storm core
    float coverage;             //local cloud coverage (overall coverage raised toward the storm coverage)
};

//|||||||||||||||||||||||||||||||||| STORM FIELD ||||||||||||||||||||||||||||||||||

//storm strength at a wind-relative field position: low-frequency value noise, thresholded by the storm coverage.
float GetCloudStormFromField(float2 fieldPositionKm)
{
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    float stormCoverage = saturate(VOLUMETRIC_CLOUD_STORM_COVERAGE);

    if (stormCoverage <= 0.0)
        return 0.0;

    float2 stormPosition = fieldPositionKm / max(VOLUMETRIC_CLOUD_STORM_SIZE_KM, 0.1);
    float stormNoise = CloudValueNoise2D(stormPosition + float2(31.7, 11.3)) * 0.7 + CloudValueNoise2D(stormPosition * 2.13 + float2(5.9, 47.1)) * 0.3;

    //the two-octave value noise mostly spans 0.15..0.85, so coverage maps onto that range.
    float stormThreshold = lerp(0.85, 0.15, stormCoverage);
    float softness = max(VOLUMETRIC_CLOUD_STORM_SOFTNESS, 0.01);
    return smoothstep(stormThreshold - softness, stormThreshold + softness, stormNoise);
#else
    return 0.0;
#endif
}

float GetCloudStorm(float2 worldPositionKm, float gameTimeSeconds)
{
    return GetCloudStormFromField(worldPositionKm - VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND * gameTimeSeconds);
}

//rain intensity (0..1) at a height below the cloud base: the rain there fell from the storm a little upwind.
float GetCloudRain(float2 worldPositionKm, float heightBelowBaseKm, float gameTimeSeconds)
{
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    float2 windAxis = dot(VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND, VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND) > 1.0e-12 ? normalize(VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND) : float2(1.0, 0.0);
    float2 sourcePositionKm = worldPositionKm - windAxis * (max(heightBelowBaseKm, 0.0) * VOLUMETRIC_CLOUD_RAIN_SLANT);
    float storm = GetCloudStorm(sourcePositionKm, gameTimeSeconds);
    return saturate((storm - VOLUMETRIC_CLOUD_RAIN_THRESHOLD) / max(1.0 - VOLUMETRIC_CLOUD_RAIN_THRESHOLD, 1.0e-3));
#else
    return 0.0;
#endif
}

//wetness (0..1) of a surface under the rain; outdoors = the dynamic sky is active (sun or moon present).
float GetStormSurfaceWetness(float3 worldPositionCm, float3 worldNormal, float gameTimeSeconds, bool outdoors)
{
#if defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS) && defined(ENABLE_STORM_WET_SURFACES)
    float3 worldPositionKm = worldPositionCm * 1.0e-5;
    float heightBelowBaseKm = VOLUMETRIC_CLOUD_LAYER_BASE_KM - worldPositionKm.z;

    if (!outdoors || heightBelowBaseKm <= 0.0 || STORM_WET_STRENGTH <= 0.0)
        return 0.0;

    float rain = GetCloudRain(worldPositionKm.xy, heightBelowBaseKm, gameTimeSeconds);
    float facing = lerp(saturate(STORM_WET_VERTICAL_SURFACES), 1.0, saturate(worldNormal.z));
    return saturate(rain * facing * STORM_WET_STRENGTH);
#else
    return 0.0;
#endif
}

//how overcast it is along a view ray: the storm over the camera, then over points 1.5 and 5 km out (fog and rain near
//the camera dominate what is seen).
float GetStormOvercast(float3 cameraPositionKm, float3 viewDirection, float maximumDistanceKm, float gameTimeSeconds)
{
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    float nearDistanceKm = min(maximumDistanceKm, 1.5);
    float farDistanceKm = min(maximumDistanceKm, 5.0);
    float overhead = GetCloudStorm(cameraPositionKm.xy, gameTimeSeconds);
    float nearStorm = GetCloudStorm(cameraPositionKm.xy + viewDirection.xy * nearDistanceKm, gameTimeSeconds);
    float farStorm = GetCloudStorm(cameraPositionKm.xy + viewDirection.xy * farDistanceKm, gameTimeSeconds);
    return overhead * 0.5 + nearStorm * 0.3 + farStorm * 0.2;
#else
    return 0.0;
#endif
}

//storm strength directly over a surface (0 = fair weather), only below the cloud base: the overcast that blocks its sky
//light. worldPositionCm is in world centimeters.
float GetStormOverheadAtSurface(float3 worldPositionCm, float gameTimeSeconds)
{
#if defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    float3 worldPositionKm = worldPositionCm * 1.0e-5;

    if (worldPositionKm.z >= VOLUMETRIC_CLOUD_LAYER_BASE_KM)
        return 0.0;

    return GetCloudStorm(worldPositionKm.xy, gameTimeSeconds);
#else
    return 0.0;
#endif
}

//scale for the sky light that reaches the ground under a storm; only the ground bounce onto the clouds uses it.
float GetStormSkyLightScale(float overcast)
{
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    return lerp(1.0, saturate(VOLUMETRIC_CLOUD_STORM_SKY_LIGHT), saturate(overcast));
#else
    return 1.0;
#endif
}

float ApplyStormWetRoughness(float roughness, float wetness)
{
    return roughness * lerp(1.0, saturate(STORM_WET_ROUGHNESS_SCALE), saturate(wetness));
}

//|||||||||||||||||||||||||||||||||| SKY EXPOSURE (INTERIORS) ||||||||||||||||||||||||||||||||||

//The game's fog contexts say how much sunlight reaches each area (the directional light pass already dims surfaces by
//it). A context whose sunlight is at least this strong counts as fully outdoors; weaker ones (interiors) fade out the
//dynamic sky's fog lighting, light shafts, storm fog, rain and wet surfaces, and keep the game's own fog.

//decides what areas count as outdoors, based on how much sunlight the game gives them (anything with less than this is treated as an interior)
//interiors fade out the sky fog lighting, light shafts, rain and wet surfaces, and keep the game's own fog
//HIGHER VALUES: more areas count as interiors
//LOWER VALUES: more areas count as outdoors
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0.01, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Interiors
#define DYNAMIC_SKY_OUTDOOR_CONTEXT_LIGHT 0.25

//Debug: tints the image by how outdoors each view ray counts (green = outdoors, red = interior).

//[DEBUG] colors the image by what counts as outdoors (green = outdoors, red = interior)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: false
// [CONFIG CATEGORY]: Dynamic Sky | Interiors
// #define DEBUG_DYNAMIC_SKY_EXPOSURE

float GetSkyExposureFromContextIntensity(float contextLightIntensity)
{
    return saturate(contextLightIntensity / max(DYNAMIC_SKY_OUTDOOR_CONTEXT_LIGHT, 1.0e-3));
}

//[NO CONFIG]
//how "outdoors" a view ray is (expands at the call site, where the View constant buffer is declared).
#define GET_SKY_EXPOSURE(direction) GetSkyExposureFromContextIntensity(GetBlendedFogContextLightIntensity(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, View_FogContextLightContext, direction))

#if defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS) && defined(ENABLE_STORM_WET_SURFACES)
//[NO CONFIG]
//convenience for passes with the View constant buffer declared (expands at the call site). interiors stay dry.
#define GET_STORM_SURFACE_WETNESS(worldPositionCm, worldNormal) (GetStormSurfaceWetness(worldPositionCm, worldNormal, View_GameTime, SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection)) * GET_SKY_EXPOSURE(SafeNormalize((worldPositionCm) - View_WorldCameraOrigin)))
#else
//[NO CONFIG]
//storms or wet surfaces are off: nothing to evaluate in the lighting passes.
#define GET_STORM_SURFACE_WETNESS(worldPositionCm, worldNormal) 0.0
#endif

//coverage below 0.5 empties cells toward a clear sky, above 0.5 fills the remaining cells.
float ApplyCloudCoverageToPresence(float presence, float coverage)
{
    coverage = saturate(coverage);
    return coverage < 0.5 ? presence * (coverage * 2.0) : lerp(presence, 1.0, coverage * 2.0 - 1.0);
}

//coverage also shrinks (below 0.5) or swells (above 0.5) every cloud by shifting the condensation threshold.
float GetCloudCoverageCondensationOffset(float coverage)
{
    coverage = saturate(coverage);
    return coverage < 0.5 ? -(1.0 - coverage * 2.0) * 0.3 : (coverage * 2.0 - 1.0) * 0.6;
}

CloudWeatherFrame ComputeCloudWeatherFrame(float2 worldPositionKm, VolumetricCloudContext cloudContext)
{
    CloudWeatherFrame frame;
    float2 fieldPositionKm = worldPositionKm - GetCloudWindOffsetKm(cloudContext);

    //regional clustering decides how many cells are populated nearby.
    float2 regionPosition = fieldPositionKm / VOLUMETRIC_CLOUD_REGION_SIZE_KM;
    float region = CloudValueNoise2D(regionPosition) * 0.65 + CloudValueNoise2D(regionPosition * 2.31 + float2(19.7, 7.3)) * 0.35;

    //storms raise the local coverage toward the storm coverage.
    frame.storm = GetCloudStormFromField(fieldPositionKm);
    frame.coverage = max(saturate(VOLUMETRIC_CLOUD_COVERAGE), lerp(saturate(VOLUMETRIC_CLOUD_COVERAGE), saturate(VOLUMETRIC_CLOUD_STORM_CLOUD_COVERAGE), frame.storm));
    frame.presenceThreshold = ApplyCloudCoverageToPresence(saturate(VOLUMETRIC_CLOUD_SMALL_CELL_FILL + (region - 0.5) * 2.0 * VOLUMETRIC_CLOUD_REGION_VARIATION), frame.coverage);
    frame.largePresenceThreshold = 0.0;

#if defined(ENABLE_VOLUMETRIC_CLOUD_LARGE_LAYER)
    //large masses follow the regional clustering only half as strongly, so they stay occasional even where small clouds crowd.
    frame.largePresenceThreshold = ApplyCloudCoverageToPresence(saturate(VOLUMETRIC_CLOUD_LARGE_CELL_POPULATION + (region - 0.5) * VOLUMETRIC_CLOUD_REGION_VARIATION), frame.coverage);
#endif

    //warp the cell grid with low-frequency noise so footprints become irregular blobs instead of ellipses.
    float2 warpPosition = fieldPositionKm / VOLUMETRIC_CLOUD_SMALL_CELL_PITCH_KM * VOLUMETRIC_CLOUD_FOOTPRINT_WARP_SCALE;
    float2 footprintWarp = float2(
        CloudValueNoise2D(warpPosition + float2(5.2, 1.7)) * 0.6 + CloudValueNoise2D(warpPosition * 2.7 + float2(9.1, 3.3)) * 0.4,
        CloudValueNoise2D(warpPosition + float2(13.8, 7.4)) * 0.6 + CloudValueNoise2D(warpPosition * 2.7 + float2(2.6, 11.9)) * 0.4);
    frame.warpCells = (footprintWarp - 0.5) * (2.0 * VOLUMETRIC_CLOUD_FOOTPRINT_WARP);

    return frame;
}

//one dome of a cell: footprint minus the normalized height raised to 2.5 (steep sides, broad round top); below a
//lifted base the field drops quickly, leaving that part of the underside to the neighbouring domes.
//dominantDome tracks (footprint, height, base) of the dome with the largest field.
void EvaluateCloudDome(inout CloudWeatherSample weather, inout float3 dominantDome, float footprint, float heightAboveBaseKm, float domeHeightKm, float domeBaseKm, float cellRadiusKm)
{
    float heightAboveDomeBaseKm = heightAboveBaseKm - domeBaseKm;
    float normalizedHeight = max(heightAboveDomeBaseKm, 0.0) / domeHeightKm;
    float domeField = heightAboveDomeBaseKm >= 0.0 ? footprint - normalizedHeight * normalizedHeight * sqrt(normalizedHeight)
                                                   : footprint - 1.0 + heightAboveDomeBaseKm * 8.0;

    if (domeField > weather.field)
    {
        weather.field = domeField;
        weather.sizeKm = cellRadiusKm;
        dominantDome = float3(footprint, domeHeightKm, domeBaseKm);
    }

    weather.coverage = max(weather.coverage, footprint);
    weather.footprint = max(weather.footprint, footprint);
}

//accumulates one grid of cumulus cells into the weather sample. cellPosition is in this grid's cell units;
//pitchKm converts footprints to kilometers and riseScale keeps heights independent of the grid's horizontal scale.
void AccumulateCloudCellLayer(inout CloudWeatherSample weather, inout float3 dominantDome, float2 cellPosition, float presenceThreshold,
                              float pitchKm, float riseScale, float sizeMin, float sizeMax, float sizeBias, uint layerSeed,
                              float heightAboveBaseKm, bool includeLobes, float storm)
{
    if (presenceThreshold <= 0.0)
        return;

    float2 windAxis = GetCloudWindAxis();
    float2 crossAxis = float2(-windAxis.y, windAxis.x);
    int2 baseCell = (int2)floor(cellPosition);

    //cells farther than this cannot lift the field above the empty limit (central dome, skirt and farthest lobe).
    const float reachScale = max(max(1.0, VOLUMETRIC_CLOUD_SKIRT_REACH), VOLUMETRIC_CLOUD_LOBE_OFFSET_MAX + VOLUMETRIC_CLOUD_LOBE_SCALE_MAX) * sqrt(1.0 - VOLUMETRIC_CLOUD_EMPTY_FIELD);

    //skirt height in this grid's normalized units.
    float skirtHeight = heightAboveBaseKm / VOLUMETRIC_CLOUD_SKIRT_DEPTH_KM;

    [unroll]
    for (int cellY = -1; cellY <= 1; cellY++)
    {
        [unroll]
        for (int cellX = -1; cellX <= 1; cellX++)
        {
            int2 cell = baseCell + int2(cellX, cellY);
            uint cellHash = JenkinsHash(uint2(asuint(cell.x) ^ layerSeed, asuint(cell.y) ^ 0x5bd1e995u));
            float4 cellRandom = float4(cellHash & 0xFFu, (cellHash >> 8u) & 0xFFu, (cellHash >> 16u) & 0xFFu, cellHash >> 24u) * (1.0 / 255.0);

            if (cellRandom.x > presenceThreshold)
                continue;

            //modest center jitter keeps every dome inside the 3x3 neighbourhood evaluated here (no seams at cell borders).
            float2 cellCenter = float2(cell) + 0.5 + (cellRandom.yz - 0.5) * 0.3;
            float cellRadius = lerp(sizeMin, sizeMax, pow(cellRandom.w, sizeBias));
            float2 offset = cellPosition - cellCenter;
            float2 alignedOffset = float2(dot(offset, windAxis) / VOLUMETRIC_CLOUD_CELL_STRETCH, dot(offset, crossAxis));
            float cellReach = cellRadius * reachScale;

            if (dot(alignedOffset, alignedOffset) > cellReach * cellReach)
                continue;

            //larger cells grow taller relative to their footprint, with a random spread so neighbours differ.
            float aspectRandom = frac(cellRandom.x * 7.31 + cellRandom.y * 3.17 + cellRandom.w * 0.5);
            float cellAspect = lerp(VOLUMETRIC_CLOUD_CENTER_RISE_MIN, VOLUMETRIC_CLOUD_CENTER_RISE_MAX, saturate(aspectRandom * 0.6 + cellRandom.w * 0.4));
            //storm cells tower higher: both their height and the height limit rise with the storm strength.
            float heightLimitKm = VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM;
            float stormHeightScale = 1.0;
#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
            heightLimitKm = lerp(VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM, max(VOLUMETRIC_CLOUD_STORM_HEIGHT_LIMIT_KM, VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM), storm);
            stormHeightScale = lerp(1.0, VOLUMETRIC_CLOUD_STORM_HEIGHT_SCALE, storm);
#endif
            float cellHeightKm = min(min(cellRadius * pitchKm * riseScale * cellAspect * stormHeightScale, heightLimitKm), VOLUMETRIC_CLOUD_LAYER_DEPTH_KM);
            uint turretSeed = JenkinsHash(cellHash ^ 0x68bc21ebu);

            //wide, thin skirt under the whole cell.
            float skirtRadius = cellRadius * VOLUMETRIC_CLOUD_SKIRT_REACH;
            weather.skirtField = max(weather.skirtField, 1.0 - dot(alignedOffset, alignedOffset) / (skirtRadius * skirtRadius) - skirtHeight * skirtHeight);

            //the central dome, then lobes spread evenly around one random rotation (one sincos per cell) with jittered
            //angles; a single hash per lobe supplies its distance, size, rise and base lift.
            float cellRadiusKm = cellRadius * pitchKm;
            EvaluateCloudDome(weather, dominantDome, 1.0 - dot(alignedOffset, alignedOffset) / (cellRadius * cellRadius), heightAboveBaseKm, cellHeightKm, 0.0, cellRadiusKm);

            if (!includeLobes)
                continue;

            float2 lobeDirection;
            sincos((float)(turretSeed & 0xFFFFu) * (6.28318530718 / 65535.0), lobeDirection.y, lobeDirection.x);
            const float2 lobeRotation = float2(cos(6.28318530718 / VOLUMETRIC_CLOUD_LOBES), sin(6.28318530718 / VOLUMETRIC_CLOUD_LOBES));

            [unroll]
            for (int lobe = 1; lobe <= VOLUMETRIC_CLOUD_LOBES; lobe++)
            {
                uint lobeHash = JenkinsHash(turretSeed + (uint)lobe * 0x9e3779b9u);
                float4 lobeRandom = float4(lobeHash & 0xFFu, (lobeHash >> 8u) & 0xFFu, (lobeHash >> 16u) & 0xFFu, lobeHash >> 24u) * (1.0 / 255.0);
                float2 jitteredDirection = normalize(lobeDirection + float2(-lobeDirection.y, lobeDirection.x) * ((lobeRandom.w - 0.5) * 0.8));
                float2 lobePosition = alignedOffset - jitteredDirection * (lerp(VOLUMETRIC_CLOUD_LOBE_OFFSET_MIN, VOLUMETRIC_CLOUD_LOBE_OFFSET_MAX, lobeRandom.x) * cellRadius);
                float lobeRadius = cellRadius * lerp(VOLUMETRIC_CLOUD_LOBE_SCALE_MIN, VOLUMETRIC_CLOUD_LOBE_SCALE_MAX, lobeRandom.y);
                float lobeHeightKm = min(cellHeightKm * lerp(VOLUMETRIC_CLOUD_LOBE_HEIGHT_MIN, VOLUMETRIC_CLOUD_LOBE_HEIGHT_MAX, lobeRandom.z), VOLUMETRIC_CLOUD_LAYER_DEPTH_KM);
                float lobeBaseKm = frac(lobeRandom.w * 7.13 + lobeRandom.x * 3.7) * VOLUMETRIC_CLOUD_LOBE_BASE_LIFT_KM;

                EvaluateCloudDome(weather, dominantDome, 1.0 - dot(lobePosition, lobePosition) / (lobeRadius * lobeRadius), heightAboveBaseKm, lobeHeightKm, lobeBaseKm, cellRadiusKm);

                lobeDirection = float2(lobeDirection.x * lobeRotation.x - lobeDirection.y * lobeRotation.y,
                                       lobeDirection.x * lobeRotation.y + lobeDirection.y * lobeRotation.x);
            }
        }
    }
}

CloudWeatherSample SampleCloudWeather(float2 worldPositionKm, float heightAboveBaseKm, CloudWeatherFrame frame, bool includeLobes, VolumetricCloudContext cloudContext)
{
    CloudWeatherSample weather;
    weather.field = -1.0;
    weather.coverage = 0.0;
    weather.footprint = -1.0;
    weather.thicknessKm = 0.0;
    weather.skirtField = -1.0;
    weather.sizeKm = VOLUMETRIC_CLOUD_SMALL_CLOUD_SIZE_KM;
    float3 dominantDome = float3(0.0, 1.0, 0.0);

    //cells drift with the wind, so the field is evaluated in wind-relative coordinates.
    float2 fieldPositionKm = worldPositionKm - GetCloudWindOffsetKm(cloudContext);

    //scattered cumulus.
    AccumulateCloudCellLayer(weather, dominantDome, fieldPositionKm / VOLUMETRIC_CLOUD_SMALL_CELL_PITCH_KM + frame.warpCells, frame.presenceThreshold,
                             VOLUMETRIC_CLOUD_SMALL_CELL_PITCH_KM, 1.0, VOLUMETRIC_CLOUD_CELL_SIZE_MIN, VOLUMETRIC_CLOUD_SMALL_CELL_SIZE_MAX, VOLUMETRIC_CLOUD_SMALL_CELL_SIZE_BIAS,
                             0u, heightAboveBaseKm, includeLobes, frame.storm);

#if defined(ENABLE_VOLUMETRIC_CLOUD_LARGE_LAYER)
    //large cloud masses: the same cells on a coarser grid, wider and longer but no taller; the warp is shared in cell units.
    const float largePitchKm = VOLUMETRIC_CLOUD_SMALL_CELL_PITCH_KM * VOLUMETRIC_CLOUD_LARGE_CELL_PITCH_SCALE;
    AccumulateCloudCellLayer(weather, dominantDome, fieldPositionKm / largePitchKm + frame.warpCells, frame.largePresenceThreshold,
                             largePitchKm, 1.0 / VOLUMETRIC_CLOUD_LARGE_CELL_PITCH_SCALE, VOLUMETRIC_CLOUD_LARGE_CELL_SIZE_MIN, VOLUMETRIC_CLOUD_LARGE_CELL_SIZE_MAX, 1.0,
                             0x2f6b1c3du, heightAboveBaseKm, includeLobes, frame.storm);
#endif

    //the column thickness of the dominant dome, used only for height-dependent shading and the base profile.
    if (dominantDome.x > 0.0)
        weather.thicknessKm = dominantDome.z + dominantDome.y * pow(dominantDome.x, 0.4);

    return weather;
}

//|||||||||||||||||||||||||||||||||| DENSITY ||||||||||||||||||||||||||||||||||

struct CloudDensityInput
{
    float3 worldPositionKm;
    float heightAboveBaseKm;
    float heightFraction;      //0 at the base, 1 at this column's dome top
    float baseRamp;            //crisp flat base
    CloudWeatherSample weather;
    CloudWeatherFrame frame;
};

float2 GetCloudWeatherPositionKm(float3 worldPositionKm, float heightAboveBaseKm)
{
    //tops lean downwind: sample the weather where this height's air came from.
    return worldPositionKm.xy - GetCloudWindAxis() * (heightAboveBaseKm * VOLUMETRIC_CLOUD_WIND_SHEAR);
}

//cheap envelope: altitude and weather only; a field below the empty limit means every density tier is zero here.
//the frame carries the slowly varying weather inputs, which light marches reuse from their view sample.
CloudDensityInput EvaluateCloudEnvelopeWithFrame(float3 worldPositionKm, CloudWeatherFrame frame, bool includeLobes, VolumetricCloudContext cloudContext)
{
    CloudDensityInput densityInput;
    densityInput.worldPositionKm = worldPositionKm;
    densityInput.heightAboveBaseKm = CloudAltitudeKm(worldPositionKm, cloudContext) - (cloudContext.groundAltitudeKm + VOLUMETRIC_CLOUD_LAYER_BASE_KM);
    densityInput.heightFraction = 0.0;
    densityInput.baseRamp = 0.0;
    densityInput.weather.field = -1.0;
    densityInput.weather.coverage = 0.0;
    densityInput.weather.footprint = -1.0;
    densityInput.weather.thicknessKm = 0.0;
    densityInput.weather.skirtField = -1.0;
    densityInput.weather.sizeKm = VOLUMETRIC_CLOUD_SMALL_CLOUD_SIZE_KM;
    densityInput.frame = frame;

    if (densityInput.heightAboveBaseKm <= 0.0 || densityInput.heightAboveBaseKm >= VOLUMETRIC_CLOUD_LAYER_DEPTH_KM)
        return densityInput;

    densityInput.weather = SampleCloudWeather(GetCloudWeatherPositionKm(worldPositionKm, densityInput.heightAboveBaseKm), densityInput.heightAboveBaseKm, frame, includeLobes, cloudContext);

    if (max(densityInput.weather.field, densityInput.weather.skirtField) <= VOLUMETRIC_CLOUD_EMPTY_FIELD)
        return densityInput;

    densityInput.heightFraction = saturate(densityInput.heightAboveBaseKm / max(densityInput.weather.thicknessKm, 1.0e-3));
    densityInput.baseRamp = saturate(densityInput.heightAboveBaseKm / VOLUMETRIC_CLOUD_BASE_FADE_KM);

    return densityInput;
}

CloudDensityInput EvaluateCloudEnvelope(float3 worldPositionKm, bool includeLobes, VolumetricCloudContext cloudContext)
{
    float heightAboveBaseKm = CloudAltitudeKm(worldPositionKm, cloudContext) - (cloudContext.groundAltitudeKm + VOLUMETRIC_CLOUD_LAYER_BASE_KM);
    CloudWeatherFrame frame;
    frame.warpCells = float2(0.0, 0.0);
    frame.presenceThreshold = 0.0;
    frame.largePresenceThreshold = 0.0;
    frame.storm = 0.0;
    frame.coverage = saturate(VOLUMETRIC_CLOUD_COVERAGE);

    //outside the layer the envelope is empty anyway; skip the frame noise there.
    if (heightAboveBaseKm > 0.0 && heightAboveBaseKm < VOLUMETRIC_CLOUD_LAYER_DEPTH_KM)
        frame = ComputeCloudWeatherFrame(GetCloudWeatherPositionKm(worldPositionKm, heightAboveBaseKm), cloudContext);

    return EvaluateCloudEnvelopeWithFrame(worldPositionKm, frame, includeLobes, cloudContext);
}

CloudDensityInput EvaluateCloudEnvelope(float3 worldPositionKm, VolumetricCloudContext cloudContext)
{
    return EvaluateCloudEnvelope(worldPositionKm, true, cloudContext);
}

bool IsCloudEnvelopeEmpty(CloudDensityInput densityInput)
{
    return max(densityInput.weather.field, densityInput.weather.skirtField) <= VOLUMETRIC_CLOUD_EMPTY_FIELD;
}

float3 GetCloudNoisePositionKm(float3 worldPositionKm, VolumetricCloudContext cloudContext)
{
    float3 noisePositionKm = worldPositionKm;
    noisePositionKm.xy -= GetCloudWindOffsetKm(cloudContext);
    noisePositionKm.z -= VOLUMETRIC_CLOUD_UPDRAFT_KM_PER_SECOND * cloudContext.gameTimeSeconds;

    return noisePositionKm;
}

//rounds a Worley (1 - F1) value into a domed lobe (1 - F1^2), which reads as cauliflower rather than cones.
float4 CloudRoundLobes(float4 worley)
{
    float4 distance = 1.0 - worley;
    return 1.0 - distance * distance;
}

//average of the rounded wisp octave, used where wisps are not sampled, and the fbm mean used to center it.
//[NO CONFIG]
#define VOLUMETRIC_CLOUD_WISP_MEAN (0.7 * VOLUMETRIC_CLOUD_WISP_WEIGHT)
//[NO CONFIG]
#define VOLUMETRIC_CLOUD_NOISE_MEAN (0.47 + VOLUMETRIC_CLOUD_WISP_MEAN)

//fbm without the wisp octave: Perlin-Worley at the tile and at a third of it, plus a rounded Worley octave.
float SampleCloudBodyNoise(float3 worldPositionKm, VolumetricCloudContext cloudContext, Texture3D<float4> shapeNoise, SamplerState noiseSampler, float mipLevel)
{
    float3 noiseUV = GetCloudNoisePositionKm(worldPositionKm, cloudContext).xzy / VOLUMETRIC_CLOUD_NOISE_TILE_KM;
    float coarse = shapeNoise.SampleLevel(noiseSampler, noiseUV, mipLevel).r;
    float4 medium = shapeNoise.SampleLevel(noiseSampler, noiseUV * 3.0 + float3(0.37, 0.71, 0.13), max(mipLevel - 1.58, 0.0));

    return coarse * 0.5 + medium.r * 0.25 + CloudRoundLobes(medium).b * 0.125;
}

//the coarse octave alone, with the finer octaves replaced by their means (one fetch instead of two).
float SampleCloudCoarseBodyNoise(float3 worldPositionKm, VolumetricCloudContext cloudContext, Texture3D<float4> shapeNoise, SamplerState noiseSampler, float mipLevel)
{
    float3 noiseUV = GetCloudNoisePositionKm(worldPositionKm, cloudContext).xzy / VOLUMETRIC_CLOUD_NOISE_TILE_KM;
    return shapeNoise.SampleLevel(noiseSampler, noiseUV, mipLevel).r * 0.5 + (0.25 * 0.562 + 0.125 * 0.7);
}

//cell bias from a field: capped inside a footprint, falling off steeply outside it.
float GetCloudCellBias(float field)
{
    return VOLUMETRIC_CLOUD_CELL_INFLUENCE * (field > 0.0 ? min(field, VOLUMETRIC_CLOUD_CELL_COVERAGE_CAP) : field * VOLUMETRIC_CLOUD_CELL_FALLOFF);
}

//density from the fbm, the cell bias and the height threshold; returns extinction per kilometer.
float CloudDensityFromNoise(CloudDensityInput densityInput, float noise)
{
    float noiseDeviation = noise - VOLUMETRIC_CLOUD_NOISE_MEAN;
    float coverageOffset = GetCloudCoverageCondensationOffset(densityInput.frame.coverage);
    float heightInLayer = densityInput.heightAboveBaseKm / VOLUMETRIC_CLOUD_LAYER_DEPTH_KM;

    //main body: thinner and more eroded toward its base.
    float lowerFraction = saturate(densityInput.heightFraction / VOLUMETRIC_CLOUD_BASE_PROFILE_HEIGHT);
    float erosion = VOLUMETRIC_CLOUD_EROSION * lerp(VOLUMETRIC_CLOUD_BASE_EROSION_BOOST, 1.0, lowerFraction) *
                    lerp(VOLUMETRIC_CLOUD_SMALL_CLOUD_EROSION_BOOST, 1.0, saturate(densityInput.weather.sizeKm / VOLUMETRIC_CLOUD_SMALL_CLOUD_SIZE_KM));
    float bodyCondensation = noiseDeviation * erosion + GetCloudCellBias(densityInput.weather.field) + coverageOffset -
                             (VOLUMETRIC_CLOUD_THRESHOLD_BASE + VOLUMETRIC_CLOUD_THRESHOLD_TOP * heightInLayer);
    float bodyDensity = saturate(bodyCondensation) * lerp(VOLUMETRIC_CLOUD_BASE_DENSITY, 1.0, lowerFraction);

    //skirt: wide, thin and heavily eroded.
    float skirtCondensation = noiseDeviation * VOLUMETRIC_CLOUD_SKIRT_EROSION + GetCloudCellBias(densityInput.weather.skirtField) + coverageOffset - VOLUMETRIC_CLOUD_SKIRT_THRESHOLD;
    float skirtDensity = saturate(skirtCondensation) * VOLUMETRIC_CLOUD_SKIRT_OPACITY;

    float stormDensity = 1.0;

#if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    //rain clouds hold far more water: denser bodies give dark bases and deep shadows below.
    stormDensity = lerp(1.0, max(VOLUMETRIC_CLOUD_STORM_DENSITY, 1.0), densityInput.frame.storm);
#endif

    return max(bodyDensity, skirtDensity) * densityInput.baseRamp * VOLUMETRIC_CLOUD_DENSITY_PER_KM * stormDensity;
}

//density without wisps: used by the light march, where the finest octave barely changes the optical depth.
float SampleCloudShapeDensity(float3 worldPositionKm, CloudWeatherFrame frame, VolumetricCloudContext cloudContext, Texture3D<float4> shapeNoise, SamplerState noiseSampler, float mipLevel, bool coarseOnly)
{
    //far light samples skip the lobes: the long steps only need the cloud bodies, and the lobes are the costly part.
    CloudDensityInput densityInput = EvaluateCloudEnvelopeWithFrame(worldPositionKm, frame, !coarseOnly, cloudContext);

    if (IsCloudEnvelopeEmpty(densityInput))
        return 0.0;

    float bodyNoise = coarseOnly ? SampleCloudCoarseBodyNoise(worldPositionKm, cloudContext, shapeNoise, noiseSampler, mipLevel)
                                 : SampleCloudBodyNoise(worldPositionKm, cloudContext, shapeNoise, noiseSampler, mipLevel);
    float noise = bodyNoise + VOLUMETRIC_CLOUD_WISP_MEAN;

    return CloudDensityFromNoise(densityInput, noise);
}

//full view density from a previously evaluated envelope; returns extinction per kilometer.
float SampleCloudViewDensity(CloudDensityInput densityInput, VolumetricCloudContext cloudContext, Texture3D<float4> shapeNoise, Texture3D<float4> detailNoise, SamplerState noiseSampler, float shapeMip, float detailMip, float detailStrength)
{
    float noise = SampleCloudBodyNoise(densityInput.worldPositionKm, cloudContext, shapeNoise, noiseSampler, shapeMip);
    float wisps = VOLUMETRIC_CLOUD_WISP_MEAN;

    //the wisp octave spans [0, weight]; when both extremes give the same density (empty air, or a saturated core),
    //the wisp texture cannot change this sample and its fetch is skipped.
    float densityWithoutWisps = CloudDensityFromNoise(densityInput, noise);
    float densityWithFullWisps = CloudDensityFromNoise(densityInput, noise + VOLUMETRIC_CLOUD_WISP_WEIGHT);

    if (densityWithoutWisps == densityWithFullWisps)
        return densityWithoutWisps;

    if (detailStrength > 0.0)
    {
        //wisps drift a little faster than the body and rise, so the edges churn.
        float3 detailPositionKm = GetCloudNoisePositionKm(densityInput.worldPositionKm, cloudContext);
        detailPositionKm.xy -= GetCloudWindOffsetKm(cloudContext) * 0.5;
        detailPositionKm.z -= VOLUMETRIC_CLOUD_UPDRAFT_KM_PER_SECOND * cloudContext.gameTimeSeconds * 2.0;
        float detail = CloudRoundLobes(detailNoise.SampleLevel(noiseSampler, detailPositionKm.xzy / VOLUMETRIC_CLOUD_WISP_TILE_KM, detailMip)).r;
        wisps = lerp(wisps, detail * VOLUMETRIC_CLOUD_WISP_WEIGHT, detailStrength);
    }

    return CloudDensityFromNoise(densityInput, noise + wisps);
}

//texture-free density for shadow consumers; the mean noise value stands in for the fbm.
float SampleCloudShadowDensity(float3 worldPositionKm, VolumetricCloudContext cloudContext)
{
    //the lobes are most of the weather cost; without them shadows only follow each cloud's central dome.
#if defined(ENABLE_VOLUMETRIC_CLOUD_SHADOW_LOBES)
    CloudDensityInput densityInput = EvaluateCloudEnvelope(worldPositionKm, true, cloudContext);
#else
    CloudDensityInput densityInput = EvaluateCloudEnvelope(worldPositionKm, false, cloudContext);
#endif

    if (IsCloudEnvelopeEmpty(densityInput))
        return 0.0;

    return CloudDensityFromNoise(densityInput, VOLUMETRIC_CLOUD_NOISE_MEAN) * VOLUMETRIC_CLOUD_SHADOW_DENSITY_SCALE;
}

//|||||||||||||||||||||||||||||||||| LAYER INTERSECTION ||||||||||||||||||||||||||||||||||

bool IntersectCloudLayer(float3 rayOriginKm, float3 rayDirection, float maximumRayDistanceKm, out float entryDistanceKm, out float exitDistanceKm, VolumetricCloudContext cloudContext)
{
    entryDistanceKm = 0.0;
    exitDistanceKm = 0.0;

    float baseAltitudeKm;
    float topAltitudeKm;
    GetCloudLayerBoundsKm(baseAltitudeKm, topAltitudeKm, cloudContext);
    float traceLimitKm = max(maximumRayDistanceKm, 0.0);

    float cameraAltitudeKm = rayOriginKm.z;
    float curvatureCoefficient = dot(rayDirection.xy, rayDirection.xy) * (0.5 / cloudContext.planetRadiusKm);
    float baseDiscriminant = rayDirection.z * rayDirection.z - 4.0 * curvatureCoefficient * (cameraAltitudeKm - baseAltitudeKm);
    float topDiscriminant = rayDirection.z * rayDirection.z - 4.0 * curvatureCoefficient * (cameraAltitudeKm - topAltitudeKm);

    float baseRootNear = 1.0e20;
    float baseRootFar = -1.0e20;
    float topRootNear = 1.0e20;
    float topRootFar = -1.0e20;

    if (curvatureCoefficient > 1.0e-8 && baseDiscriminant >= 0.0)
    {
        float root = sqrt(baseDiscriminant);
        baseRootNear = (-rayDirection.z - root) / (2.0 * curvatureCoefficient);
        baseRootFar = (-rayDirection.z + root) / (2.0 * curvatureCoefficient);
    }

    if (curvatureCoefficient > 1.0e-8 && topDiscriminant >= 0.0)
    {
        float root = sqrt(topDiscriminant);
        topRootNear = (-rayDirection.z - root) / (2.0 * curvatureCoefficient);
        topRootFar = (-rayDirection.z + root) / (2.0 * curvatureCoefficient);
    }

    if (curvatureCoefficient <= 1.0e-8)
    {
        if (abs(rayDirection.z) < 1.0e-6)
            return false;

        baseRootNear = baseRootFar = (baseAltitudeKm - cameraAltitudeKm) / rayDirection.z;
        topRootNear = topRootFar = (topAltitudeKm - cameraAltitudeKm) / rayDirection.z;
    }

    float boundaries[6] = {
        0.0,
        clamp(baseRootNear, 0.0, traceLimitKm),
        clamp(baseRootFar, 0.0, traceLimitKm),
        clamp(topRootNear, 0.0, traceLimitKm),
        clamp(topRootFar, 0.0, traceLimitKm),
        traceLimitKm
    };

    [unroll]
    for (int sortPass = 0; sortPass < 6; ++sortPass)
    {
        [unroll]
        for (int sortIndex = 0; sortIndex < 5; ++sortIndex)
        {
            float lower = min(boundaries[sortIndex], boundaries[sortIndex + 1]);
            float upper = max(boundaries[sortIndex], boundaries[sortIndex + 1]);
            boundaries[sortIndex] = lower;
            boundaries[sortIndex + 1] = upper;
        }
    }

    [unroll]
    for (int intervalIndex = 0; intervalIndex < 5; ++intervalIndex)
    {
        float intervalStart = boundaries[intervalIndex];
        float intervalEnd = boundaries[intervalIndex + 1];
        float midpoint = 0.5 * (intervalStart + intervalEnd);
        float midpointAltitude = cameraAltitudeKm + rayDirection.z * midpoint + curvatureCoefficient * midpoint * midpoint;

        if (exitDistanceKm <= entryDistanceKm && intervalEnd > intervalStart + 1.0e-5 &&
            midpointAltitude >= baseAltitudeKm && midpointAltitude <= topAltitudeKm)
        {
            entryDistanceKm = intervalStart;
            exitDistanceKm = intervalEnd;
        }
    }

    return exitDistanceKm > entryDistanceKm;
}

//|||||||||||||||||||||||||||||||||| LIGHTING ||||||||||||||||||||||||||||||||||

float CloudBeerPowderLighting(float opticalDepth, float viewSunCosine)
{
    //kept for callers of the previous API; the volumetric march now applies powder from local density instead.
    return CloudBeerTransmittance(opticalDepth);
}

float CloudTwoLobePhaseScaled(float cosineTheta, float anisotropyScale)
{
    float forward = HenyeyGreenstein(VOLUMETRIC_CLOUD_PHASE_G_FORWARD * anisotropyScale, cosineTheta);
    float backward = HenyeyGreenstein(VOLUMETRIC_CLOUD_PHASE_G_BACKWARD * anisotropyScale, cosineTheta);
    return lerp(backward, forward, VOLUMETRIC_CLOUD_PHASE_FORWARD_BLEND);
}

float CloudTwoLobePhase(float cosineTheta)
{
    return CloudTwoLobePhaseScaled(cosineTheta, 1.0);
}

//single scattering with the full phase plus a diffusion-like multiple-scattering term. the diffuse part decays
//hyperbolically with optical depth (light keeps bouncing deeper into thick cloud) and is slightly reduced right at
//thin edges, where there is too little cloud to scatter back toward the viewer.
float CloudMultipleScattering(float sunOpticalDepth, float viewSunCosine)
{
    float singleScattering = CloudBeerTransmittance(sunOpticalDepth) * CloudTwoLobePhase(viewSunCosine);
    float diffusePhase = lerp(1.0 / MATH_PI_FOUR, HenyeyGreenstein(VOLUMETRIC_CLOUD_MS_PHASE_G, viewSunCosine), 0.5);
    float diffuseScattering = VOLUMETRIC_CLOUD_MS_STRENGTH * diffusePhase / (1.0 + VOLUMETRIC_CLOUD_MS_DIFFUSION * sunOpticalDepth);
    diffuseScattering *= 1.0 - exp(-sunOpticalDepth * 0.5 - 0.2);

    return singleScattering + diffuseScattering;
}

//optical depth toward the light through the cloud density; step lengths double so the march covers the whole cloud cheaply.
float SampleCloudLightOpticalDepth(float3 worldPositionKm, float3 lightDirection, float sampleJitter, float mipLevel, CloudWeatherFrame frame, VolumetricCloudContext cloudContext, Texture3D<float4> shapeNoise, SamplerState noiseSampler)
{
    float opticalDepth = 0.0;
    float traveledKm = 0.0;
    float stepKm = VOLUMETRIC_CLOUD_LIGHT_STEP_KM;

    [loop]
    for (int lightSample = 0; lightSample < VOLUMETRIC_CLOUD_LIGHT_STEPS; ++lightSample)
    {
        float3 samplePositionKm = worldPositionKm + lightDirection * (traveledKm + stepKm * sampleJitter);
        //the near samples resolve self-shadowing between lobes; the long far steps only need the coarse octave.
        opticalDepth += SampleCloudShapeDensity(samplePositionKm, frame, cloudContext, shapeNoise, noiseSampler, mipLevel + (float)lightSample * 0.5, lightSample >= 2) * stepKm;
        traveledKm += stepKm;
        stepKm *= 2.0;
    }

    return opticalDepth;
}

struct VolumetricCloudLighting
{
    float3 lightDirection;
    float3 lightColor;
    float3 skyAmbient;     //radiance scattered from the upper-hemisphere sky
    float3 groundAmbient;  //radiance scattered from sunlight reflected by the ground
};

VolumetricCloudLighting CreateVolumetricCloudLighting(float3 lightDirection, float3 lightColor, float3 skyRadiance)
{
    VolumetricCloudLighting lighting;
    lighting.lightDirection = lightDirection;
    lighting.lightColor = lightColor;

    //an isotropic medium lit by a uniform hemisphere scatters half of that radiance toward the viewer.
    lighting.skyAmbient = skyRadiance * (0.5 * VOLUMETRIC_CLOUD_SKYLIGHT_SCALE);

    //Lambertian ground under direct light: radiance = albedo * irradiance / pi, again seen over one hemisphere.
    lighting.groundAmbient = lightColor * (saturate(lightDirection.z) * VOLUMETRIC_CLOUD_GROUND_BOUNCE_ALBEDO * 0.5 / MATH_PI);

    return lighting;
}

//|||||||||||||||||||||||||||||||||| VIEW MARCH ||||||||||||||||||||||||||||||||||

float GetCloudNoiseMip(float distanceKm, float tileKm, float textureSize)
{
    float footprintKm = max(distanceKm * VOLUMETRIC_CLOUD_PIXEL_FOOTPRINT, 1.0e-4);
    return max(log2(footprintKm * textureSize / tileKm), 0.0);
}

//returns scene-linear scattered radiance in rgb and view transmittance in alpha.
float4 ComputeVolumetricClouds(
    float3 vector_cameraPositionKM,
    float3 vector_viewDirection,
    VolumetricCloudLighting lighting,
    float maximumRayDistanceKm,
    float4 blueNoiseJitter,
    int maximumSteps,
    VolumetricCloudContext cloudContext,
    Texture3D<float4> shapeNoise,
    Texture3D<float4> detailNoise,
    SamplerState noiseSampler)
{
    float4 scatteringAndTransmittance = float4(0.0f, 0.0f, 0.0f, 1.0f);
    float entryDistanceKm;
    float exitDistanceKm;

    if (!IntersectCloudLayer(vector_cameraPositionKM, vector_viewDirection, maximumRayDistanceKm, entryDistanceKm, exitDistanceKm, cloudContext))
        return scatteringAndTransmittance;

    float viewLightCosine = dot(vector_viewDirection, lighting.lightDirection);
    float horizonFadeLengthKm = max(VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM * VOLUMETRIC_CLOUD_HORIZON_FADE_FRACTION, 1.0e-3);
    float powderWeight = VOLUMETRIC_CLOUD_POWDER_DARKENING * saturate(0.5 - 0.5 * viewLightCosine);

    //map signed noise to [0, 1); the sample lands inside its step.
    float viewJitter = lerp(0.5, saturate(blueNoiseJitter.x * 0.5 + 0.5), saturate(VOLUMETRIC_CLOUD_VIEW_JITTER));
    float lightJitter = saturate(blueNoiseJitter.y * 0.5 + 0.5);

    //steps follow max(minimum, distance * footprint): constant near the camera, then geometric growth.
    //count the steps that curve needs for this interval and stretch it uniformly when it exceeds the budget.
    int stepsLeft = max(maximumSteps, 1);
    float footprintGrowth = max(VOLUMETRIC_CLOUD_VIEW_STEP_PER_KM, 1.0e-4);
    float geometricStartKm = max(entryDistanceKm, VOLUMETRIC_CLOUD_VIEW_MIN_STEP_KM / footprintGrowth);
    float linearStepCount = max(geometricStartKm - entryDistanceKm, 0.0) / VOLUMETRIC_CLOUD_VIEW_MIN_STEP_KM;
    float geometricStepCount = log(max(exitDistanceKm, geometricStartKm) / geometricStartKm) / log(1.0 + footprintGrowth);
    float stepScale = max(1.0, (linearStepCount + geometricStepCount) / (float)stepsLeft);

    float distanceKm = entryDistanceKm;
    float lastEmptyStrideKm = 0.0;
    int fineStepsLeft = 0;

    //thin samples barely contribute; they reuse the sun lighting of a nearby, fully lit sample instead of a new light march.
    float cachedSunScattering = 0.0;
    float cachedSunDistanceKm = -1.0e9;

    //start the light-march cadence at a random phase per pixel and frame: a fixed cadence restarts identically on every
    //ray, so the reuse steps line up across neighbouring rays as bands; a random phase turns them into fine noise that
    //the temporal pass averages away.
    int litSampleCount = (int)(frac(viewJitter * 7.31 + lightJitter * 3.17) * (float)VOLUMETRIC_CLOUD_LIGHT_MARCH_EVERY);


    [loop]
    for (int viewStep = 0; viewStep < maximumSteps && distanceKm < exitDistanceKm; ++viewStep, --stepsLeft)
    {
        //match the step to the pixel footprint; the remaining-interval guard only engages if the march falls behind.
        float remainingKm = exitDistanceKm - distanceKm;
        float stepKm = stepScale * max(VOLUMETRIC_CLOUD_VIEW_MIN_STEP_KM, distanceKm * footprintGrowth);
        stepKm = max(stepKm, remainingKm / (float)stepsLeft);
        stepKm = min(stepKm, remainingKm);

        float sampleDistanceKm = distanceKm + stepKm * viewJitter;
        float3 samplePositionKm = vector_cameraPositionKM + vector_viewDirection * sampleDistanceKm;

        CloudDensityInput densityInput = EvaluateCloudEnvelope(samplePositionKm, cloudContext);

        if (IsCloudEnvelopeEmpty(densityInput))
        {
            if (fineStepsLeft > 0)
            {
                //just left a cloud or just backed up into one: keep fine steps so no edge is skipped.
                fineStepsLeft--;
                lastEmptyStrideKm = 0.0;
                distanceKm += stepKm;
            }
            else
            {
                //empty air between cells: stride further, still bounded by the interval.
                lastEmptyStrideKm = min(stepKm * VOLUMETRIC_CLOUD_VIEW_EMPTY_STRIDE_SCALE, remainingKm);
                distanceKm += lastEmptyStrideKm;
            }

            continue;
        }

        if (lastEmptyStrideKm > 0.0)
        {
            //a long stride landed inside a cloud: back up and re-enter with fine steps so the entry point does not
            //snap to the stride grid (which shows as slicing bands along cloud edges).
            distanceKm = max(distanceKm - lastEmptyStrideKm, entryDistanceKm);
            lastEmptyStrideKm = 0.0;
            fineStepsLeft = (int)ceil(VOLUMETRIC_CLOUD_VIEW_EMPTY_STRIDE_SCALE) + 1;
            continue;
        }

        fineStepsLeft = 2;

        float shapeMip = GetCloudNoiseMip(sampleDistanceKm, VOLUMETRIC_CLOUD_NOISE_TILE_KM, 128.0);
        float detailMip = GetCloudNoiseMip(sampleDistanceKm, VOLUMETRIC_CLOUD_WISP_TILE_KM, 64.0);
        float detailStrength = saturate(1.0 - sampleDistanceKm / VOLUMETRIC_CLOUD_DETAIL_FADE_DISTANCE_KM);
        float density = SampleCloudViewDensity(densityInput, cloudContext, shapeNoise, detailNoise, noiseSampler, shapeMip, detailMip, detailStrength);
        density *= saturate((VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM - sampleDistanceKm) / horizonFadeLengthKm);

        if (density > 1.0e-3)
        {
            float stepOpticalDepth = density * stepKm;

            bool cacheNearby = abs(sampleDistanceKm - cachedSunDistanceKm) <= VOLUMETRIC_CLOUD_LIGHT_REUSE_DISTANCE_KM;
            bool marchDue = stepOpticalDepth > VOLUMETRIC_CLOUD_LIGHT_REUSE_OPTICAL_DEPTH && (litSampleCount % VOLUMETRIC_CLOUD_LIGHT_MARCH_EVERY) == 0;
            litSampleCount++;

            if (!cacheNearby || marchDue)
            {
                float lightOpticalDepth = SampleCloudLightOpticalDepth(samplePositionKm, lighting.lightDirection, lightJitter, shapeMip, densityInput.frame, cloudContext, shapeNoise, noiseSampler);
                cachedSunScattering = CloudMultipleScattering(lightOpticalDepth, viewLightCosine);
                cachedSunDistanceKm = sampleDistanceKm;
            }

            float sunScattering = cachedSunScattering;

            //powder: wisps and crevices gather less in-scattered light.
            float powder = 1.0 - exp(-density * VOLUMETRIC_CLOUD_POWDER_DEPTH_KM * 2.0);
            sunScattering *= lerp(1.0, powder, powderWeight);

            //sky light arrives through the cloud above, ground bounce through the cloud below.
            float3 skyAmbient = lighting.skyAmbient;
            float shadeCoverage = densityInput.weather.coverage;
            float shadeHeightFraction = densityInput.heightFraction;
            float groundBounceScale = 1.0;

        #if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
            //storm clouds are thick enough to starve their own undersides of sky light, and the ground below them sits
            //in their shadow, so its bounce light is dim too.
            float stormShading = lerp(1.0, max(VOLUMETRIC_CLOUD_STORM_BASE_SHADOWING, 1.0), densityInput.frame.storm);

            //storm density makes the thin rim around the domes solid. the rim has no footprint of its own, so it took the
            //full sky light and met the dark underside in a hard line; let the shading fade out across the rim instead.
            float stormCoverage = saturate((densityInput.weather.footprint + VOLUMETRIC_CLOUD_STORM_SHADE_REACH) / (1.0 + VOLUMETRIC_CLOUD_STORM_SHADE_REACH));
            float stormHeightFraction = saturate(densityInput.heightAboveBaseKm / max(densityInput.weather.thicknessKm, VOLUMETRIC_CLOUD_STORM_SHADE_THICKNESS_KM));
            shadeCoverage = lerp(shadeCoverage, stormCoverage * stormCoverage, densityInput.frame.storm) * stormShading;
            shadeHeightFraction = lerp(shadeHeightFraction, stormHeightFraction, densityInput.frame.storm);
            groundBounceScale = GetStormSkyLightScale(densityInput.frame.storm);

            //what still lights the rim from above came through cloud, so it is grey there instead of sky blue (same
            //luminance). the flanks and tops of the clouds keep the blue sky light.
            float stormRim = smoothstep(0.5, -0.1, densityInput.weather.footprint) * (1.0 - shadeHeightFraction) * densityInput.frame.storm;
            skyAmbient = lerp(skyAmbient, dot(skyAmbient, float3(0.2126, 0.7152, 0.0722)), stormRim);
        #endif

            float ambientOpticalDepth = VOLUMETRIC_CLOUD_AMBIENT_SHADOWING * shadeCoverage;
            float skyVisibility = exp(-ambientOpticalDepth * (1.0 - shadeHeightFraction));
            float groundVisibility = exp(-ambientOpticalDepth * shadeHeightFraction);
            float3 source = lighting.lightColor * sunScattering + skyAmbient * skyVisibility + lighting.groundAmbient * groundVisibility * groundBounceScale;

            //energy-conserving step integration with a single-scattering albedo of one.
            float stepTransmittance = CloudBeerTransmittance(stepOpticalDepth);
            scatteringAndTransmittance.rgb += scatteringAndTransmittance.a * source * (1.0 - stepTransmittance);
            scatteringAndTransmittance.a *= stepTransmittance;

            if (scatteringAndTransmittance.a < VOLUMETRIC_CLOUD_OPAQUE_CUTOFF)
            {
                scatteringAndTransmittance.a = 0.0;
                break;
            }
        }

        distanceKm += stepKm;
    }

    scatteringAndTransmittance.a = saturate(scatteringAndTransmittance.a);

    return scatteringAndTransmittance;
}

//|||||||||||||||||||||||||||||||||| SHADOWS ||||||||||||||||||||||||||||||||||

//use this cheaper density integration for a directional shadow pass; it does not evaluate view scattering or sample textures.
//the caller chooses its light-step budget, and zero jitter keeps the shadow lookup stable.
float SampleCloudSunTransmittance(float3 worldPositionKm, float3 lightDirection, int lightStepCount, float samplePhase, VolumetricCloudContext cloudContext)
{
    float entryDistanceKm;
    float exitDistanceKm;

    if (lightStepCount <= 0 || !IntersectCloudLayer(worldPositionKm, lightDirection, VOLUMETRIC_CLOUD_MAX_TRACE_DISTANCE_KM, entryDistanceKm, exitDistanceKm, cloudContext))
        return 1.0;

    //rising rays stop at the top of the band clouds can occupy: the same steps then sample the clouds far more densely
    //(stepping the full layer depth with few steps missed most clouds and left shadows far too weak).
    if (lightDirection.z > 1.0e-4)
    {
        float entryAltitudeKm = CloudAltitudeKm(worldPositionKm + lightDirection * entryDistanceKm, cloudContext);
        float shadowBandKm = min(VOLUMETRIC_CLOUD_LAYER_DEPTH_KM, VOLUMETRIC_CLOUD_CENTER_HEIGHT_LIMIT_KM + VOLUMETRIC_CLOUD_LOBE_BASE_LIFT_KM);

    #if defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
        //storm towers rise higher: widen the band only where the ray actually passes a storm (checked where it enters
        //the layer and where it would leave the tallest storm band).
        float3 stormEntryKm = worldPositionKm + lightDirection * entryDistanceKm;
        float3 stormExitKm = stormEntryKm + lightDirection * (VOLUMETRIC_CLOUD_SHADOW_BAND_KM / lightDirection.z);
        float bandStorm = max(GetCloudStorm(stormEntryKm.xy, cloudContext.gameTimeSeconds), GetCloudStorm(stormExitKm.xy, cloudContext.gameTimeSeconds));
        shadowBandKm = lerp(shadowBandKm, VOLUMETRIC_CLOUD_SHADOW_BAND_KM, bandStorm);
    #endif

        float bandTopKm = cloudContext.groundAltitudeKm + VOLUMETRIC_CLOUD_LAYER_BASE_KM + shadowBandKm;
        exitDistanceKm = min(exitDistanceKm, entryDistanceKm + max(bandTopKm - entryAltitudeKm, 0.0) / lightDirection.z);

        if (exitDistanceKm <= entryDistanceKm)
            return 1.0;
    }

    float stepLengthKm = (exitDistanceKm - entryDistanceKm) / (float)lightStepCount;
    float opticalDepth = 0.0;

    //the caller can stratify the light trace; its boundaries and nonnegative density integration stay unchanged.
    [loop]
    for (int lightStep = 0; lightStep < lightStepCount; lightStep++)
    {
        float distanceKm = entryDistanceKm + ((float)lightStep + saturate(samplePhase)) * stepLengthKm;
        float3 samplePositionKm = worldPositionKm + lightDirection * distanceKm;
        opticalDepth += SampleCloudShadowDensity(samplePositionKm, cloudContext) * stepLengthKm;
    }

    return CloudBeerTransmittance(opticalDepth);
}

//the original API keeps stable midpoint samples for directional lighting and other existing callers.
float SampleCloudSunTransmittance(float3 worldPositionKm, float3 lightDirection, int lightStepCount, VolumetricCloudContext cloudContext)
{
    return SampleCloudSunTransmittance(worldPositionKm, lightDirection, lightStepCount, 0.5, cloudContext);
}

//|||||||||||||||||||||||||||||||||| SKY AND NOISE LOOKUPS ||||||||||||||||||||||||||||||||||

//average radiance of the upper-hemisphere sky map: its last mip is the mean of the whole octahedral hemisphere.
float3 SampleVolumetricCloudSkyRadiance(Texture2D<float4> skyColorTexture, SamplerState skyColorSampler)
{
    uint skyWidth;
    uint skyHeight;
    uint skyMipCount;
    skyColorTexture.GetDimensions(0u, skyWidth, skyHeight, skyMipCount);

    return skyColorTexture.SampleLevel(skyColorSampler, float2(0.5, 0.5), skyMipCount - 1u).rgb;
}

//the 2D cloud layers keep their tuned ambient: the hemisphere average scaled by VOLUMETRIC_CLOUD_AMBIENT_STRENGTH.
float3 SampleVolumetricCloudSkylight(Texture2D<float4> skyColorTexture, SamplerState skyColorSampler)
{
    return SampleVolumetricCloudSkyRadiance(skyColorTexture, skyColorSampler) * VOLUMETRIC_CLOUD_AMBIENT_STRENGTH;
}

float4 SampleCloudBlueNoise(Texture3D<float4> noiseTexture, float2 pixelPosition, uint frameNumber, uint rayIndex, bool animateNoise)
{
    int2 rayOffset = int2(47, 113) * (int)rayIndex;
    int3 noiseCoordinate = int3(((int2)pixelPosition + rayOffset) & 127, ((int)rayIndex * 17) & 31);

    if (animateNoise)
    {
        uint temporalSeed = JenkinsHash(frameNumber);
        int2 temporalOffset = int2((int)(temporalSeed & 127u), (int)((temporalSeed >> 7u) & 127u));
        int frameSlice = (int)((temporalSeed >> 14u) & 63u);
        noiseCoordinate = int3(((int2)pixelPosition + rayOffset + temporalOffset) & 127, (frameSlice + (int)rayIndex * 17) & 31);
    }

    //retain the signed noise range used by the cloud and aerial-perspective marchers.
    return noiseTexture.Load(int4(noiseCoordinate, 0)).xyxy * 2.0 - 1.0;
}

//|||||||||||||||||||||||||||||||||| TEMPORAL UPSAMPLING ||||||||||||||||||||||||||||||||||
//the trace runs at 1/8 resolution and its history at 1/2: every trace pixel covers 4x4 history pixels and samples one
//of them per frame, so sixteen frames refresh every history pixel (a sixteenth of the pixels are traced per frame).
//the trace and history pass resolutions in their JSON must keep this 4:1 ratio.

//[NO CONFIG]
#define VOLUMETRIC_CLOUD_TRACE_SUBPIXELS 4

int2 GetVolumetricCloudSubpixel(uint frameNumber)
{
    //4x4 Bayer order: consecutive frames land far apart, so partial refreshes stay evenly spread.
    static const int2 subpixelOrder[16] =
    {
        int2(0, 0), int2(2, 2), int2(2, 0), int2(0, 2), int2(1, 1), int2(3, 3), int2(3, 1), int2(1, 3),
        int2(1, 0), int2(3, 2), int2(3, 0), int2(1, 2), int2(0, 1), int2(2, 3), int2(2, 1), int2(0, 3)
    };
    return subpixelOrder[frameNumber & 15u];
}

//offset of this frame's sample from a trace pixel center, in trace pixels.
float2 GetVolumetricCloudSubpixelOffset(uint frameNumber)
{
    return ((float2)GetVolumetricCloudSubpixel(frameNumber) + 0.5) / (float)VOLUMETRIC_CLOUD_TRACE_SUBPIXELS - 0.5;
}

#endif //LIBRARY_VOLUMETRIC_CLOUDS
