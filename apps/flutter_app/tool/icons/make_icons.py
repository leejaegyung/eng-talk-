"""Builds every platform icon from the mascot artwork.

  cd apps/flutter_app
  python3 tool/icons/make_icons.py tool/icons/mascot.png . <preview-folder>


full    - opaque, full-bleed square (OS masks the corners): iOS, apple-touch
rounded - the artwork's own rounded square on transparency: macOS, Windows,
          web, legacy Android
padded  - full-bleed with the art scaled into a safe zone: Android adaptive,
          web maskable
"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

src, app, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
N = 1024
art = Image.open(src).convert("RGB").crop((14, 14, 1220, 1232)).resize((N, N), Image.LANCZOS)
R = 218  # corner radius at 1024

def rr_mask(size, radius, inset=0, ss=4):
    m = Image.new("L", (size * ss, size * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        (inset * ss, inset * ss, (size - inset) * ss - 1, (size - inset) * ss - 1),
        radius=radius * ss, fill=255)
    return m.resize((size, size), Image.LANCZOS)

# full: fill the white corners from the nearest inside pixel of each row
a = np.asarray(art).copy()
inside = np.asarray(rr_mask(N, R, inset=3)) > 250
for y in range(N):
    xs = np.where(inside[y])[0]
    if xs.size == 0:
        continue
    a[y, :xs[0]] = a[y, xs[0]]
    a[y, xs[-1] + 1:] = a[y, xs[-1]]
# rows above/below the straight edges take the nearest filled row
rows = np.where(inside.any(axis=1))[0]
a[:rows[0]] = a[rows[0]]
a[rows[-1] + 1:] = a[rows[-1]]
full = Image.fromarray(a)
rounded = full.copy(); rounded.putalpha(rr_mask(N, R))

def padded(scale, size=N):
    inner = int(round(size * scale))
    small = np.asarray(full.resize((inner, inner), Image.LANCZOS))
    p0 = (size - inner) // 2
    p1 = size - inner - p0
    return Image.fromarray(np.pad(small, ((p0, p1), (p0, p1), (0, 0)), mode="edge"))

def save(img, path, size):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(path)

out.mkdir(parents=True, exist_ok=True)
full.save(out / "full.png"); rounded.save(out / "rounded.png")
padded(0.72).save(out / "adaptive.png"); padded(0.8).save(out / "maskable.png")

# iOS (opaque, no alpha)
ios = app / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for img in json.loads((ios / "Contents.json").read_text())["images"]:
    pt = float(img["size"].split("x")[0]); scale = int(img["scale"][0])
    save(full, ios / img["filename"], int(round(pt * scale)))

# macOS: Apple's grid puts the rounded body at ~824 of 1024
mac = app / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
body = rounded.resize((824, 824), Image.LANCZOS)
macart = Image.new("RGBA", (N, N), (0, 0, 0, 0)); macart.paste(body, (100, 100), body)
for s in (16, 32, 64, 128, 256, 512, 1024):
    save(macart, mac / f"app_icon_{s}.png", s)

# Windows
rounded.save(app / "windows/runner/resources/app_icon.ico",
             sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])

# Android: legacy icons + adaptive (art at 72% of the 108dp layer; the face stays in the 66dp safe zone)
res = app / "android/app/src/main/res"
for d, legacy, layer in (("mdpi", 48, 108), ("hdpi", 72, 162), ("xhdpi", 96, 216),
                         ("xxhdpi", 144, 324), ("xxxhdpi", 192, 432)):
    save(rounded, res / f"mipmap-{d}/ic_launcher.png", legacy)
    save(padded(0.72), res / f"mipmap-{d}/ic_launcher_foreground.png", layer)
edge = tuple(int(c) for c in np.asarray(full)[N // 2, 4])
(res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
(res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<!-- Generated from the mascot artwork (see tool/icons). -->\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
(res / "values/ic_launcher_background.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    f'    <color name="ic_launcher_background">#{edge[0]:02X}{edge[1]:02X}{edge[2]:02X}</color>\n'
    '</resources>\n')

# Web
web = app / "web"
save(rounded, web / "icons/Icon-192.png", 192); save(rounded, web / "icons/Icon-512.png", 512)
save(padded(0.8), web / "icons/Icon-maskable-192.png", 192)
save(padded(0.8), web / "icons/Icon-maskable-512.png", 512)
save(full, web / "icons/apple-touch-icon.png", 180)
save(rounded, web / "favicon.png", 64)
print("edge colour", edge)
