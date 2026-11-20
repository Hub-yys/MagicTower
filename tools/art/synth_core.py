# -*- coding: utf-8 -*-
"""synth_core —— 纯 Python 音频合成引擎（无 numpy / 无外部编码器）。

为什么自己写：
  本机只有 Python 3.11 + wave/struct/math，没有 ffmpeg/sox/lame，也没有 numpy。
  项目资产全部程序化生成（和 assets/sprites 一样），音乐同理。

设计约束（都是踩过 / 想清楚的坑）：
  1) **只有 array('d') 浮点缓冲**：numpy 不存在，list 太慢，array('h') 会在混音中途
     累积钳位误差。全程浮点相加，只在最后一次性量化成 16bit。
  2) **环形混响**：混响尾巴绕回缓冲区开头，这样整首曲子首尾天然无缝，导出时不需要
     交叉淡入淡出，也就不会在循环点产生"呼吸"。
  3) **尾巴折叠**：曲子最后几秒的音符会越过缓冲区末尾。先在「长度 + 尾巴」的缓冲里
     写，混完后把尾巴折回开头（fold_tail），循环点因此连续。
  4) **每音符只在自己占用的时间片内循环**：整首逐样本跑全量加法在纯 Python 里是
     几亿次操作。按音符切片后总运算量降一个数量级（实测 60 秒 3 声部 = 2.8 秒）。
  5) 采样率统一 22050Hz 单声道 16bit。最高谐波约 5.6kHz，22.05k 有足够余量；
     单声道对 BGM 完全够用，体积减半。
"""

import array
import math
import os
import wave

RATE = 22050          # 采样率（全项目统一，改动需同步 docs/AUDIO.md）
TAU = 2.0 * math.pi


# ============================================================ 缓冲

class Buf(object):
    """浮点单声道缓冲。加性混音，最后统一量化。"""

    __slots__ = ("n", "d")

    def __init__(self, n):
        self.n = int(n)
        # array('d', bytes(8*n)) 比 array('d', [0.0]*n) 快且省内存
        self.d = array.array("d", bytes(8 * self.n))

    def peak(self):
        p = 0.0
        d = self.d
        for i in range(self.n):
            av = d[i] if d[i] >= 0.0 else -d[i]
            if av > p:
                p = av
        return p

    def rms(self):
        s = 0.0
        d = self.d
        for i in range(self.n):
            s += d[i] * d[i]
        return math.sqrt(s / max(1, self.n))

    def scale(self, g):
        d = self.d
        for i in range(self.n):
            d[i] *= g


def fold_tail(buf, length):
    """把 length 之后的内容折回开头 —— 让循环点连续。"""
    if length >= buf.n:
        return
    d = buf.d
    for i in range(length, buf.n):
        d[i - length] += d[i]
    buf.d = d[:length]
    buf.n = length


# ============================================================ 包络

def env_adsr(i, dur_samples, a, d, s, r):
    """ADSR 包络。i 是从音符起点算起的样本序号。"""
    ai = int(a * RATE)
    di = int(d * RATE)
    ri = int(r * RATE)
    if i < ai:
        return i / ai if ai > 0 else 1.0
    if i < ai + di:
        ratio = (i - ai) / di if di > 0 else 1.0
        return 1.0 + (s - 1.0) * ratio
    if i < dur_samples:
        return s
    j = i - dur_samples
    if j < ri:
        return s * (1.0 - j / ri)
    return 0.0


# ============================================================ 音色

_HARMS = {
    # 圆润 —— pad / 低音
    "soft": [(1.0, 1.0), (2.0, 0.30), (3.0, 0.12)],
    # 明亮 —— 琶音主奏（钟琴感）
    "bell": [(1.0, 1.0), (2.0, 0.55), (3.0, 0.33), (4.2, 0.16), (5.4, 0.09)],
    # 簧片 —— 中层旋律
    "reed": [(1.0, 1.0), (3.0, 0.46), (5.0, 0.24), (7.0, 0.12)],
    # 纯次低频
    "sub": [(1.0, 1.0)],
    # 拨弦 —— 紧张感
    "pluck": [(1.0, 1.0), (2.0, 0.34), (3.0, 0.18), (6.0, 0.07)],
}


