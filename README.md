# custom-shaders-RedAlert3

Custom shader source for Command & Conquer: Red Alert 3. This repository focuses on graphic improvements for the game’s DX9 renderer, using HLSL-based shaders and a cleaner source structure that is easier to read and edit than the decompiled prototypes this project originally started from.

> Note: this is not a fork of the official EA source drop. The project began before the Red Alert 3 shader source code was published, about 2023-2024, so the layout and implementation style are intentionally different.

Also, because most LLM coding tools is so bad at shader programming, especially the outdated DX9 convention, this whole codebase is almost completely hand-written by our contributors, and some key parts are copied from official source after they were released in 2025. 

## Highlights

- PBR-focused object and building shaders for Red Alert 3.
- Terrain shading improvements, including smoother shadow edges and more realistic point-light reflection.
- A 3ds Max preview workflow for checking results close to in-game output.
- Optional compatibility-oriented variants for original game textures and art style.
- Experimental effects such as stealth holographic rendering, underground structure visualization, and starry portal-style VFX.

![Preview](preview_images/SCANMASKDEMO1.gif)

## Project Status

EA has now open-sourced the Red Alert 3 shader sources as part of the SAGE engine releases, so there is no longer a need to reverse engineer the original shaders for reference. The official source drop is here:

https://github.com/electronicarts/CnC_Modding_Support/tree/main/Red%20Alert%203/Shaders

The early prototype for this project used DXDecompiler as a reference before that source drop was available:

https://github.com/lanyizi/DXDecompiler

If you compare this repo to the official shader drop, the layout is intentionally different. It was written earlier and kept in a form that is easier for modders to edit directly.

## Download

A compiled and packed game-ready patch is available here:

https://www.moddb.com/mods/psysonic-omega/addons

Updated: April 2025, version 3.1.

## Build

Use `FXFXH/compile_and_pack_big.py` for one-click shader compilation and `.big` packaging. The Red Alert 3 in-game compiler is too old for this workflow, so Python 3 and the legacy Microsoft DirectX SDK version of `fxc.exe` are required.

Recommended workflow:

1. Place `fxc.exe` in `FXFXH/` alongside the `.fx` and `.fxh` files.
2. Edit `TARGET_FX_LIST` at the top of `FXFXH/compile_and_pack_big.py` if you want to customize which `.fx` shaders are built.
3. Double-click `FXFXH/compile_and_pack_big.py`, or run it from a terminal:

```bat
python FXFXH/compile_and_pack_big.py
```

(Pass `-y --no-pause` to skip interactive prompts and run non-interactively.)

What the script does automatically:

