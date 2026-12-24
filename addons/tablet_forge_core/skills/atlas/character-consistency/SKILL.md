---
name: character-consistency
description: Keep a character or object visually identical across every image - turnaround sheets, state and damage variants, palette swaps, equipment changes, and same-subject-in-context sets - using any available image generation model, tool, or skill. Use when generating a recurring subject more than once, character sheets, or variants of an approved sprite.
---

# Character Consistency

## Role

Asset workflow for subject identity across a multi-image set. The product is the identity, not any single image: a beautiful frame that breaks the character is a failed frame. This skill owns the identity record, derivation protocol, asymmetry bookkeeping, and per-image verification. It is generation-agnostic - use whatever image generation tool is available and best suited. Apply the `asset-core` discipline throughout, including its deterministic alpha and padding helper for raster variants. Feeds `sprite-gen` style anchors and `animation2d-gen` base frames, motion sequences, and sheets.

## Identity Record

Before generating anything beyond the base, write down (privately) the canonical identity:

- Physique, face, proportions (head-to-body ratio matters most in game art).
- Outfit piece by piece, palette with actual hex values where precision matters.
- Marker details - the asymmetries and distinctive elements that will betray drift: scars, one sleeved arm, an emblem, which hand holds the weapon.
- Style words for the whole set ("stylized 2D game art, cel shading, thick outlines" or whatever applies) - these go in **every** prompt for the set, including edits; prompts without style words drift toward photorealism.

## Asymmetry Bookkeeping (turnarounds)

Body-relative language ("her left arm") flips meaning between views; viewer-relative language does not. Build the side-map table for every marker before prompting:

| view | sleeved (her left) arm appears | staff hand (her right) appears |
| --- | --- | --- |
| front | viewer's right | viewer's left |
| right profile | far side (hidden) | near side |
| back | viewer's left | viewer's right |

Prompt each view with viewer-relative words from the table, and verify each output against the table - not against the original body-relative sentence.

## Derivation Protocol

- Generate one base image; approve it (with the caller if iterating) before deriving anything.
- Every view, variant, and state is derived from the base or its nearest approved neighbor (a back view derives from the side view, not the front): use the tool's image-editing capability if it has one, phrased as "keep this exact character - same face, colors, proportions, outfit, scale - change only <X>"; otherwise pass the base as a reference image and restate the identity record's markers explicitly. Never regenerate a recurring subject from a fresh text prompt.
- Views must be genuinely rotated: a side view is a strict profile - nose, chest, and toes all pointing at the frame edge - not a slightly-turned front. Feet stay on the same baseline and the subject at the same scale across all views.
- Hands and props: a held item must be visibly gripped - check the hand-object contact point in every image; a staff floating beside an open hand fails. The item stays in the same hand across all views and frames, mirrored correctly in back views.

## Variants

- **Freeze-list first.** Every variant prompt opens with what must not change (pose, framing, background, scale, all unmentioned details), then states the single change. One change per derivation; chain derivations for compound changes.
- **Damage/wear states** are states, not action frames: worn, cracked, dented, torn - no debris flying, no motion blur. Escalating states (pristine, hurt, critical) must read as strictly ordered when viewed as a set.
- **Palette swaps** (team colors, rarity tiers): if the change is purely hue, do it locally with a hue shift or LUT instead of regenerating; reserve regeneration for swaps that change material readings (cloth to gold).
- **Equipment changes**: the body under the equipment must not change; verify silhouette overlap outside the changed region.

## Verification

For every image in the set, describe blind (per `asset-core`): which side each marker is on, what each hand holds, face and proportion match to base, then diff against the identity record and side-map. Run `raster_qa.py inspect` on each transparent file and build a same-canvas contact/overlay at final display size. Verify variants side by side: background, framing, anchor, proportions, and every unrequested detail must match. One mismatch = targeted retry of that image only, keeping the rest of the set.

## Output Handling

- Naming: `<character>-<view|variant>.png` (`karg-front.png`, `karg-hurt.png`, `karg-team-red.png`).
- Report the set manifest, common canvas and anchor, which images were derived from which, the side-map table if a turnaround was produced, deterministic QA reports, and any identity compromises accepted and flagged.
