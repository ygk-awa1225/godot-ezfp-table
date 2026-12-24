---
name: asset-core
description: Required engine-readiness and QA companion for game-asset creation and transformation. Load alongside the matching specialist whenever generating, editing, animating, assembling, slicing, or validating sprites, animation sheets, tiles, UI, characters, backgrounds, 3D assets, or textures; applies specifications, deterministic checks, visual verification, bounded retries, and honest defect reporting.
---

# Asset Core

Game developers ask for WHAT they need, not HOW to make it engine-ready; the how is this skill's job. An asset that needs manual cleanup before it can be dropped into an engine is a failure even if the caller never stated the requirement. Apply everything here unless the request explicitly overrides it, then load the specialist skill for the asset type: `sprite-gen`, `animation2d-gen`, `tileset-gen`, `ui-icon-gen`, `character-consistency`, `background2d-gen`, `model3d-gen`, `pbr-texture-gen`.

## Engine-Ready Defaults

Deliver these without being asked:

| When asked for... | Deliver... |
| --- | --- |
| a character / creature / prop sprite | isolated subject with final transparency, clean silhouette, no baked ground, scene, or cast shadow; a key-color image is only an intermediate |
| frame-based 2D art that moves or animates | an ordered frame sequence: cycles close cleanly and one-shots have intentional start and settle frames (`animation2d-gen`) |
| an animation sprite sheet | uniform implicit cells, no divider lines or labels, subject at the identical position per cell so frames crop at `width/cols x height/rows` (`animation2d-gen`) |
| ground / terrain / water / walls | seamlessly tileable, verified with a real tiled composite, no landmark motifs (`tileset-gen`) |
| UI panels / frames / buttons | actually stretch-tested 9-slice construction, text-free unless lettering was explicitly requested, state variants geometry-identical (`ui-icon-gen`) |
| the same character or object again | derived from the approved base image (edit or reference), never regenerated fresh (`character-consistency`) |
| icons | one style contract across the whole set, uniform padding, legible at 32 px (`ui-icon-gen`) |
| background scenery | camera-safe registered layers or plates, tested at extreme crops and parallax offsets (`background2d-gen`) |
| a 3D anything | game-ready GLB at real-world scale with clean pivots and PBR materials (`model3d-gen`) |

All generation is tool-agnostic: use whatever image, video, or 3D generation model, tool, or skill is available and best suited, and decide per asset how to reach these defaults with it.

## Working Discipline

1. **Spec checklist, kept private.** Before generating, list every property the caller stated plus every applicable default above. This list is your pass/fail contract. Never paste the checklist itself into a generation prompt.
2. **Prompt in the generator's language.** Vivid, concrete, visual sentences with explicit style/medium words in every prompt (omitting them causes style drift on edits and retries). Express geometry and quantity as nameable visual configurations - clock positions, left/right halves, colored markers - not as bare numbers or abstractions, which generators routinely miscount.
3. **Verify mechanically, then describe blind.** For raster sprites and sheets, run the bundled `scripts/raster_qa.py` before visual review. It uses Pillow when available and ImageMagick otherwise; it never installs either. Look at the output and write down what it actually shows before re-reading the spec, then diff the two. Every stated property and every applicable default is pass/fail. A hedge in your own description ("mostly uniform", "roughly centered") is a failed check, not a pass.
4. **Escalate representation, then strategy.** On a failed check, retry once with the failing property re-expressed more concretely and visually. If the generator repeats the same failure, treat it as a model prior you cannot prompt away: switch strategy - build compositionally from parts with local tooling (Pillow/ffmpeg crops, rotations, mirrors, composites - watch mirrored asymmetries), pick a different generation path, or keep the best attempt and flag the defect. Bound the loop: about two discarded attempts per point being proven, then move.
5. **Cohesion and consumer pass, then report.** Review all delivered files side by side for set cohesion (style, palette, scale, lighting direction). When the consuming project is available, also view the asset there at final display size, representative backgrounds, and every animated state. Otherwise build an equivalent preview. Report exact saved paths, deterministic QA results, and every unfixed defect or conscious deviation.

## Raster QA Helper

Use the helper for transparent single assets:

```bash
python3 scripts/raster_qa.py inspect <sprite.png> \
  --require-transparent --padding 4 --strict --json <sprite-qa.json>
```

Use its `assemble` command to pack equal-size animation frames into a uniform sheet without resampling. Use `sheet` for grid validation, slicing, checker contacts, and animated row previews. `--require-transparent` requires real alpha-zero pixels; the threshold is only for foreground analysis, and strict mode rejects low-alpha matte pixels inside the requested safety strip. Detached components are findings rather than silently deleted; raise `--max-components` only for deliberate particles or separated pieces. Pass `--backend imagemagick` or `--backend pillow` only when explicitly testing one path; otherwise let `auto` choose.

## File Discipline

- Save at the exact requested paths; when naming is yours to choose, use stable kebab-case slugs and zero-padded frame numbers (`walk-005.png`).
- Multi-file deliverables get a manifest in the report (or a file, if the caller wants one): what each file is, its role, and any per-file caveats.
- Keep intermediates (opaque sources, rejected takes, harvest frames) out of the deliverable unless requested.
