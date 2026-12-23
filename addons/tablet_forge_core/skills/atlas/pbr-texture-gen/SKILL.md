---
name: pbr-texture-gen
description: Create production PBR texture sets (base color, normal, roughness, metallic, AO, height, emissive) as seamless tileable materials or per-asset maps, using any available image generation model, tool, or skill plus local map derivation. Use when an agent needs game-ready material textures with correct color spaces, verified tiling, and glTF-style ORM packing.
---

# PBR Texture Generation

## Role

High-level asset workflow for producing physically-based texture sets that hold up under real-time lighting. This skill owns the material spec, prompting, map derivation, tiling verification, packing, and QA. It is generation-agnostic: use whatever image generation model, tool, or skill is available and best suited — if a tool with a dedicated PBR/material mode is available it will produce more coherent map sets than deriving maps locally, so prefer it; otherwise generate the base color and derive the rest with the bundled script.

Python 3 with Pillow and NumPy is required when running `scripts/pbr_maps.py` commands (derivation, packing, seam checks, previews). The helper reports a direct dependency error if either module is unavailable.

## Map Set and Color Spaces

Getting color spaces wrong is the most common cause of washed-out or plastic-looking assets. The set, with required color space and naming:

| Map | Suffix | Color space | Rules |
| --- | --- | --- | --- |
| Base color | `_basecolor` | sRGB | No baked lighting, shadows, or AO. Non-metal luminance stays roughly within 30-240 sRGB; metal areas carry the metal's reflectance color. |
| Normal | `_normal` | linear | Tangent-space, OpenGL Y+ convention (green channel = up), which glTF and three.js use. Mostly-blue image. |
| ORM | `_orm` | linear | Packed: R = ambient occlusion, G = roughness, B = metallic (glTF convention). |
| Height | `_height` | linear | Optional; for parallax or displacement. |
| Emissive | `_emissive` | sRGB | Optional; black where not emitting. |

Physical rules that sell realism: roughness needs variation (smudges, wear on edges, dust in cavities — a flat roughness value reads as CG plastic); metallic is binary 0 or 1 with transitions only at material boundaries; AO contains only occlusion, never directional shadow.

## Material Spec

Collect one spec per material:

- `name` and `output_dir`: for example `wet-cobblestone` into `assets/textures/`.
- `description`: the physical material, including wear state and era (weathering is what separates AAA from clean CG).
- `mapping`: `tileable` (repeating surface) or `unique` (baked to one asset's UVs — generate onto the asset's UV layout or a projection of it).
- `resolution`: dimensions chosen from target screen size, texel density, memory budget, and compression pipeline. Use square power-of-two maps only when the target workflow requires them.
- `tile_scale`: physical size one tile covers, for example `2m`; keeps texel density consistent across materials.

## Workflow

1. **Base color.** Prompt template for tileables:

   ```text
   Seamless tileable texture, perfectly flat top-down orthographic view
   Material: <description, wear state, color notes>
   Coverage: uniform pattern scale across the frame, edges wrap seamlessly, covers <tile_scale> of real surface
   Lighting: completely even diffuse light, no shadows, no highlights, no vignette, no depth of field
   Avoid: text, watermark, visible repetition, perspective, objects casting shadows
   ```

   If the tool has a native seamless/tiling mode, enable it instead of relying on the prompt alone.
2. **Verify tiling** (tileables only): `python scripts/pbr_maps.py seamcheck <basecolor.png>`. The helper compares each wrap edge with variation along the same axis. Also render the tiled composite in step 5; a numeric seam pass does not detect repetition beacons. If it fails, retry in order: regenerate with stronger seamless wording or the tool's tiling mode; if the tool supports editing, offset the image by half in both axes and inpaint the visible cross; as a last resort `pbr_maps.py maketile` mirror-blends the edges (softens the look — do not use it on hard geometric patterns).
3. **Complete the map set.** If the generation tool produced a coherent full PBR set, use it (confirm the normal map is OpenGL Y+; if the green channel is inverted — DirectX style — flip it with `pbr_maps.py flipnormal`). Otherwise derive locally:

   ```bash
   python scripts/pbr_maps.py height  <basecolor.png> <name>_height.png
   python scripts/pbr_maps.py normal  <name>_height.png <name>_normal.png --strength 2.0
   python scripts/pbr_maps.py rough   <basecolor.png> <name>_rough.png --base 0.7 --range 0.35
   python scripts/pbr_maps.py ao      <name>_height.png <name>_ao.png
   ```

   Derived maps are a starting point: base-color brightness is not a physical measurement of height, roughness, or occlusion. Tune `--strength` against a lit material preview and pick roughness from the physical material, not the default.
4. **Pack ORM**: `python scripts/pbr_maps.py orm --ao <ao> --rough <rough> --metal <metal-or-constant> <name>_orm.png`. Metallic is usually the constant `0.0`; pass a mask only for mixed-material surfaces.
5. **QA** before reporting success:
   - `pbr_maps.py preview <basecolor.png> tiled.png` renders a 2x2 tile grid: no visible seams or obvious repetition beacons (one distinctive pebble repeated four times ruins immersion — regenerate with a more uniform pattern if so).
   - Run map-specific statistics:

     ```bash
     python scripts/pbr_maps.py stats <normal.png> --kind normal
     python scripts/pbr_maps.py stats <roughness.png> --kind roughness
     python scripts/pbr_maps.py stats <orm.png> --kind orm
     ```

     Check normal-vector length, roughness variation, and the reported metallic near-0/1 fraction. Statistics cannot determine whether a normal map is OpenGL Y+ or DirectX Y-; verify convention with a known slope or a lit render, then use `flipnormal` only when needed.
   - Best QA is a lit render: apply the set to a sphere and a plane under image-based lighting (see `threejs-pipeline`) and check the material reads as its real-world counterpart at glancing and direct angles.
6. Iterate with one targeted change per retry — regenerate a single map or re-tune one derivation parameter, keeping the rest of the set fixed.

## Output Handling

- Save maps as `<output_dir>/<name><suffix>.png` at the spec resolution. The helper creates parent directories, refuses to overwrite an existing file, and writes atomically; use `--force` only with explicit permission to replace that exact output. Keep intermediate maps (raw height, unpacked AO) only if the caller wants them.
- Report saved paths, resolution, tile scale, which maps were generated vs derived, and the seam-check result. Engine-side compression (KTX2) happens in `threejs-pipeline`, not here.
