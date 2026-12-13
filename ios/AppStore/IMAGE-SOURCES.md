# Image sources and licenses (Watch app)

## Grass background — `MilesGrantGolfWatch/Assets.xcassets/Grass.imageset/grass.jpg` (same picture: `ios/Shared/grass-c.jpg`)
- **Original work**, made for this app by `ios/tools/make_grass_texture.py`: the close-up "option C" the owner picked
  on 2026-12-13 from `ios/tools/make_grass_samples.py` (procedural: seeded random blades in 7 shaded layers, a few water
  drops). Rendered 2.5 times bigger than the samples with 2.5 times longer blades, so every watch shows the same blade
  size the owner picked (about 80 px on the Ultra screen), and drawn wrapped across the edges so it tiles seamlessly.
  No photo was used; the owner's stock reference photo was only described in words and is **not** in the repo or the
  app.
- Released as **CC0 1.0** (public domain dedication) along with the tools.
- 1025 × 1255 px (2.4 times the 49 mm Ultra screen, 422 × 514 px), JPEG quality 84, 0.38 MB in the bundle, 4.9 MB
  decoded (RGBA). The iPhone can reuse `ios/Shared/grass-c.jpg`.
- Rebuild: `python3 ios/tools/make_grass_texture.py ios/Shared/grass-c.jpg 2.5` (needs numpy and Pillow), then copy
  it to the Watch asset. The tool prints the luminance figures used by MGGKit `WatchPalette` for the 7:1 contrast
  check.

## Hole aerial photos (Satellite map) — `MilesGrantGolfWatch/Assets.xcassets/HolePhoto1…18.imageset`
- **Source:** USDA Farm Production and Conservation Business Center, **National Agriculture Imagery Program
  (NAIP)**, served by USGS The National Map image service "USGSNAIPPlus"
  (`https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPPlus/ImageServer`). Service credit:
  "USGS, USDA, The National Map: Orthoimagery".
- **License:** NAIP imagery is a U.S. Government work and is in the **public domain** (no copyright; free to use,
  modify and redistribute). Credit is given above as a courtesy.
- **Processing:** `ios/tools/make_hole_photos.swift` stitches 20 tiles fetched over the course (exportImage,
  bboxSR/imageSR 4326; the service returns square-in-degree pixels, which the tool corrects for), then cuts one
  photo per hole turned so the back tee is at the bottom and the green at the top, 0.5 m per pixel, at least 260 m
  wide with 70 m past the green. Where each photo sits on the ground is in
  `ios/MGGKit/Sources/MGGKit/Resources/holephotos.json`.
- 520 px wide, 498–1214 px tall, JPEG quality 0.72; 2.1 MB in the bundle for all 18. Only the hole on screen is
  decoded (at most 2.5 MB).
- Why bundled: watchOS MapKit has no satellite imagery (`MKImageryMapConfiguration` is unavailable on watchOS and
  SwiftUI `.imagery` draws the standard map), and Apple's MapKit terms don't allow saving map snapshots for later,
  so the Watch uses these public-domain photos both with and without a connection.
