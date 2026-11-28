#!/bin/sh
# Re-takes the 3D picture of every hole used on the hole pages (public/holes/hole-<n>.jpg) and the share picture
# (public/og.jpg). Run after the 3D graphics change enough that the pictures look out of date:
#   npm run build && npx vite preview --port 4173 &     then     sh tools/seo/hole_pictures.sh
# Needs what tools/course3d/preview/README.md needs (Python, Playwright, Pillow, Chrome).
H=$(cd "$(dirname "$0")" && pwd); R=$(cd "$H/../.." && pwd); T=$(mktemp -d)
for h in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18; do
  W=600 H=900 DPR=2 WAIT=4 python3 "$R/tools/course3d/preview/shot.py" http://localhost:4173/ $h high "$T/s" over | grep -E "^hole"
done
W=1200 H=630 DPR=1 WAIT=4 python3 "$R/tools/course3d/preview/shot.py" http://localhost:4173/ 3 high "$T/og" green | grep -E "^hole"
python3 - "$T" "$R/public" <<'PY'
import sys
from PIL import Image
t, pub = sys.argv[1], sys.argv[2]
for h in range(1, 19):   # the top 64 px is the app's "location is off" strip
    Image.open(f"{t}/s-h{h}-high-over.png").convert("RGB").crop((0, 64, 1200, 1800)).resize((800, 1157), Image.LANCZOS).save(f"{pub}/holes/hole-{h}.jpg", quality=82, optimize=True, progressive=True)
Image.open(f"{t}/og-h3-high-green.png").convert("RGB").crop((28, 30, 1172, 630)).resize((1200, 630), Image.LANCZOS).save(f"{pub}/og.jpg", quality=86, optimize=True, progressive=True)
PY
