from PIL import Image, ImageDraw
import glob, os, sys

FRAMES = 'tools/art/pet_frames'
NAME = sys.argv[1] if len(sys.argv) > 1 else '原地左转奔跑'
OUT = sys.argv[2] if len(sys.argv) > 2 else '_tmp_strip.png'
COLS = int(sys.argv[3]) if len(sys.argv) > 3 else 12

files = sorted(glob.glob(os.path.join(FRAMES, NAME, 'f*.png')))
print(NAME, len(files))

def fast_matte(im):
    from PIL import ImageChops
    im = im.convert('RGBA')
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im

tiles = []
for i, f in enumerate(files):
    im = fast_matte(Image.open(f))
    bb = im.getbbox()
    if not bb:
        continue
    im2 = im.crop(bb)
    h = 160
    w = max(1, int(im2.width * h / im2.height))
    tiles.append((i + 1, im2.resize((w, h), Image.LANCZOS)))

rows = (len(tiles) + COLS - 1) // COLS
tw = max(t[1].width for t in tiles)
sheet = Image.new('RGBA', (COLS * tw, rows * (160 + 18)), (25, 35, 45, 255))
dr = ImageDraw.Draw(sheet)
for k, (idx, t) in enumerate(tiles):
    x = (k % COLS) * tw
    y = (k // COLS) * (160 + 18)
    sheet.paste(t, (x, y + 16), t)
    dr.text((x + 2, y + 2), str(idx), fill=(255, 255, 0, 255))
sheet = sheet.convert('RGB')
sheet.save(OUT)
print('saved', OUT, sheet.size)
