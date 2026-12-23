---
name: background2d-gen
description: Create game-ready 2D environment backgrounds as single room plates, wide or vertical panoramas, looping scenery, and registered parallax layer packs using any available image generation model, tool, or skill. Use when an agent needs scenery behind gameplay rather than collision terrain, isolated sprites, or UI.
---

# 2D Background Generation

## Role

Produce environment art that survives camera movement and keeps gameplay readable. This skill owns viewport planning, depth separation, layer registration, looping, lighting handoff, and composite QA. It is generation-agnostic: use whatever image generation model, tool, or skill is available and best suited.

Apply the `asset-core` discipline throughout. Use `tileset-gen` for collision-facing terrain and repeatable surface pieces; use `sprite-gen` for isolated scenery props.

## Background Spec

- `name` and `output_dir`: stable slug and exact destination.
- `scene`: location, era, mood, weather, materials, and landmark hierarchy.
- `camera`: side view, top-down, isometric, or perspective; include the gameplay viewport aspect and final display resolution.
- `coverage`: one room, horizontal panorama, vertical shaft, two-axis world, or seamless loop; state the camera travel range and required overscan.
- `deliverable`: single plate, registered parallax pack, or looping layer set.
- `depth_plan`: far, middle, near, and optional foreground silhouettes, with intended order and relative parallax.
- `readability_lane`: where characters, hazards, text, or UI must remain legible.
- `lighting`: baked ambient light plus any glow, emissive, or light-mask layers that must remain controllable at runtime.
- `runtime_contract`: maximum texture dimensions, color space/profile, bit depth, alpha convention, filtering/wrap behavior, and the shared layer origin including units and axis directions. Unless the consuming runtime requires something else, use 8-bit sRGB PNG with straight alpha and top-left pixel origin `(0,0)`, +X right, +Y down.

## Deliverable Modes

- **Single plate:** one opaque image for a fixed room or camera. Include overscan so camera shake and aspect-ratio crops never reveal an edge.
- **Parallax pack:** one opaque far layer plus transparent middle, near, and optional foreground layers. Keep every layer on the same registered canvas with unchanged dimensions and origin.
- **Looping scenery:** layers tile on the requested horizontal, vertical, or both axes. Require a visually seamless edge on every layer, not only the flattened composite.

Express parallax as layer displacement divided by world-camera displacement: `0` is screen-fixed and `1` tracks world motion. State the runtime sign and wrap formula separately (for example, draw offset `-camera_x * factor mod layer_width`) so the manifest cannot be interpreted backward.

## Workflow

1. Block the full composition at the widest required camera coverage before rendering detail. Place primary landmarks away from the readability lane and reserve quiet value regions behind gameplay.
2. Generate a master scene first. For a parallax pack, derive registered layers from that approved master with masks, targeted edits, inpainting, or local compositing. Do not generate each layer independently from fresh prompts; their perspective, lighting, and landmarks will drift.
3. Complete hidden areas behind extracted foreground and middle layers so parallax movement never opens transparent holes. Keep each subject entirely on one depth layer unless deliberate occlusion requires otherwise.
4. Separate controllable lighting. Bake broad ambient illumination into the art, but deliver animated lamps, glow blooms, god rays, or emissive regions as isolated alpha or grayscale masks when the runtime needs them to pulse, change color, or move.
5. Downscale with aspect ratio preserved and crop only from planned overscan. Never stretch a background to a different aspect ratio.

## Readability and Continuity

- Background value contrast must support the gameplay silhouette at final display size. Reduce detail, saturation, or contrast inside the readability lane instead of outlining every playable object in post.
- Scenery may imply depth and architecture, but must not paint convincing ledges, doors, spikes, or pickups where no gameplay geometry exists.
- Keep perspective, horizon, light direction, fog density, palette, and landmark scale continuous across neighboring rooms or panorama segments.
- Foreground silhouettes may frame the view but must not hide critical play space or HUD safe areas at camera extremes.
- Do not generate text, signs, interface elements, or baked characters unless explicitly requested.

## QA

Before reporting success:

- Composite all layers in order and inspect the scene at the actual gameplay viewport and display scale.
- Mechanically confirm every registered layer has the declared dimensions, origin contract, color/alpha format, and texture-limit compliance. For a looping layer, compare opposing edge differences with ordinary variation along the same axis; treat that numeric check as a warning signal, then decide pass/fail from the tiled visual because no universal pixel tolerance fits every style.
- Preview the minimum, center, and maximum camera positions with the intended parallax factors. For an unbounded loop, replace those positions with every layer's seam crossings across one full composite repeat, or a documented representative interval when the combined period is impractically large. No canvas edge, unpainted hole, duplicated landmark, or layer drift may appear.
- For a looping layer, render at least a 3x1 or 1x3 repeat and inspect every join plus repeated landmark rhythm.
- Toggle each transparent layer over light, dark, and checker backgrounds to expose dirty mattes and forgotten fragments.
- Check the readability lane with representative character and hazard silhouettes when a consuming project exists; otherwise use simple neutral stand-ins.
- Compare adjacent rooms or segments side by side for palette, horizon, scale, and light continuity.

Iterate on the failing layer only. Regenerate the full master only when composition, perspective, or lighting is globally wrong.

## Output Handling

- Name layers in back-to-front order (`ruins-far.png`, `ruins-mid.png`, `ruins-near.png`, `ruins-fg.png`) and keep registered layer dimensions identical.
- Deliver a small manifest in the report: file, dimensions, opacity, depth order, parallax factor and sign convention, loop axes, and whether it is color art, emissive art, or a mask. Record the shared origin, maximum texture dimensions, color/profile/bit-depth/alpha contract, and filtering/wrap behavior once as a shared runtime-contract entry.
- Report the viewport and camera extremes used for QA, the loop/composite result, and any deliberate readability compromise.
