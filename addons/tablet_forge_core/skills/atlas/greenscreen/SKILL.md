---
name: greenscreen
description: Produce transparent-background raster assets by generating the subject on a flat chroma-key background and removing the key color locally with scripts/remove_chroma_key.py. Use when a generated image needs a clean alpha cutout (sprites, stickers, product cutouts, UI art) and native transparent output is unavailable or came back opaque.
---

# Greenscreen (Chroma-Key Transparency)

## Role

Turn an image from any generator into a transparent-background PNG or WebP. Generate the source on a flat key-color background, then use the bundled script to convert that color to alpha.

Try native transparency first when the available generator supports it. If the result actually has transparent background pixels, skip this skill. If the background comes back opaque or dirty, use the chroma-key workflow below.

## Runtime Requirements

- Python 3.
- Pillow (`pip install pillow`).

## Workflow

1. Pick a key color the subject does not contain:
   - Default: `#00ff00`.
   - Green subjects: `#ff00ff`.
   - Avoid `#0000ff` for blue subjects.
2. Generate the source image on a perfectly flat key-color background. Append this to the generation prompt (substitute the chosen key color):

   ```text
   Place the subject on a perfectly flat solid #00ff00 chroma-key background for background removal.
   The background must be one uniform color with no shadows, gradients, texture, reflections, floor plane, or lighting variation.
   Keep the subject fully separated from the background with crisp edges and generous padding.
   Do not use #00ff00 anywhere in the subject.
   No cast shadow, no contact shadow, no reflection, no watermark, and no text unless explicitly requested.
   ```

3. Remove the background:

   ```bash
   python scripts/remove_chroma_key.py \
     --input <source.png> \
     --out <final.png> \
     --auto-key border \
     --soft-matte \
     --transparent-threshold 12 \
     --opaque-threshold 220 \
     --despill
   ```

   `--out` must end in `.png` or `.webp`. WebP output is lossless. The script writes atomically and refuses to replace an existing file unless the caller explicitly permits `--force`. Use `--key-color <hex>` with `--auto-key none` when the border sampling is unreliable (for example, the subject touches the border).

4. Validate the output:
   - Alpha channel present and corners fully transparent:

     ```bash
     python -c "from PIL import Image; im = Image.open('<final.png>').convert('RGBA'); w, h = im.size; print(im.mode, [im.getpixel(p)[3] for p in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]])"
     ```

   - Plausible subject coverage (the script prints transparent-pixel counts; the subject should not be mostly erased).
   - No obvious key-color fringe around edges when viewed. Final fully transparent pixels have cleared RGB, feathering does not expand alpha into the removed background, and `--despill` cleans all final semi-transparent edge pixels.
5. If a thin key-color fringe remains, retry once with `--edge-contract 1`. Use `--edge-feather 0.25` only when the edge is visibly stair-stepped and the subject is not shiny or reflective.

## Limits

Chroma keying works best on opaque subjects with crisp edges. Expect poor results for hair, fur, feathers, smoke, glass, liquids, translucent or reflective materials, and soft shadows. For those, tell the caller the cutout will be approximate, or use a backend/model with true native transparent output.

## Output Handling

- Save the final alpha image at the caller's exact output path; keep the opaque source image only if the caller wants it.
- Never claim success until the output file exists, is non-empty, and passed the alpha validation above.