- Scans `FXFXH/` for the targets in `TARGET_FX_LIST` and compiles them via `fxc.exe` into `FXFXH/FXO/<name>.fxo`.
- Packs all `.fxo` and `.scrapeo` files in `FXFXH/FXO/` into `FXFXH/FXO/shadermod_<YYMMDD>.big` (mapped under `shaders\compiled\`).
- Optionally copies the generated `.big` archive to `Documents\Red Alert 3\Mods\shadermod`.

For the 3ds Max workflow, uncompiled source files are required (3ds Max 2023 with the exporter plugin in the `TOOLS` folder is recommended).

## Main Shader System

The main project here is the PBR shader set, intended to replace the game’s Object and Building shaders after compilation.

The framework was rewritten in 2025 to use more efficient functions and more precise constant-register assignment. The reusable shader headers live in the `FXFXH` folder.

### Parameters

The preview and runtime shaders expose or derive the following material controls:

- diffuse color
- ambient occlusion
- insulator reflectivity
- Fresnel F0
- roughness
- metalness
- metal reflection spectrum color
- team color
- emissive color
- emissive blink frequency
- shadow-map smoothing and anti-aliasing radius
- transparency controls

These values can be driven by textures, constants, or hardcoded logic depending on the shader variant.

## Feature Notes

### Final Forward-Rendering Update, DECEMBER 2026

>  This is the last forward-rendering version of this shader suite. Future development will move to a **Deferred Rendering** pipeline.

What is included in this update:

- **Simplified Lighting & Hook Architecture:** `FXFXH/PBRobj.fxh` now unifies a streamlined main PBR lighting pass and trilinear PCF shadows, delegate per-variant effects (damage, frozen, buildup, lightmaps, tread scrolling, etc.) to small outer `.fx` files through zero-overhead compile-time hooks (`CUSTOM_VS_UV_HOOK`, `CUSTOM_PS_MATERIAL_HOOK`, `CUSTOM_PS_M_HOOK`, `CUSTOM_STYLE_CONST_HOOK`, `CUSTOM_SHADOW_ALPHA_HOOK`). `TERRAIN.FX` and the standalone `objectsterrain.fx` are also aligned to the same stylized terrain shading model.
- **Per-Shader Tunable Style Constants:** Each `.fx` variant overrides its own style constants inside `ModifyStyleConstPS` (folded as compile-time constants with zero runtime cost), while `FXFXH/objectsPBR.fx` exposes them as editable material parameters for live tweaking.
- **Batch Compile & `.big` Packaging Script:** Added `FXFXH/compile_and_pack_big.py` to batch-compile the target `.fx` list with `fxc.exe` into `FXFXH/FXO/`, pack all `.fxo  .scrapeo` files into a BIG4 archive (`shadermod_<YYMMDD>.big`), and optionally copy it to `Documents\Red Alert 3\Mods\shadermod`.

#### How to Tune the Style Constants

![Style constants hook](preview_images/styleconstant.png)

Because the inline source comments are written in Chinese, here is a quick English reference for the 8 constants inside `ModifyStyleConstPS` (edit them directly in each `.fx` file and recompile, or tweak them live in `FXFXH/objectsPBR.fx`):

| Constant | Purpose |
| :--- | :--- |
| `minRoughness` | Minimum perceptual roughness when `spm.r = 1` (prevents division by zero and sets the sharpest specular/reflection). |
| `kDiffuse` | Direct light (sun + point lights) diffuse multiplier. |
| `kSpecular` | Direct light specular intensity multiplier. |
| `kAmbient` | Ambient diffuse fill multiplier. |
| `kSkybox` | Environment / skybox specular reflection multiplier. |
| `kExtraHC` | Extra self-illumination boost on faction-color areas (`spm.b`). |
| `kFresnel` | Fresnel `F0` compensation for dielectrics; can also be increased as pseudo-metalness compensation for vanilla textures without a metalness map. |
| `emissiveMultiplier` | Global emissive strength multiplier using `spm.a`. A negative value automatically inverts the mask to `1 - spm.a`. |

### Unlimited Deferred Light Volume, 2026

Screen-space derivative normal in volume mesh detection. This is a temporary solution for implementing unlimited amount of point lights, and avoid tearing caused by the original 8-per-object limits. It will be repleced by real deferred rendering pipeline in the future.

### Depth Buffer Carving, 2026

Now the FXcutDepthBuffer.fx shader actually make a hole on the depth buffer ground layer with double pass stencil checking. All VFX and other models will show correctly under it. 

### Terrain Update, March 2025

The terrain pass now fixes blocky shadow edges and awkward ground displacement. Shadow filtering uses 2x2 PCF plus dithering to soften the edge.

![Terrain demo](preview_images/terraindemo.webp)

It also supports more realistic point-light reflection.

### 3ds Max Preview, October 2024

This version adds a more complete preview pipeline so you can inspect near in-game results directly in 3ds Max. It was originally built for the 日冕 dev team.

![Point light preview](preview_images/pointlightpreview.gif)

### January 2025 Rewrite

The complete framework was rewritten with more efficient helper functions and more precise constant register assignment. No more decompiled snippets are used.

The stealth support automatically switches rendering into a semi-transparent holographic look with edge-color enhancement when opacity is below 100%.

That behavior is fully automatic, so you do not need to script a separate stealth toggle into your mod.

(Abandoned!) The underground-structure shader makes missile silos and mine pits readable without visibly breaking the terrain surface. It uses optical illusion rather than modifying the depth buffer directly, while keeping lighting, shadowing, and reflections consistent with an underground object.

![Underground demo](preview_images/underground1.gif)

![Underground lighting](preview_images/undergroundlight.gif)

The same source file can be compiled into multiple shader variants using conditional macros, similar to C++ preprocessing.

![Macro-based variants](preview_images/macro.png)

## Compatibility Variants

A special compatibility variant exists for original Red Alert 3 textures and art style. It keeps the BRDF-based lighting model while reconstructing some values through hardcoded functions and the game’s original textures.

This is the less accurate but more stylized PBR tuning, so it is the variant to use when you want the original art style to survive without texture edits.

![Compatibility demo](preview_images/20240517113152.png)

As reflectivity increases, diffuse lighting decreases according to energy conservation. Fresnel becomes more visible at grazing angles and fades when the material is treated as metallic.

If you are editing the 3ds Max preview and want to add or remove an in-game feature, use the conditional shader logic carefully:

![Conditional preview logic](preview_images/conditional.png)

## Lighting Model

The older game shading path handled nearby point lights in a very simplified way. This project implements a BRDF-style response for point lights, which was originally designed for directional sunlight but works well for localized lights with the correct decay multiplier.

![Single point light](preview_images/single%20point%20light%2001.png)

![Single point light 2](preview_images/single%20point%20lights%2002.png)

![Multiple point lights 1](preview_images/multi%20point%20lights%2002.png)

![Multiple point lights 2](preview_images/multi%20point%20lights%2003.png)

Up to 8 nearby point lights can be received by a single draw call per object per frame.

Specular handling uses a reflection-vector approach instead of computing a half-way vector for every light source. The shader compares the reflection vector, derived from the view vector, against the light directions. This reduces cost as light count increases and avoids some edge cases around vector normalization.

In practice this also avoids the half-way-vector divide-by-zero and flip cases that can show up when light and view directions get awkward.

![Helper functions](preview_images/helperfunctions.png)

The Fresnel result is intentionally stylized and less physically strict than Schlick approximation, because the art direction was preferred over exact realism.

The older screenshots and notes below are kept as archive because the same ideas are still used in the current version.

![Fresnel](preview_images/fresnel.png)

## Side Project: Starry Effect

I also explored a screen-space effect based on the pixel-shader input semantic for position. By using screen-space coordinates as a texture lookup source, the shader creates a portal-to-cosmos look inspired by a blade-style visual effect.

https://learn.microsoft.com/en-us/windows/win32/direct3dhlsl/dx-graphics-hlsl-semantics#direct3d-9-vpos-and-direct3d-10-sv_position

This shader has one variant for objects and another for laser meshes, and both are named `starry` in this repository.

![Starry effect](preview_images/starry%2001.png)

![Starry laser 1](preview_images/starry%20laser%2001.png)

![Starry laser 2](preview_images/starry%20laser%2002.png)

Remember to register the starry-sky texture in SCRAPEO so it uses the standard annotation string address.

## Archived Notes

`ObjectWorkflow_Compatile.fx` is a compatibility-focused variant tuned to match the original Red Alert 3 textures and art style while still keeping the BRDF system. No texture edits are required to use it.

![Original vs new shader](preview_images/old%20verson%20demo.png)

Left: original game shader. Right: new shader. The shadow edge is also smoothed and anti-aliased.

![PCF shadow comparison](preview_images/pcfshadow.png)

The shader does not require a skybox texture; it can simulate skybox response using the reflection vector and current roughness.

## Repository Layout

- `FXFXH/` contains the main shader sources, shared headers, and batch compile helper.
- `FXFXH/FXO/` contains compiled shader outputs.
- `preview_images/` contains screenshots and animated previews referenced in this README.
- `TOOLS/` contains helper tools, exporter resources, and shader-related utilities.
- `VFX/` contains experimental VFX shaders and related assets.

## Credits

- Electronic Arts for the original Red Alert 3 shader source release.
- The DXDecompiler project for early reference during prototyping.
- The Red Alert 3 modding community for testing, feedback, and workflow ideas.
