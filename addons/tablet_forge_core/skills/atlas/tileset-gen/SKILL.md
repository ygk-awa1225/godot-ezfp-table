---
name: tileset-gen
description: Create 2D game tiles that disappear in repetition - seamless single tiles, terrain transition sets, autotile sets, and platformer tiles - using any available image generation model, tool, or skill, with mandatory tiled-composite verification. Use when an agent needs tileable textures, terrain tilesets, transitions between materials, or platform tiles.
---

# Tileset Generation

## Role

Asset workflow for 2D tiles. A tile's job is invisibility in repetition: judge every output by "will the player notice the grid?" This skill owns the tile spec, prompting, set layout semantics, slicing, and tiling verification. It is generation-agnostic - use whatever image generation and local raster tools are available and best suited. Apply the `asset-core` discipline throughout. Use its `raster_qa.py` helper for transparent-piece alpha, padding, contact, and grid-slicing checks; it uses Pillow or ImageMagick.

## Tile Spec

- `name` and `output_dir`: for example `grass-dirt` into `assets/tiles/`.
- `material(s)`: the surface(s), with wear/variation notes.
- `view`: top-down (RPG/strategy) or side-view (platformer) - this changes everything about lighting and gravity cues.
- `tile_size`: final in-game size (16/32/64/128 px). Generate large (512+ px per tile), downscale at the end (`Image.NEAREST` for pixel art, `Image.LANCZOS` otherwise).
- `set_type`: single seamless fill / transition set / autotile set / platformer caps and platforms.
- `style` and palette: must match sibling assets.

## Seamless Single Tiles

- Prompt for uniform stochastic texture: even density, even non-directional lighting, no shadows with a direction, and state that the pattern continues off every edge. Use the tool's native seamless/tiling mode if it has one.
- The repetition killer is any distinctive motif - one recognizable flower, crack, or rock repeats forever across the map. Prompt for anonymous texture; verify by hunting for anything you could point at twice.
- Mandatory check: use an available local raster compositor to repeat the exact tile at least 4x4, then inspect the real composite. Do not skip this check because a preferred library is unavailable.

  Inspect for: (a) seam lines at the joins, (b) any motif spottable in multiple quadrants, (c) large-scale tone gradients that checkerboard when repeated. Any of the three fails the tile. If seams persist across a retry, offset-and-inpaint with the tool's editing mode if it has one, or fall back to a local edge-blend (softens texture - last resort).
- Make 2-3 anonymous variants of important fill tiles; scattering variants breaks up repetition better than any single perfect tile.

## Transition Sets (grass-to-dirt and friends)

- Prompt the whole set as one continuous painted image that happens to be sliceable - never as "tiles", "cells", or "grid", which invites divider lines and gapped sticker-tiles. Content must flow across cell boundaries edge-to-edge.
- Standard 3x3 layout: center cell = pure inner material; the four edge cells = straight transitions facing outward; the four corner cells = outer corners. Enumerate each cell's content and facing in the prompt, top-left to bottom-right.
- Verify directionality per cell after slicing (top-center's grass sits along its top edge, and so on), and verify the outer ring's outer edges tile seamlessly against the pure outer-material fill tile.
- Slice with `asset-core`'s `raster_qa.py sheet` command so equal cells and image divisibility are checked deterministically.
- Full autotile coverage when the engine needs it: a 16-tile set covers 4-bit edge adjacency, a 47-tile blob set covers edges plus corners. Build these from the 3x3 vocabulary (fills, straight edges, outer corners, inner corners) rather than prompting 47 cells at once - generate the minimal unique pieces and assemble/rotate locally.

## Rotation Economy

If lighting is truly neutral (pure top-down, no directional shading), one straight edge and one outer corner rotate in-engine into all four orientations - so spend the budget on center-fill variants instead of hand-painting redundant rotations.

- Caveat: rotation only works when nothing encodes direction - no directional light, no gravity cues (hanging grass, drips), no text or emblems. Side-view platformer tiles almost always encode both gravity and light, so paint all orientations individually.
- If the caller fixed the grid ("3x3 with all 8 transitions"), deliver exactly that and mention rotation economy in notes rather than changing the deliverable.
- State in the delivery notes which tiles are rotation-safe.

## Platformer Tiles

- Side-view sets need: surface caps (grass/snow top edge), generic fill, left/right ledge ends, and single-column/floating variants. Consistent light direction across the whole set (usually top-left) - state it explicitly in every prompt.
- Variable-width ground must be assembled from a left cap, repeatable middle, and right cap; variable-height blocks also need stretch-safe fill/corners. Never non-uniformly stretch one painted slab to every platform size.
- Build previews at short, medium, and very wide dimensions using the real three-slice or nine-slice assembly. Reject stretched ornaments, changing top-lip thickness, exposed joins, or collisions between the caps.
- Keep the visible walkable top lip at one documented Y coordinate across every piece. Decorative overhang may extend below it but must not move the apparent landing surface.
- Platforms and props that sit over background layers need transparency: native transparent output if the tool supports it, otherwise a background-removal technique such as the `greenscreen` skill's chroma-key workflow, if available. No baked cast shadows - engines composite shadows separately.

## QA and Output

- Beyond the 4x4 repeat check, assemble a small mock map using actual final-size tiles, stretch-safe platforms, variants, and transitions. Inspect it over a representative game background; the grid and assembly boundaries should be invisible.
- Downscale to `tile_size` last, then re-check seams at final resolution (downscaling can reintroduce single-pixel edge drift).
- Save as `<output_dir>/<name>-<role>.png` (`-fill-a`, `-edge-n`, `-corner-ne`, `-inner-sw`, `-cap`, ...). Report the manifest: each tile's role and facing, rotation-safety, tile size, and the composite-check results.
