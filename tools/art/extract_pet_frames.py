"""
从 dsh-pet 的 webm 动画抽帧，供 build_pet_sprites.py 使用。

本机有**两处** pet 素材（都在 DSH 的 node_modules 里，不要去 GitHub 找）：

  A) dsh-plugin-wallpaper-engine-pet-link/assets/webm/
     —— 9 个 dshwe 专属动作（旧版 v1~v4 用的是这一套）
        通用-右侧螃蟹步 / 通用-左侧螃蟹步 / 侧边栏-蓄力准备往后拉 /
        侧边栏-后拉接疲态结束 / 吉祥物-跳抓眩晕落地起身 /
        彩蛋-侧边栏-半身转向踢腿 / 彩蛋-侧边栏-被弹飞 /
        彩蛋-侧边栏-落地 / 彩蛋-吉祥物-哈气

  B) dsh-pet/assets/webm/
     —— 官方完整动画库，100+ 个动作（v5 之后用这一套）
        待机呼吸休闲 / 原地左转奔跑 / 侧身急躁跑 / 开心小跑 /
        螃蟹走路 / 原地漂浮踏步 / 用鲸鱼尾巴拍打地面 / …

别的死路（别重走）：
  · Godot VideoStreamPlayer → headless 模式不支持 webm 导入
  · D:\\DSH\\ffmpeg.dll + ctypes → 打开文件返回 0x4F5250F8，ABI 不兼容
  · Python av / cv2 / imageio / moviepy → 本机全部未安装

ffmpeg 只有壁纸引擎插件自带的那一个能用：
  C:\\Users\\<user>\\.dsh-wallpaper-engine\\ffmpeg\\ffmpeg.exe

抽帧输出到 pet_frames/<动作名>/fNNN.png（640×360，**纯黑不透明背景**，
抠图在 build_pet_sprites.py 里做）。

用法：
  py tools/art/extract_pet_frames.py           # 抽 build_pet_sprites 要用的动作
  py tools/art/extract_pet_frames.py --all     # 抽官方库里全部动作（很慢，占几百 MB）
"""

import glob
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "pet_frames")

FPS = 12

# 少数动作要单独指定帧率。
# 「原地左转奔跑」的转身过程里，纯背面只有 6 帧 —— 12fps 下只剩 3 帧
# （f018..f020），做不出能用的循环；24fps 下是 f036..f041 共 6 帧。
# 该动作已不用于左右移动（生产用「侧身急躁跑」），只被 walk_up 的背面片段引用。
PER_ACTION_FPS = {
    "原地左转奔跑": 24,
}

HOME = os.path.expanduser("~")
PLUGIN_WEBM = os.path.join(
    HOME, ".dsh", "profiles", "desktop", "node_modules",
    "dsh-plugin-wallpaper-engine-pet-link", "assets", "webm")
OFFICIAL_WEBM = os.path.join(
    HOME, ".dsh", "profiles", "desktop", "node_modules",
    "dsh-pet", "assets", "webm")

# ffmpeg 候选路径（按优先级）
FFMPEG_CANDIDATES = [
    os.path.join(HOME, ".dsh-wallpaper-engine", "ffmpeg", "ffmpeg.exe"),
    os.path.join(HOME, "AppData", "Roaming", "bilibili", "ffmpeg", "ffmpeg.exe"),
]

# build_pet_sprites.py 需要的动作（默认只抽这些，省时间省磁盘）
NEEDED = [
    "待机呼吸休闲",      # 待机
    "原地左转奔跑",      # 向上走的背面帧（24fps，见 PER_ACTION_FPS）
    "侧身急躁跑",        # 左右移动
    "螃蟹走路",          # 向下移动
]


def find_ffmpeg():
    for p in FFMPEG_CANDIDATES:
        if os.path.exists(p):
            return p
    return None


def list_actions(want_all):
    """返回 [(webm 路径, 动作名)]。"""
    found = []
    if want_all:
        for d in (PLUGIN_WEBM, OFFICIAL_WEBM):
            if not os.path.isdir(d):
                continue
            for f in sorted(glob.glob(os.path.join(d, "*.webm"))):
                found.append((f, os.path.splitext(os.path.basename(f))[0]))
        return found

    # 只抽需要的：先在插件目录找，再在官方目录找
    for name in NEEDED:
        hit = None
        for d in (OFFICIAL_WEBM, PLUGIN_WEBM):
            p = os.path.join(d, name + ".webm")
            if os.path.exists(p):
                hit = p
                break
        if hit is None:
            # 名字可能带 -dshwe 后缀
            for d in (PLUGIN_WEBM, OFFICIAL_WEBM):
                p = os.path.join(d, name + "-dshwe.webm")
                if os.path.exists(p):
                    hit = p
                    break
        if hit:
            found.append((hit, name))
        else:
            print("  !! 找不到动作：%s" % name)
    return found


def main():
    want_all = "--all" in sys.argv

    ff = find_ffmpeg()
    if ff is None:
        print("!! 找不到 ffmpeg。候选路径都试过了：")
        for p in FFMPEG_CANDIDATES:
            print("   ", p)
        return 1
    print("ffmpeg:", ff)

    actions = list_actions(want_all)
    if not actions:
        print("!! 没有可抽的动作。检查 DSH 里是否装了 dsh-pet 插件。")
        return 1
    print("找到 %d 个动作" % len(actions))
    print()

    os.makedirs(OUT, exist_ok=True)
    failed = []
    for path, name in actions:
        dst = os.path.join(OUT, name)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        os.makedirs(dst)
        fps = PER_ACTION_FPS.get(name, FPS)
        cmd = [ff, "-y", "-i", path, "-vf", "fps=%d" % fps,
               "-pix_fmt", "rgba", os.path.join(dst, "f%03d.png")]
        r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        n = len(glob.glob(os.path.join(dst, "f*.png")))
        status = "OK" if r.returncode == 0 and n > 0 else "FAIL"
        if status == "FAIL":
            failed.append(name)
        print("  %-28s %4d 帧 @%dfps  %s" % (name, n, fps, status))

    print()
    print("输出目录：", OUT)
    if failed:
        print("失败：", ", ".join(failed))
        return 1
    print("下一步：py tools/art/build_pet_sprites.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
