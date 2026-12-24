---
name: ui-icon-gen
description: Create game UI kits and icon sets that read as one system - icon sets under a single style contract, buttons with geometry-identical interaction states, 9-slice-safe panels, progress bars, and wordmark logos - using any available image generation model, tool, or skill. Use when an agent needs HUD elements, inventory icons, buttons, menus, or a title logo.
---

# Game UI and Icons

## Role

Asset workflow for game UI. UI is a system: the set matters more than any piece, and one off-style element fails the whole screen. This skill owns the style contract, set consistency, state variants, and legibility QA. It is generation-agnostic - use whatever image generation and local compositing tools are available and best suited. Apply the `asset-core` discipline throughout; use its `raster_qa.py inspect` command for alpha, clear-edge padding, and detached-component checks.

## Style Contract

Decide the contract once, before generating anything, and hold every piece to it:

- Stroke weight and outline treatment (all outlined or all solid fills - never mixed).
- Fill treatment: flat, gradient direction, texture.
- Palette family and accent rules.
- Corner radius / frame ornament vocabulary.
- Padding: uniform inside the canvas, same optical margin for every piece.
- Background: transparent, or one consistent tile/plate shape shared by all.

Generate one anchor piece first (the most representative icon or the normal-state button), get it approved if the caller is iterating, then derive every other piece from it: use the tool's image-editing or reference-image capability if it has one, and restate the full contract in words in every prompt regardless - contract words are what stop drift.

## Icon Sets

- One concept per icon, strongest silhouette possible; an icon is a pictogram, not an illustration.
- Uniform visual weight: a dagger and a warhammer occupy the same optical area inside identical padding.
- Every icon must read at 32 px. Downscale-test the set, not just singles. Build a wrapped contact grid rather than one unbounded horizontal strip; keep every icon's aspect ratio and canvas padding fixed.

  Any icon you cannot name instantly at 32 px fails. Any icon whose treatment differs from its neighbors (one floating while others sit on plates, one thicker-stroked) fails the set even if it is individually fine.
- Iterate per icon with the contract frozen; retouch or regenerate the outlier, never the set.

## Buttons and Interaction States

- Generate the normal state first and approve it. Hover and pressed are derived edits with an explicit freeze-list: same shape, same size, same ornament, same frame thickness, same background - change only the state treatment.
- Standard treatments: hover = subtle brighten or outer glow; pressed = darken plus inset/inner-shadow, optionally content nudged 1-2 px down; disabled = desaturate and reduce contrast.
- States must be distinguishable at a glance and geometry-identical. Check equal canvas dimensions and alpha bounds, then overlay normal/hover/pressed. The diff should show only state treatment, never shifted outlines or changed frame thickness.

## Panels, Bars, Wordmarks

- Panels and dialogs: blank text-ready centers; borders that survive 9-slicing - ornament concentrated in corners, edges uniform and repeatable, center flat or subtly textured. Actually render the nine-slice at compact, normal, tall, and wide sizes. Any stretched corner, changing border weight, visible repeated motif, or insufficient content inset fails.
- Progress/health bars: deliver frame and fill as separate layers; the fill must look right at any percentage (no baked end-cap highlights mid-fill). Include an empty and full reference composite.
- Wordmark/title logos: use generated art for the mark and decorative treatment, but typeset exact lettering locally with an appropriate licensed font or vector path when correctness matters. Read the final text back letter by letter. Deliver isolated on transparency unless a full title screen is requested.

## The No-Text Rule

No rendered lettering on buttons, panels, HUD elements, or icons unless explicitly requested: models garble it and games localize it. Deliver text-free plates with space cleared for the engine's text layer.

## Screen Context QA

Compose the real pieces into representative desktop and mobile screens using the intended font layer, safe margins, button spacing, and background contrast. Include normal and focused/hovered states. Isolated pieces can pass while the assembled pause or HUD screen still fails cohesion; the context composite is mandatory whenever a screen or consuming project is available.

## Output Handling

- Naming: `<set>-<piece>[-<state>].png` (`hud-btn-primary-hover.png`, `inv-icon-potion.png`).
- Report the manifest, style contract, alpha QA, 32 px legibility grid, state overlays, nine-slice previews, screen-context composites, and any outliers fixed or flagged.
