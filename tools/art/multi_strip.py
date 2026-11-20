from PIL import Image, ImageChops, ImageDraw
import glob, os, sys

FRAMES = 'tools/art/pet_frames'
OUT = '_tmp_multi_strip.png'
H = 96
COLS = 20


def fast_matte(im):
    im = im.convert('RGBA')
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im


names = sys.argv[1:]
rows = []
for name in names:
    files = sorted(glob.glob(os.path.join(FRAMES, name, 'f*.png')))
    if not files:
        print('missing', name)
        continue
    step = max(1, len(files) // COLS)
    pick = files[::step][:COLS]
    tiles = []
    for i, f in enumerate(pick):
        im = fast_matte(Image.open(f))
        bb = im.getbbox()
        if not bb:
            continue
        im2 = im.crop(bb)
        w = max(1, int(im2.width * H / im2.height))
        tiles.append((i * step + 1, im2.resize((w, H), Image.LANCZOS)))
    rows.append((name, len(files), tiles))

tw = max(max(t[1].width for t in r[2]) for r in rows if r[2])
sheet = Image.new('RGBA', (COLS * tw, len(rows) * (H + 20)), (25, 35, 45, 255))
dr = ImageDraw.Draw(sheet)
for ri, (name, n, tiles) in enumerate(rows):
    y = ri * (H + 20)
    dr.text((2, y + 2), '%s (%d frames)' % (name, n), fill=(120, 255, 160, 255))
    for k, (idx, t) in enumerate(tiles):
        x = k * tw
        sheet.paste(t, (x, y + 18), t)
        dr.text((x + 1, y + 4), str(idx), fill=(255, 255, 0, 255))
sheet.convert('RGB').save(OUT)
print('saved', OUT, sheet.size)
