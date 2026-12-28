#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
频偏测量原理验证脚本（WSL / Python 版）
======================================

复现 desktopSDR 书中 Appendix A.3 "RTL-SDR Frequency Error Correction" 的核心算法：
    1. 对基带复信号做 N 点 FFT
    2. fftshift 后找最大幅值的谱线位置
    3. 谱线位置 × 频率分辨率 = 频偏 f_offset (Hz)
    4. e_ppm = -f_offset / (fc × 10^-6)   （书式 A.1，负号 = "校正量"约定）

三种用法：
    python3 freq_offset_demo.py --synth                  # 合成已知频偏的信号自测
    python3 freq_offset_demo.py --mat <录音.mat>         # 分析书配套的 RTL-SDR 录音
    python3 freq_offset_demo.py --synth --ppm-test 1.9e3 # 模拟 1.9kHz 频偏并算 ppm

依赖：numpy（必需）；h5py（仅 --mat 需要，书录音为 MATLAB v7.3 = HDF5 格式）
"""

import argparse
import sys

import numpy as np

# 书配套录音的默认位置（WSL 视角）；在 Windows MATLAB 里对应
# D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\fm\rtlsdr_rx\rec_data\
BOOK_REC = ("/mnt/d/Program Files/desktopSDR_supportFiles_v2_0__2021a/"
            "fm/rtlsdr_rx/rec_data")


def fft_peak_offset(x: np.ndarray, fs: float, nfft: int = 8192,
                    avg_frames: int = 0) -> float:
    """书 rtlsdr_rx_ppm.slx 中 MATLAB Function 块的等价实现。

    x          : 复基带采样（一维）；长度 >= nfft（不足则补零）
    fs         : 采样率 Hz
    nfft       : FFT 长度，频率分辨率 = fs/nfft
    avg_frames : >0 时把 x 切成多帧做平均功率谱再找峰（对 FM 电台更稳）
    返回       : 峰值谱线相对 0Hz 的频偏（Hz，正值 = 峰在中心右侧）
    """
    x = np.asarray(x, dtype=np.complex128)
    x = x - x.mean()                       # 去 DC（书里用 Mean+Subtract 实现）
    if avg_frames > 1 and x.size >= nfft:
        n = (x.size // nfft) * nfft
        frames = x[:n].reshape(-1, nfft)[:avg_frames]
        spec = np.abs(np.fft.fftshift(np.fft.fft(frames, nfft, axis=1), axes=1)).mean(axis=0)
    else:
        spec = np.abs(np.fft.fftshift(np.fft.fft(x, nfft)))
    k = int(np.argmax(spec))               # max() 对复数按幅值比较，与 MATLAB 一致
    return (k - nfft // 2) * (fs / nfft)


def ascii_spectrum(x, fs, nfft, span_khz=300.0, width=70):
    """在显示范围内画 ASCII 频谱（每列取区间最大值，避免抽样漏掉峰）。"""
    x = np.asarray(x, dtype=np.complex128)
    x = x - x.mean()
    spec = np.abs(np.fft.fftshift(np.fft.fft(x, nfft)))
    f = (np.arange(nfft) - nfft // 2) * (fs / nfft)
    m = np.abs(f) <= span_khz * 1e3
    f, s = f[m], spec[m]
    nb = min(width, len(s))
    edges = np.linspace(0, len(s), nb + 1).astype(int)
    cols = np.array([s[a:b].max() for a, b in zip(edges[:-1], edges[1:])])
    cf = np.array([f[a:b][np.argmax(s[a:b])] for a, b in zip(edges[:-1], edges[1:])])
    peak = cols.max()
    lines = np.round(cols / peak * 18).astype(int)
    out = ["     Hz        |谱幅（相对峰值，18 格满格）"]
    for fi, li in zip(cf, lines):
        out.append(f"{fi/1e3:>9.2f} kHz |{'█' * li}")
    return "\n".join(out)


def fm_centroid_offset(frames, fs, nfft=4096, stride=4, thr_db=-15.0):
    """针对 FM 广播电台（宽带谱）的中心估计：长平均功率谱 + 功率重心。

    FM 电台不是单音，谱峰会随节目内容抖动（书里单音法直接 argmax 是精确的），
    但其长期平均谱大致对称于载波 → 取峰两侧 -15dB 范围内的功率重心即可稳定估计。
    frames : (n, L) 复 IQ 矩阵；返回 (重心频率 Hz, 峰值频率 Hz, 平均功率谱, 频轴)
    """
    frames = np.asarray(frames)
    P = np.zeros(nfft)
    for row in frames[::stride]:
        P += np.abs(np.fft.fftshift(np.fft.fft(row, nfft))) ** 2
    f = (np.arange(nfft) - nfft // 2) * (fs / nfft)
    k = int(np.argmax(P))
    thr = P.max() * 10 ** (thr_db / 10)
    lo = k
    while lo > 0 and P[lo - 1] > thr:
        lo -= 1
    hi = k
    while hi < nfft - 1 and P[hi + 1] > thr:
        hi += 1
    centroid = float(np.sum(f[lo:hi + 1] * P[lo:hi + 1]) / np.sum(P[lo:hi + 1]))
    return centroid, float(f[k]), P, f


# ---------------------------------------------------------------- 合成信号自测
def synth_demo(f_offset: float, fs: float = 2.4e6, nfft: int = 8192,
               snr_db: float = 20.0):
    """生成 exp(j2πf_off t) + 噪声，验证算法能否找回 f_offset。"""
    rng = np.random.default_rng(42)
    n = nfft * 8
    t = np.arange(n) / fs
    sig = np.exp(1j * 2 * np.pi * f_offset * t).astype(np.complex128)
    sig += rng.standard_normal(n) * 10 ** (-snr_db / 20) * np.exp(
        1j * rng.uniform(-np.pi, np.pi, n))
    est = fft_peak_offset(sig, fs, nfft, avg_frames=8)
    print(f"[合成自测] 设定频偏 = {f_offset:+10.2f} Hz "
          f"(fs={fs/1e6} MHz, NFFT={nfft}, 分辨率={fs/nfft:.2f} Hz)")
    print(f"[合成自测] 测得频偏 = {est:+10.2f} Hz   "
          f"误差 = {est - f_offset:+.2f} Hz（不超过 ±1 个 FFT bin）")
    print()
    print(ascii_spectrum(sig, fs, nfft, span_khz=min(
        5 * abs(f_offset) / 1e3 + 5, 100)))
    return est


# ---------------------------------------------------------------- 书录音分析
def load_book_mat(path: str):
    """从书配套 v7.3 .mat 里抠出 IQ 矩阵和采样率。

    书的 rtlsdr_save_data.slx 存的是 timeseries：
      数据 = #refs#/z   (nframes × frameLen, 结构体 real/imag float32)
      时间 = #refs#/p   (nframes × 1,  每帧起始时间)
    """
    import h5py
    with h5py.File(path, "r") as f:
        z = t = None
        def _visit(name, obj):
            nonlocal z, t
            if isinstance(obj, h5py.Dataset):
                if obj.dtype.names and "real" in obj.dtype.names and obj.size > 1e6:
                    z = np.array(obj).squeeze()
                elif obj.dtype == np.float64 and obj.size > 1000:
                    t = np.array(obj).squeeze()
        f.visititems(_visit)
        if z is None:
            raise RuntimeError("没找到 IQ 数据集（不是书格式的录音？）")
        iq = z["real"].astype(np.float32) + 1j * z["imag"].astype(np.float32)
        if t is not None and z.ndim == 2:
            fs = z.shape[1] / np.median(np.diff(t))
        else:
            fs = None
    return iq, fs


def mat_demo(path: str, fc_hz=None):
    iq, fs = load_book_mat(path)
    if fs is None:
        raise RuntimeError("无法从时间轴推断采样率")
    nfft = min(4096, iq.shape[1])
    name = path.split("/")[-1]

    # 方法 1：书的单音法（短窗 FFT argmax）——对宽带 FM 台会抖动
    est_peak = fft_peak_offset(iq[-64:].reshape(-1), fs, nfft, avg_frames=64)
    # 方法 2：长平均功率谱 + 功率重心 —— 对 FM 广播台更稳
    centroid, peak_long, P, f = fm_centroid_offset(iq[-512:], fs, nfft)

    print(f"[书录音] {name}")
    print(f"         数据 {iq.shape[0]} 帧 × {iq.shape[1]} 采样, "
          f"fs = {fs/1e3:.0f} kHz, NFFT = {nfft} (分辨率 {fs/nfft:.1f} Hz)")
    print(f"         单音法(书方法, 64 帧平均找峰) = {est_peak/1e3:+8.2f} kHz")
    print(f"         重心法(512 帧平均功率谱)     = {centroid/1e3:+8.2f} kHz")

    if "150kHzoffset" in name:
        resid = centroid - 150e3
        print(f"         该录音已知故意偏离电台 +150.000 kHz → "
              f"重心法残差 = {resid:+.0f} Hz")
        if fc_hz:
            print(f"         即录制设备的真实频偏 f_offset ≈ {resid:+.0f} Hz, "
                  f"折算 e_ppm = round({-resid/(fc_hz*1e-6):+.2f}) = "
                  f"{round(-resid/(fc_hz*1e-6)):+d} ppm @ fc={fc_hz/1e6:.0f} MHz")
    elif fc_hz:
        ppm = -centroid / (fc_hz * 1e-6)
        print(f"         按 fc = {fc_hz/1e6:.1f} MHz 折算, "
              f"建议校正量 e_ppm = round({ppm:.1f}) = {round(ppm):+d} ppm")

    # 用平均功率谱画 ASCII 图（拿最后 64 帧凑一张谱）
    print()
    print(ascii_spectrum(iq[-64:].reshape(-1), fs, nfft * 4, span_khz=400))
    return centroid


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser(description="RTL-SDR 频偏测量原理验证")
    ap.add_argument("--synth", action="store_true", help="合成已知频偏信号自测")
    ap.add_argument("--ppm-test", type=float, default=1900.0, metavar="HZ",
                    help="合成自测使用的频偏，单位 Hz（默认 1900）")
    ap.add_argument("--mat", metavar="FILE", default=None,
                    help="分析书配套录音 .mat（v7.3）")
    ap.add_argument("--fc", type=float, default=None, metavar="MHZ",
                    help="--mat 模式下用于折算 ppm 的载波频率（MHz）")
    args = ap.parse_args()

    if not (args.synth or args.mat):
        # 无参数：默认跑合成自测 + 若能找到书录音则顺带分析 150kHz 偏移那份
        args.synth = True
        import os
        cand = os.path.join(BOOK_REC, "wfm_stereo_150kHzoffset.mat")
        if os.path.exists(cand):
            args.mat = cand
            if args.fc is None:
                args.fc = 100.0

    if args.synth:
        synth_demo(args.ppm_test)

    if args.mat:
        try:
            mat_demo(args.mat, args.fc * 1e6 if args.fc else None)
        except ImportError:
            sys.exit("需要 h5py 才能读 MATLAB v7.3 录音：pip install --user h5py")
        except FileNotFoundError:
            sys.exit(f"找不到文件：{args.mat}")


if __name__ == "__main__":
    main()
