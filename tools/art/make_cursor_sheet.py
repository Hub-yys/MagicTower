"""把「交叉双剑光标」与右键落点标记拼成一张 README 用的对照图。

用法（项目根目录）：
    PYTHONIOENCODING=utf-8 py -u tools/art/make_cursor_sheet.py

输入（先跑 scripts/_dev/_cursor_preview.gd 生成，位于 user:// 下）：
    preview_cursor.png               8 帧动画横排成一条（96*8 x 96）
    preview_cursor_4x.png            第 0 帧放大 4 倍（384x384）
    preview_marker_zoom.png          目标格放大 8 倍：落点标记成功态
    preview_marker_fail_zoom.png     目标格放大 8 倍：落点标记失败态

输出：docs/cursor_preview.png

⚠️ 第五十四轮改版：光标从「单张静态 64px 写实细剑」变成「96px / 8 帧 Q 版动画」。
   所以对照图必须同时给出**放大细节**和**整条动画帧**——
   只放一帧的话，README 读者完全看不出"这是会动的"。
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

PROJ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
USER_DIR = os.path.join(
    os.environ.get("APPDATA", ""), "Godot", "app_userdata", "深海魔塔 DeepSea Tower"
)
OUT = os.path.join(PROJ, "docs", "cursor_preview.png")

BG = (10, 32, 41)
HEAD = (168, 232, 240)
DIM = (110, 150, 162)
PAD = 24
TITLE_H = 46
COL_W = 900

FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyhbd.ttc",
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
]


def font(size):
    for p in FONT_CANDIDATES:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def load(name):
    p = os.path.join(USER_DIR, name)
    if not os.path.exists(p):
        print("MISSING", p)
        return None
    return Image.open(p).convert("RGB")


def fit(im, box_w, box_h):
    """等比缩放到能塞进 box，不放大。"""
    r = min(box_w / im.width, box_h / im.height, 1.0)
    if r >= 1.0:
        return im
    return im.resize((max(1, int(im.width * r)), max(1, int(im.height * r))), Image.LANCZOS)


def main():
    strip = load("preview_cursor.png")
    cursor = load("preview_cursor_4x.png")
    ok = load("preview_marker_zoom.png")
    fail = load("preview_marker_fail_zoom.png")
    if strip is None or cursor is None or ok is None or fail is None:
        print("请先跑：Godot --path . --script res://scripts/_dev/_cursor_preview.gd --resolution 1280x720")
        return 1

    f_head = font(20)
    f_note = font(16)

    # 帧条按整数倍放大，保持像素清晰（LANCZOS 会把 96px 的描边糊掉，
    # 而这张图的目的就是让人看清描边到底有多粗）。
    scale = max(1, COL_W // max(1, strip.width))
    strip_big = strip.resize((strip.width * scale, strip.height * scale), Image.NEAREST)

    cur = fit(cursor, COL_W, 480)
    okc = fit(ok, 420, 420)
    failc = fit(fail, 420, 420)

    blocks = [
        ("1) 交叉双剑光标 · 第 0 帧放大 4 倍（Q 版：短胖刃身 / 粗描边 / 大配重球）",
         cur, "刃身沿轴向劈成受光/背光两面 —— 整片同色看起来像筷子，一明一暗才像刀。"),
        ("2) 同一把剑的 8 帧动画（96px 原始尺寸，横排）",
         strip_big, "剪刀式开合 + 呼吸缩放 + 交叉点星芒；14fps 循环，首尾帧相接不跳。"),
        ("3) 右键落点标记 · 可达（放大）",
         okc, "四块大小各不相同的多边形：中央竖直箭 + 右下大弯刀 + 左上小弯刀 + 底部小箭头。"
              "坐标全部从实机录像的稳定帧里逐像素量出来（四块自身轮廓逐块 IoU 0.90~0.96；"
              "成品画到屏幕上再抠回来与录像同尺度对照 IoU 0.79，差的是描边把整体撑胖了一圈）；"
              "四块彼此分开、中心留孔；每块带浅色中脊，一条纯白亮带沿脊线由外端向内端流动。"),
        ("4) 右键落点标记 · 不可达（放大）",
         failc, "整组变红并短暂停留；失败态不画流动，否则“往里去”会被误读成寻路成功。"),
    ]

    total_h = PAD
    for _t, im, note in blocks:
        total_h += TITLE_H + im.height + (28 if note else 0) + PAD
    sheet = Image.new("RGB", (COL_W + PAD * 2, total_h), BG)
    d = ImageDraw.Draw(sheet)

    y = PAD
    for title, im, note in blocks:
        d.text((PAD, y), title, fill=HEAD, font=f_head)
        y += TITLE_H
        x = PAD + (COL_W - im.width) // 2
        sheet.paste(im, (x, y))
        y += im.height
        if note:
            d.text((PAD, y + 6), note, fill=DIM, font=f_note)
            y += 28
        y += PAD

    sheet.save(OUT)
    print("SHEET", OUT, sheet.size)
    return 0


if __name__ == "__main__":
    sys.exit(main())
