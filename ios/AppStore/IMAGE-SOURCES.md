# Image sources and licenses (Watch app)

## Grass background — `MilesGrantGolfWatch/Assets.xcassets/Grass.imageset/grass.jpg`
- **Original work**, made for this app by `ios/tools/make_grass.swift` (procedural: seeded random blades, drawn
  wrapped so the texture tiles seamlessly). No photo was used; the owner's stock reference photo was only described
  in words and is **not** in the repo or the app.
- Released as **CC0 1.0** (public domain dedication) along with the tool.
- 1152 × 1152 px (more than twice the 49 mm Ultra screen, 422 × 514 px), JPEG quality 0.78, 0.66 MB in the bundle,
  5.3 MB decoded (RGBA).
- Rebuild: `swift ios/tools/make_grass.swift ios/MilesGrantGolfWatch/Assets.xcassets/Grass.imageset/grass.jpg 1152 7`
  (the tool prints the luminance figures used by MGGKit `WatchPalette` for the 7:1 contrast check).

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
