---
name: model3d-gen
description: Create game-ready 3D models as glTF 2.0 (GLB) files with production topology, UVs, PBR materials, correct scale, and clean pivots, using any available 3D generation tool, DCC scripting, or procedural authoring. Use when an agent needs characters, props, weapons, environment pieces, or modular kits for a real-time engine such as three.js.
---

# 3D Model Generation

## Role

High-level asset workflow for producing individual game-ready 3D models. This skill owns the asset spec, generation-path choice, cleanup, validation, and QA. It is generation-agnostic: use whatever 3D generation model, tool, skill, or DCC is available and best suited to the asset — the workflow and quality bar below apply to all of them.

The Atlas deliverable is glTF 2.0 binary (`.glb`): meters as units, +Y up, asset front facing +Z, and PBR metallic-roughness materials. GLB keeps the mesh, skeleton, animations, and textures in one portable file.

For texture creation use the `pbr-texture-gen` skill; to verify the asset in a running scene use the `threejs-pipeline` skill; for 2D sprites use `sprite-gen` instead.

## Asset Spec

Collect one spec per model before generating:

- `name` and `output_path`: for example `assets/models/crate-military.glb`.
- `subject`: what the model is, with enough physical detail to disambiguate proportions.
- `category`: character / creature / prop / weapon / vehicle / environment piece / modular kit part.
- `style`: realistic, stylized-painterly, low-poly-flat, hard-surface sci-fi, etc. Must match the rest of the asset set.
- `real_world_size`: physical dimensions in meters (a human is ~1.8 m tall; get this right or the asset is unusable).
- `target`: runtime, device tier, expected screen size/gameplay distance, and how many similar assets may be visible at once.
- `geometry_budget`: triangle/vertex limit derived from the target scene budget and visible instance count. If the caller has no measured budget, choose a conservative provisional limit, state that it is provisional, and validate it in the target runtime.
- `animated`: whether the mesh deforms or is rigid; for deforming assets also name the required clips, root-motion policy, and target limit on skin influences per vertex.

## Quality Bar

Every delivered model must satisfy all of these, regardless of how it was generated:

- **Scale and orientation**: real-world meters, +Y up, front facing +Z, with an identity asset/root scale and rotation after export. Skeleton joints and intentionally placed child nodes keep the local transforms required by the rig or assembly.
- **Pivot**: at the ground-contact center for characters and props; at the logical attachment or grid-snap point for kit pieces (hinge for doors, socket for wall modules).
- **Topology**: within the target-derived geometry budget; no interior junk geometry, floating shells, or degenerate/zero-area triangles; deforming meshes have clean edge flow at joints; hard edges carry split normals instead of relying on smoothing hacks.
- **UVs**: unique baked maps use non-overlapping islands in 0-1 with adequate padding and consistent texel density. Declare intentional mirrored/stacked islands; tileable or triplanar materials may overlap by design.
- **Materials**: PBR metallic-roughness only; one material (or one atlas) per asset unless the spec demands more. Choose texture dimensions from target quality and memory budgets; require power-of-two dimensions only when the target runtime or compression pipeline needs them.
- **Naming**: meshes and nodes named after the asset, not `Cube.003`.

## Generation Paths

Pick the best available path per asset; do not force one path onto every asset type.

1. **3D generation tool** (text-to-3D or image-to-3D model, tool, skill, or API, if one is available): best for organic and sculptural assets — creatures, characters, natural props. Image-to-3D usually beats text-to-3D: first create a clean concept image (neutral background, three-quarter view, even lighting — any image generation tool best suited works), then lift it to 3D. Treat the output as raw: it almost always needs the cleanup pass below before it meets the quality bar.
2. **DCC scripting** (for example Blender headless: `blender --background --python build_asset.py`): best for hard-surface assets, modular kits, and anything needing precise dimensions — architecture, furniture, weapons, crates, pipes. Model with real construction logic: base volumes, booleans, bevels on every visible edge (nothing reads as AAA with razor-sharp CG edges), solidify for thickness, subdivision where curvature needs it. UV-unwrap, apply all modifiers and transforms, then export GLB (Blender's glTF exporter handles Y-up conversion).
3. **Procedural geometry code** (trimesh/manifold in Python, or BufferGeometry construction): for parametric families — rocks via noise-displaced icospheres, fences, ropes, terrain chunks. Held to the same bar: displacement plus smoothed normals plus proper UVs, not bare primitives with a color.

A complex asset is a kit, not a monolith: build hero assets from parts (body, straps, accessories) and environment sets as modular pieces sharing one atlas.

## Cleanup Pass (mandatory for path 1, checklist for all)

- Delete interior/occluded geometry and floating fragments; weld coincident vertices.
- Decimate or retopologize to the tri budget while preserving silhouette.
- Re-center the pivot, zero the rest transform, scale to `real_world_size`.
- Re-unwrap UVs if the generator produced overlapping or fragmented islands.
- Rebuild the material as metallic-roughness if the tool emitted anything else; regenerate weak textures with `pbr-texture-gen`.

## Animated Asset Checks

For a skinned model, also verify:

- Every deforming vertex has normalized, valid joint weights within the target runtime's influence limit; no unweighted vertices or references to missing joints.
- The skeleton hierarchy, inverse bind matrices, rest pose, and asset/root transform remain stable after export.
- Required clips exist with intentional names, durations, loop boundaries, and root-motion behavior; no unintended scale keys or discontinuities at loop seams.
- Deformation holds at the most difficult poses (shoulders, hips, wrists, face), and animated bounds do not clip the mesh.
- Runtime playback and cross-fades work in the target engine, not only in the DCC viewport.

## Validation

Run both before reporting success:

```bash
npx @gltf-transform/cli validate <asset.glb>  # official glTF validation, must report zero errors
npx @gltf-transform/cli inspect <asset.glb>   # verify geometry, materials, textures, animations, bounds
```

Check the inspect output against the spec: bounds match `real_world_size`, geometry stays within the target-derived budget, expected material/texture/animation counts are present, and all extensions are intentional.

## Visual QA

Numbers pass is not done. Render the asset (via `threejs-pipeline`, a DCC viewport render, or any available previewer) from front, back, three-quarter, and top, plus one close-up, under neutral image-based lighting, and check:

- Silhouette reads clearly at gameplay distance; proportions match the subject.
- No inverted normals (black faces), broken shading, or visible UV seams on prominent surfaces.
- Scale sanity next to a 1.8 m reference box.
- Style, material response, and detail density match sibling assets in the set.

Iterate with one targeted change per retry: fix the specific failure (pivot, budget, seam) rather than regenerating from scratch, unless the base shape itself is wrong.

## Output Handling

- Save the final GLB at the exact requested `output_path`. Ship-time compression (meshopt/Draco geometry, KTX2 textures) belongs to the engine integration step in `threejs-pipeline`, not here — keep the authoring GLB uncompressed.
- Report the saved path, tri count, real-world dimensions, material/texture summary, the generation path used, and the QA renders if the caller wants them.
