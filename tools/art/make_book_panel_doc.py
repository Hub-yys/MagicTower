"""把 tools/shot_book_panel.gd 出的全屏截图裁成 README 用的文档图。

为什么要单独一步：那张截图是 2400×1350 的整屏图，而 README 这一节要说明的
只是**右栏那两层容器**（书页格盘 + 道具袋）。左侧棋盘在上面别的小节已经有图，
重复出现只会让人找不清重点。

用法（Windows，Python 3 带 Pillow）：
    py tools/art/make_book_panel_doc.py

输入  MagicTower/_shot_bag_idle.png   （由 tools/shot_book_panel.gd 生成）
输出  MagicTower/docs/book_panel.png
"""
from PIL import Image

SRC = "_shot_bag_idle.png"
DST = "docs/book_panel.png"

# 右栏：书页格盘上沿 → 道具袋下沿（2400×1350 全屏坐标）
# 只裁右栏，所以左边的人物面板和棋盘都不会进来。
BOX = (1805, 100, 2400, 1330)

# 右栏本身是竖条（595×1230）。原样放进 README 会占满一屏，
# 所以按宽度 620 缩一次；620 也是截图里右栏在 1600 宽预览下的自然宽度。
OUT_W = 620


def main() -> None:
    im = Image.open(SRC)
    crop = im.crop(BOX)
    scale = OUT_W / float(crop.width)
    crop = crop.resize((OUT_W, int(round(crop.height * scale))), Image.LANCZOS)
    crop.save(DST, optimize=True)
    print("saved", DST, crop.size)


if __name__ == "__main__":
    main()