def tone(buf, t0, dur, freq, amp, kind="soft", attack=0.012, decay=0.10,
         sustain=0.62, release=0.22, detune=0.0):
    """往 buf 里叠加一个音符（加性）。

    t0/dur 单位秒；detune 单位音分（chord-sensitive 微失谐用来做合唱感）。
    """
    if freq <= 0.0 or amp <= 0.0:
        return
    f = freq * (2.0 ** (detune / 1200.0))
    dur_s = int(dur * RATE)
    rel_s = int(release * RATE)
    total = dur_s + rel_s
    start = int(t0 * RATE)
    if start >= buf.n:
        return
    total = min(total, buf.n - start)

    harm = _HARMS.get(kind, _HARMS["soft"])
    # 去掉超过奈奎斯特的谐波（f*m < RATE/2），否则会折叠成刺耳混叠
    incs = [(TAU * f * m / RATE, a) for m, a in harm if f * m < RATE * 0.46]
    if not incs:
        return

    d = buf.d
    n = buf.n
    # bell/pluck 额外叠一层指数衰减，比纯 ADSR 更像真实打击
    exp_k = 0.0
    if kind in ("bell", "pluck"):
        exp_k = 4.2 / max(0.08, dur)

    for i in range(total):
        idx = start + i
        if idx >= n:
            break
        e = env_adsr(i, dur_s, attack, decay, sustain, release)
        if kind in ("bell", "pluck"):
            e *= math.exp(-exp_k * (i / float(RATE)))
        if e <= 1e-5:
            continue
        v = 0.0
        for inc, ha in incs:
            v += ha * math.sin(inc * i)
        d[idx] += v * e * amp


def chord(buf, t0, dur, freqs, amp, **kw):
    """一组音同时起（每个音分到 amp/len 的幅度，避免和弦比单音响太多）。"""
    if not freqs:
        return
    a = amp / math.sqrt(len(freqs))
    for f in freqs:
        tone(buf, t0, dur, f, a, **kw)


def glide(buf, t0, dur, f0, f1, amp, attack=0.25, release=0.5, curve=1.8,
          kind="soft"):
    """滑音（鲸歌）—— 相位累积实现，不能用 sin(inc*i)。"""
    if f0 <= 0.0 or f1 <= 0.0 or amp <= 0.0:
        return
    dur_s = int(dur * RATE)
    rel_s = int(release * RATE)
    total = dur_s + rel_s
    start = int(t0 * RATE)
    if start >= buf.n:
        return
    total = min(total, buf.n - start)
    d = buf.d
    n = buf.n
    harm = _HARMS.get(kind, _HARMS["soft"])
    phase = 0.0
    for i in range(total):
        idx = start + i
        if idx >= n:
            break
        frac = i / float(max(1, total))
        f = f0 + (f1 - f0) * (frac ** curve)
        phase += TAU * f / RATE
        e = env_adsr(i, dur_s, attack, dur / 3.0, 0.55, release)
        if e <= 1e-5:
            continue
        v = 0.0
        ph = phase
        for m, ha in harm:
            if f * m < RATE * 0.46:
                v += ha * math.sin(ph * m)
        d[idx] += v * e * amp


def noise(buf, t0, dur, amp, cutoff=3000.0, attack=0.004, release=0.08,
          seed=12345):
    """滤波白噪声（水声 / 撞击 / 沙沙）。

    用固定种子 LCG —— 同一个 SFX 每次生成必须逐字节一致，
    否则"重新生成资产"会让 verify 脚本的哈希断言永远红。
    """
    if amp <= 0.0:
        return
    dur_s = int(dur * RATE)
    rel_s = int(release * RATE)
    total = dur_s + rel_s
    start = int(t0 * RATE)
    if start >= buf.n:
        return
    total = min(total, buf.n - start)
    d = buf.d
    n = buf.n
    alpha = 1.0 - math.exp(-TAU * cutoff / RATE)
    st = seed & 0xFFFFFFFF
    lp = 0.0
    for i in range(total):
        idx = start + i
        if idx >= n:
            break
        st = (1103515245 * st + 12345) & 0x7FFFFFFF
        w = (st / 1073741823.5) - 1.0     # -1..1
        lp += alpha * (w - lp)
        e = env_adsr(i, dur_s, attack, dur * 0.5, 0.5, release)
        if e > 1e-5:
            d[idx] += lp * e * amp


