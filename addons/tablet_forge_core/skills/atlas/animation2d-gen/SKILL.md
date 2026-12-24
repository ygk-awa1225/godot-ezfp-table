---
name: animation2d-gen
description: Create, repair, assemble, slice, validate, and preview ordered 2D raster game-animation frames and uniform-grid animation sprite sheets. Use for walk/run/idle loops, attacks, deaths, effects, motion timing or continuity work, conversion between frame sequences and sheets, and mechanical sheet operations on existing animation assets; use sprite-gen only for a missing independent base still.
---

# 2D Animation

## Role

Own the temporal asset from motion planning through delivery as ordered frames, a uniform-grid animation sheet, or both. Also own mechanical assembly, slicing, validation, and preview of existing animation sheets. Use the available image, video, or local compositing tool best suited to the sequence. Prefer video harvesting for organic continuous motion; prefer controlled keyframes or compositing for pixel art, exact attack timing, UI motion, and tightly registered VFX.

Apply the `asset-core` discipline. Use `sprite-gen` only when an independent base still does not already exist; use `character-consistency` when the subject must match approved art. For any animation-sheet input or output, read [references/spritesheets.md](references/spritesheets.md) completely before acting.

## Animation Spec

- `subject`: the base frame - produce it via `sprite-gen` (or take the approved base from `character-consistency` for recurring characters).
- `motion`: one motion per sequence ("walks", "swings the axe overhead", "flame flickers"). Split compound requests into separate sequences.
- `view`: side view for platformer gaits; match the game's camera.
- `loop` or one-shot: cycles (walk, idle, flame) must close; one-shots (death, explosion) must settle.
- `fps` and frame budget: engines commonly run 8-12 fps for stylized sprites; do not force a count - deliver the frames the motion needs.
- `canvas_size`, `anchor`, and `display_size`: keep one canvas and one registration point across the sequence, then verify at runtime scale.
- `delivery`: numbered frames, a uniform-grid sheet, or both. For frames, set `output_dir` and zero-padded play order (`walk-001.png`, ...). For sheets, define the grid and output path using the sheet reference.

## Video-Harvest Pipeline

1. **Base frame.** Neutral/starting pose, full style words, flat single-color keyable background (video tools generally cannot output alpha, so plan for chroma removal - pick a key color absent from the subject). Side/game-appropriate view per the spec.
2. **Animate.** Drive the image-to-video tool with the base frame: one subject, one clear motion, in place, locked static camera ("the knight walks in place, side view, camera locked, flat green background", ~4-6 s). Camera motion or scene panning ruins frame alignment - reject clips where the background creeps.
3. **Harvest densely.** `ffmpeg -i clip.mp4 -vf fps=12 frames/f%03d.png` (~50-70 frames from a short clip). Review as a contact sheet or in batches, not one by one.
4. **Select.** Pick frames that capture the motion's distinct phases and, for cycles, exactly one full period - use motion landmarks (foot contacts, wing extremes, flame peaks) to find the period boundaries, and check the last frame flows into the first. More frames is smoother and they are already generated; 8-12 is typical for a gait.
5. **Clean.** Video frames drift from the base's palette, crispness, or background. Restore with the image tool's editing mode if it has one ("same pose exactly, restore the flat <color> background and <style>"), or clean locally. Then remove the background across all selected frames the same way - chroma-key removal (for example the `greenscreen` skill, if available) suits the flat key background. Verify cleaning changed no poses.
6. **Align and deliver.** Verify the subject sits at a consistent position and baseline across frames. If needed, fit every frame to one shared canvas without independent stretching or cropping. Deliver the selected frame and/or sheet output; use the sheet reference for deterministic assembly and QA.

## Controlled Keyframe Pipeline

Plan the phases yourself and derive each keyframe from the base via the `character-consistency` protocol (edit-chain, freeze-list, style words every prompt):

- Gaits: contact, down, pass, up - then mirror for the second half-period (mind asymmetric details: a satchel must not teleport shoulders when mirroring).
- Attacks: anticipation (wind-up compress), action (extremes with smear or stretch if the style allows), follow-through (overshoot), settle.
- Effects: emit, body, dissipate; anchored to the origin point throughout.

Expect more retries than video-first. Stay within `asset-core`'s retry bound and verify each frame against its planned phase before generating the next.

## Motion Laws (verify whichever pipeline)

- Cycles loop; alternating gaits spend half the period mirrored (left-lead then right-lead).
- Continuity: limbs, props, hair, and effects move on continuous paths - nothing teleports, vanishes, or duplicates between adjacent frames.
- Physics reads in stills: airborne frames show air under feet, anticipation compresses, follow-through overshoots; effects stay anchored to their source unless the motion moves them.
- Energy matches the ask: an idle is barely-different frames (breathing, sway), not a dance.

## Verify - the Flip Test

View the final frames strictly in order and narrate the motion aloud in your report reasoning. Check loop closure only for cycles; check the intentional settle for one-shots. A hedge in the narration ("the arm sort of comes back") is a failed frame. Always watch a preview at intended fps and final display size. For sheets, use the reference's deterministic checker contact and per-row preview so edge fragments, clipping, and rectangular mattes remain visible.

For VFX, preview over black, white, checker, and a representative scene. Corners outside the effect must remain transparent; a visible rectangular canvas, drifting origin, or duplicated impact shape fails.

## Output Handling

- Deliver frames and/or sheets at the exact requested paths. State the intended fps, canvas, anchor, display size, and loop vs one-shot for every action.
- Report the pipeline used, frames delivered versus harvested, sheet grid and row mapping when applicable, transparency method, deterministic QA, and any retained motion defects.
