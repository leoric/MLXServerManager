#!/usr/bin/env python3
"""Redraw the small app icon sizes from the 1024px master (icon_512x512@2x.png).

* 256px and 512px sizes: same artwork, with the lettering brightened so it stands
  out from the dark plate in the Dock.
* Below 256px: the thin circuit traces and dots are removed, and the bold 'MLX'
  letters are enlarged, thickened and brightened.

The 1024px master is never modified, so the script can be re-run at any time.
Run it after scripts/generate_app_icon.sh, which overwrites every size.
Needs numpy, opencv-python-headless and Pillow.

Usage: scripts/generate-small-icons.py [MLXServerManager/Assets.xcassets/AppIcon.appiconset]
"""
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

DEFAULT_SET = Path(__file__).resolve().parent.parent / 'MLXServerManager/Assets.xcassets/AppIcon.appiconset'

# All positions are at the 1024px master scale.
LETTERS = (200, 370, 830, 620)      # box around 'MLX' and nothing else
PLATE = (136, 130, 890, 842)        # inside of the dark plate (left, top, right, bottom)
PLATE_RADIUS = 140

# size in px -> (letter scale, extra stroke thickness, brightness gain)
LEVELS = {
    128: (1.14, 3, 1.05),
    64:  (1.18, 6, 1.10),
    32:  (1.20, 8, 1.15),
    16:  (1.22, 8, 1.20),
}
FILES = {
    128: ['icon_128x128.png'],
    64: ['icon_32x32@2x.png'],
    32: ['icon_32x32.png', 'icon_16x16@2x.png'],
    16: ['icon_16x16.png'],
}
# 256px and 512px files, full detail
BRIGHT_FILES = {
    256: ['icon_128x128@2x.png', 'icon_256x256.png'],
    512: ['icon_256x256@2x.png', 'icon_512x512.png'],
}


def ellipse(r):
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))


def letter_mask(rgb):
    """The letters are bright and coloured; the traces around them are thin or grey."""
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV)
    x0, y0, x1, y1 = LETTERS
    mask = np.zeros(rgb.shape[:2], np.uint8)
    mask[y0:y1, x0:x1] = ((hsv[..., 1] > .18) & (hsv[..., 2] > .72))[y0:y1, x0:x1]
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, ellipse(5))
    count, labels, stats, _ = cv2.connectedComponentsWithStats(mask, connectivity=8)
    big = [i for i in range(1, count) if stats[i, cv2.CC_STAT_AREA] >= 3000]
    mask = np.isin(labels, big).astype(np.uint8)
    return cv2.morphologyEx(mask, cv2.MORPH_CLOSE, ellipse(4))


def plate_mask(shape):
    x0, y0, x1, y1 = PLATE
    r = PLATE_RADIUS
    mask = np.zeros(shape, np.float32)
    cv2.rectangle(mask, (x0 + r, y0), (x1 - r, y1), 1, -1)
    cv2.rectangle(mask, (x0, y0 + r), (x1, y1 - r), 1, -1)
    for centre in ((x0 + r, y0 + r), (x1 - r, y0 + r), (x0 + r, y1 - r), (x1 - r, y1 - r)):
        cv2.circle(mask, centre, r, 1, -1)
    return cv2.GaussianBlur(mask, (0, 0), 3)[..., None]


def simplify(master, scale, grow, gain):
    rgb, alpha = master[..., :3], master[..., 3]
    letters = letter_mask(rgb)

    # plate colour, sampled where there is neither a letter nor a trace
    lum = rgb @ np.array([.299, .587, .114], np.float32)
    local = cv2.morphologyEx(lum, cv2.MORPH_TOPHAT, ellipse(9))
    keep = ((local < .05) & (lum < .35) & (cv2.dilate(letters, ellipse(25)) == 0))
    k = keep.astype(np.float32) * (plate_mask(lum.shape)[..., 0] > .99)
    num = cv2.GaussianBlur(rgb * k[..., None], (0, 0), 40)
    den = cv2.GaussianBlur(k, (0, 0), 40)[..., None]
    plate = num / np.maximum(den, 1e-4)

    # letter colour, extended outwards so thickened and enlarged edges have one
    core = cv2.erode(letters, ellipse(3)).astype(np.float32)
    num = cv2.GaussianBlur(rgb * core[..., None], (0, 0), 12)
    den = cv2.GaussianBlur(core, (0, 0), 12)[..., None]
    colour = np.where(letters[..., None] > 0, rgb, num / np.maximum(den, 1e-4))
    colour = np.clip(colour * gain, 0, 1).astype(np.float32)

    # enlarge about the centre of the lettering, then thicken
    x0, y0, x1, y1 = LETTERS
    move = cv2.getRotationMatrix2D(((x0 + x1) / 2, (y0 + y1) / 2), 0, scale)
    size = (lum.shape[1], lum.shape[0])
    shape = cv2.warpAffine(letters.astype(np.float32), move, size)
    colour = cv2.warpAffine(colour, move, size, borderMode=cv2.BORDER_REPLICATE)
    if grow:
        shape = cv2.dilate(shape, ellipse(grow))
        colour = np.where(colour.sum(axis=2, keepdims=True) > .3, colour,
                          cv2.dilate(colour, ellipse(grow)))
    shape = cv2.GaussianBlur(shape, (0, 0), 1.6)[..., None]

    glow = cv2.GaussianBlur(shape[..., 0], (0, 0), 16)[..., None]
    out = plate + colour * glow * .25 * (1 - shape)
    out = out * (1 - shape) + colour * shape

    # leave the bezel, shadow and outside exactly as in the master
    inside = plate_mask(lum.shape)
    out = out * inside + rgb * (1 - inside)
    return np.dstack([np.clip(out, 0, 1), alpha]).astype(np.float32)


def brighten(master):
    rgb = master[..., :3]
    mask = cv2.GaussianBlur(letter_mask(rgb).astype(np.float32), (0, 0), 1)[..., None]
    lifted = np.clip(rgb * 1.10, 0, 1)
    halo = cv2.GaussianBlur(lifted * mask, (0, 0), 9) * .25
    out = rgb * (1 - mask) + lifted * mask
    out = 1 - (1 - out) * (1 - np.clip(halo, 0, 1))
    return np.dstack([np.clip(out, 0, 1), master[..., 3]]).astype(np.float32)


def downscale(image, n):
    p = image.copy()
    p[..., :3] *= p[..., 3:]        # premultiply
    p = cv2.resize(p, (n, n), interpolation=cv2.INTER_AREA)
    p[..., :3] /= np.maximum(p[..., 3:], 1e-4)
    return np.clip(p, 0, 1)


def save(image, n, directory, names):
    out = Image.fromarray((downscale(image, n) * 255 + .5).astype(np.uint8), 'RGBA')
    for name in names:
        assert Image.open(directory / name).size == (n, n), name
        out.save(directory / name, optimize=True)


def main(directory):
    master = Image.open(directory / 'icon_512x512@2x.png').convert('RGBA')
    assert master.size == (1024, 1024), 'the master must be 1024x1024'
    master = np.array(master, np.float32) / 255
    bright = brighten(master)
    for n, names in BRIGHT_FILES.items():
        save(bright, n, directory, names)
    for n, level in LEVELS.items():
        save(simplify(master, *level), n, directory, FILES[n])


if __name__ == '__main__':
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_SET)