# ============================================================ 效果

def lowpass(buf, cutoff_hz, passes=1):
    """一阶 IIR 低通 —— 把明亮音色压成"水下"质感。"""
    if cutoff_hz >= RATE * 0.45:
        return
    alpha = 1.0 - math.exp(-TAU * cutoff_hz / RATE)
    d = buf.d
    for _ in range(passes):
        prev = 0.0
        for i in range(buf.n):
            prev = prev + alpha * (d[i] - prev)
            d[i] = prev


def ring_reverb(buf, delay_s=0.073, decay=0.42, wet=0.34, taps=4):
    """环形延迟混响 —— 尾音绕回开头，保证首尾无缝。

    普通混响在缓冲区末尾被截断，循环播放时听感上"尾巴没了"；
    环形缓冲让最后一次回声从开头继续，循环点因此是连续的。
    """
    n = buf.n
    if n <= 0:
        return
    src = array.array("d", buf.d)   # 快照，避免边读边写
    d = buf.d
    delay = max(1, int(delay_s * RATE))
    for t in range(taps):
        off = delay * (t + 1)
        g = decay ** (t + 1) * wet
        if g < 1e-4:
            break
        for i in range(n):
            d[(i + off) % n] += src[i] * g


def soft_clip(buf, drive=1.15):
    """tanh 软限幅 —— 比硬钳位干净，避免爆音。"""
    d = buf.d
    inv = 1.0 / math.tanh(drive)
    for i in range(buf.n):
        d[i] = math.tanh(d[i] * drive) * inv


# ============================================================ 导出

def write_wav(path, buf, peak=0.89, fade_ms=3.0):
    """量化为 16bit 单声道 WAV。返回 (字节数, 峰值, RMS)。"""
    if peak > 0.0:
        p = buf.peak()
        if p > 1e-9:
            buf.scale(peak / p)

    # 首尾各 fade_ms 微淡变：环形混响已保证连续性，
    # 这一步只压掉量化后 1LSB 台阶在循环点被听成咔嗒的可能。
    fade = int(RATE * fade_ms / 1000.0)
    d = buf.d
    for i in range(min(fade, buf.n)):
        d[i] *= i / float(fade)
        d[buf.n - 1 - i] *= i / float(fade)

    raw = bytearray(buf.n * 2)
    for i in range(buf.n):
        v = d[i]
        if v > 0.999:
            v = 0.999
        elif v < -0.999:
            v = -0.999
        iv = int(v * 32767.0)
        raw[i * 2] = iv & 0xFF
        raw[i * 2 + 1] = (iv >> 8) & 0xFF

    d0 = os.path.dirname(path)
    if d0 and not os.path.isdir(d0):
        os.makedirs(d0)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(bytes(raw))

    return os.path.getsize(path), buf.peak(), buf.rms()


# ============================================================ 音高

_NOTE_BASE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def hz(name):
    """音名转频率。'A4'=440, 'C5'=523.25, 'F#3'=185.00, 'Bb2'=116.54。"""
    if name == "-" or name == "":
        return 0.0
    s = name.strip()
    letter = s[0].upper()
    i = 1
    acc = 0
    while i < len(s) and s[i] in "#b":
        acc += 1 if s[i] == "#" else -1
        i += 1
    octave = int(s[i:])
    midi = (octave + 1) * 12 + _NOTE_BASE[letter] + acc
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def hzs(names):
    return [hz(n) for n in names if n and n != "-"]
