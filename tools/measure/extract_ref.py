#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""从参考录像重新切出 `_an/` 的 79 帧（240×240）。

`_an/` 是**参考素材**，不是临时文件：`tools/measure/*.py` 全部以它为基准，
`docs/FIXES.md` 里的所有实测数字也都出自它。所以它必须能从录像一条命令重放出来，
而不是靠"上次某个人手工切过"。

录像：英雄联盟客户端录屏（右键移动的落点标记，5.40s 起 79 帧）
    "C:/Users/86176/Videos/Captures/League of Legends (TM) Client 2026-11-15 13-34-18.mp4"

用法（项目根目录）：
    python tools/measure/extract_ref.py
"""
import os
import subprocess
import sys

FF = "C:/Users/86176/AppData/Roaming/bilibili/ffmpeg/ffmpeg.exe"
VIDEO = ("C:/Users/86176/Videos/Captures/"
         "League of Legends (TM) Client 2026-11-15 13-34-18.mp4")
OUT = "_an"

# 录像 2560 宽、我们截图 2400 宽 ⇒ 参考要 ×0.938 才同尺度。
# 这里切的是**原始像素**（240×240 @ 1:1），尺度换算在测量脚本里做。
#
# ⚠️ 裁剪偏移必须是 1720:400 —— 实测验证过：重切出来的 79 帧与仓库里的 `_an/`
#   **逐字节相同**（绿掩码 IoU = 1.0000，全图 meandiff = 0.0）。
#   早先按窗口中心反推成 1760:420，切出来的标记整个偏了 (40,20)，
#   绿掩码 IoU 掉到 0.09~0.20 却**像素数一个不差**（822/822、1053/1053…）——
#   只看「绿像素总数」的对照完全看不出这个错，这也是为什么量具里必须做平移对齐。
CROP = "240:240:1720:400"
START = 5.40
FPS = 30
N = 79


def main():
    global OUT
    if len(sys.argv) > 1:
        OUT = sys.argv[1]
    if not os.path.exists(FF):
        sys.exit("找不到 ffmpeg：%s" % FF)
    if not os.path.exists(VIDEO):
        sys.exit("找不到录像：%s" % VIDEO)
    os.makedirs(OUT, exist_ok=True)
    cmd = [FF, "-y", "-ss", "%.2f" % START, "-t", "%.2f" % (N / float(FPS)),
           "-i", VIDEO, "-vf", "fps=%d,crop=%s" % (FPS, CROP),
           "-q:v", "1", os.path.join(OUT, "a%03d.png")]
    print(" ".join(cmd))
    subprocess.run(cmd, check=True, capture_output=True)
    got = sorted(f for f in os.listdir(OUT) if f.startswith("a"))
    print("切出 %d 帧 → %s/" % (len(got), OUT))
    if len(got) < N:
        print("⚠️ 少于预期 %d 帧，检查 START/CROP" % N)


if __name__ == "__main__":
    main()
