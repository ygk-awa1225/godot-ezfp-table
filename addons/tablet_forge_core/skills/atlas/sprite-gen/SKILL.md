---
name: sprite-gen
description: Create game-ready independent still sprites - characters, creatures, props, pickups, static effects, and action poses - as transparent PNG cutouts with consistent style and exact output paths. Use when each requested image stands alone, including approved base poses for later animation; use animation2d-gen for temporally ordered frames or animation-sheet operations.
---

# Sprite Generation

## Role

High-level asset workflow for producing independent still sprites with transparent backgrounds. This skill owns the sprite spec, prompting, style consistency, and QA. It is generation-agnostic: use whatever image generation model, tool, or skill is available and best suited to the scenario, and decide per situation how to achieve transparency with it.

Apply the `asset-core` discipline throughout. For UI and inventory icons use `ui-icon-gen`; for a recurring character or object across many images use `character-consistency`; for temporally ordered frames or animation-sheet operations use `animation2d-gen`.

Use `asset-core`'s bundled `scripts/raster_qa.py` for deterministic alpha and padding checks. It uses Pillow when available and ImageMagick otherwise.

## Sprite Spec

Collect one spec per sprite before generating:

- `name`: stable slug used in the filename, for example `potion-health`.
- `output_path`: exact final path, for example `assets/sprites/potion-health.png`.
- `subject`: what the sprite depicts.
- `style`: pixel art, painted, cel-shaded, 3D render, flat vector-look, etc.
- `view`: front, side, three-quarter, top-down, isometric.
- `target_size`: final pixel size in the game, for example `128x128`.
- `anchor`: the engine registration point (feet, center, hand, effect origin).

One prompt and one generation call per sprite. Never batch unrelated sprites into a single prompt.

## Workflow

1. Generate large at the closest supported aspect ratio to the target canvas. Square canvases suit square character cells; wide effects and tall props should not be forced square. If the tool exposes quality settings, use a draft setting for iterations and a higher setting for finals.
2. Get transparency:
   - If the generator can output a transparent background natively, use that first.
   - Validate real transparency, edge clearance, and detached fragments:

     ```bash
     # Run from the asset-core skill directory.
     python3 scripts/raster_qa.py inspect <src.png> \
       --require-transparent --padding 4 --strict --json <sprite-qa.json>
     ```

   - If the generator cannot produce transparency, or the background came back opaque, remove the background locally with a technique suited to the image — for example a chroma-key workflow such as the `greenscreen` skill, if available.
   - Use the same transparency path for every sprite in a set.
3. Prompt each sprite with a compact spec:

   ```text
   Asset type: game sprite, <character / creature / prop / pickup / static effect>
   Primary subject: <subject>
   Style/medium: <style>
   Composition: centered single subject, <view> view, clear silhouette, generous padding on all sides, nothing cropped by the frame
   Lighting/color: <notes>
   Constraints: exactly one subject; no background scene; no ground plane; no cast or contact shadow; no border or frame
   Avoid: watermark, signature, text, extra objects
   ```

4. Style consistency across a set: generate one anchor sprite first, get it approved if the caller is iterating, then reuse it for every other sprite. If the tool supports reference images, pass the anchor and add a line such as `Match the rendering style, palette, outline weight, and lighting of image 1.` Otherwise restate the anchor's palette, outline weight, and lighting explicitly in each prompt.
5. Downscale locally, preserving aspect ratio and fitting the result inside the exact `target_size` canvas with transparent padding. Never stretch the source independently in X and Y. Keep a shared scale across a set instead of normalizing each subject to fill its canvas. Use nearest-neighbor only for already grid-coherent pixel art; otherwise use a high-quality downsampler.
6. QA each sprite before reporting success:
   - Single centered subject with a readable silhouette, nothing touching or cropped by the frame.
   - Fully transparent background, no fringe left over from background removal.
   - Style, palette, and outline weight match the anchor sprite.
   - File exists, non-empty, at the exact requested `output_path`.
   - Inspect again after resizing, then view at final in-game size over light, dark, and representative scene backgrounds.
7. Iterate with a single targeted change per retry, keeping the rest of the prompt and any reference images fixed.

## Pixel Art Notes

- Say `pixel art` in the style line and describe the intended grid coarseness (for example `chunky 32x32-style pixel art rendered large`).
- Generate large on a canvas matching the intended aspect, then quantize deliberately to the target pixel grid; nearest-neighbor resizing alone does not turn arbitrary painted pixels into coherent pixel art.

## Output Handling

- Save every requested sprite at its exact `output_path`; keep intermediate opaque or full-size sources only if the caller wants them.
- Report the final saved paths, anchor, transparency path used (native or background removal), deterministic QA report, and the anchor reference if one was used.
