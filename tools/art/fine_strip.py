from PIL import Image, ImageChops, ImageDraw
import glob, os, sys

FRAMES = 'tools/art/pet_frames'
H = 150
COLS = 16


def fast_matte(im):
    im = im.convert('RGBA')
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im


name = sys.argv[1]
start = int(sys.argv[2]) if len(sys.argv) > 2 else 1
count = int(sys.argv[3]) if len(sys.argv) > 3 else 48
out = sys.argv[4] if len(sys.argv) > 4 else '_tmp_fine.png'

files = sorted(glob.glob(os.path.join(FRAMES, name, 'f*.png')))
pick = files[start - 1:start - 1 + count]
tiles = []
for i, f in enumerate(pick):
    im = fast_matte(Image.open(f))
    bb = im.getbbox()
    if not bb:
        continue
    im2 = im.crop(bb)
    w = max(1, int(im2.width * H / im2.height))
    tiles.append((start + i, im2.resize((w, H), Image.LANCZOS)))

rows = (len(tiles) + COLS - 1) // COLS
tw = max(t[1].width for t in tiles)
sheet = Image.new('RGBA', (COLS * tw, rows * (H + 18)), (25, 35, 45, 255))
dr = ImageDraw.Draw(sheet)
for k, (idx, t) in enumerate(tiles):
    x = (k % COLS) * tw
    y = (k // COLS) * (H + 18)
    sheet.paste(t, (x, y + 16), t)
    dr.text((x + 2, y + 2), str(idx), fill=(255, 255, 0, 255))
sheet.convert('RGB').save(out)
print('saved', out, sheet.size)
