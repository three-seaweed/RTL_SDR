#!/usr/bin/env python3
"""信道提取: rtl_sdr 宽录 uint8 IQ → 目标信道 wav
  --mode if12k : 12kHz 实中频 wav (ASRTU-1 BPSK → ASRTU1_Demod_CQt)
  --mode audio : 正交鉴频 FM 音频 wav (JAMX01 SSTV)

多普勒预校正 (2026-10-08 加入, 仿真验证: ±8.5kHz 全摆幅下 SSTV 可解):
  --doppler-auto           数据驱动: 复基带谱质心跟踪 fd(t), 混频补偿后再鉴频
  --doppler --tle F --sat NAME --pass-start "YYYY-MM-DD HH:MM:SS"
                           TLE 推算 fd(t) (站址北邮), 更稳 (弱信号时质心会跟飞)

用法:
  python chan_extract.py rec_000.bin --center 435700000 --target 435175000 \
      --mode audio --doppler-auto --out jamx.wav
"""
import argparse
import wave

import numpy as np
from scipy.signal import resample_poly


def spectral_centroid_track(z48, fs=48000, half_win=10000.0):
    """0.25s 步进谱质心 → fd(t) (Hz), 中值+低通平滑"""
    hop = fs // 4
    nseg = len(z48) // hop
    fds = np.zeros(nseg)
    nfft = 4096
    f = np.fft.fftshift(np.fft.fftfreq(nfft, 1 / fs))
    m = np.abs(f) < half_win
    for i in range(nseg):
        seg = z48[i * hop:i * hop + nfft]
        if len(seg) < nfft:
            break
        P = np.abs(np.fft.fftshift(np.fft.fft(seg * np.hanning(nfft)))) ** 2
        fds[i] = (P[m] * f[m]).sum() / (P[m].sum() + 1e-12)
    # 中值滤波 (5 点 = 1.25s) 去野值
    from scipy.signal import medfilt
    fds = medfilt(fds, 5)
    # 2s 低通平滑
    from scipy.signal import butter, sosfiltfilt
    try:
        sos = butter(2, 0.5, 'lp', fs=4, output='sos')  # 0.5Hz @ 4Hz 采样率
        fds = sosfiltfilt(sos, fds)
    except Exception:
        pass
    return fds, hop / fs  # 每点代表 fd(t_i * hop/fs)


def tle_doppler(tle_file, sat_name, t0_local, times_sec, site=(39.9636, 116.3571, 60.0)):
    """sgp4 距离差分 → fd(t) Hz (接收多普勒, 含符号)"""
    from sgp4.api import Satrec, jday
    import datetime, zoneinfo
    sats = {}
    name = None
    for line in open(tle_file):
        if line.startswith('1 ') and name:
            sats[name.lower()] = [line]
        elif line.startswith('2 ') and name and len(sats.get(name.lower(), [])) == 1:
            sats[name.lower()].append(line)
        elif line.strip() and not line.startswith(('1 ', '2 ', '#')):
            name = line.split('(')[0].strip()
    key = next((k for k in sats if sat_name.lower() in k), None)
    if not key:
        raise SystemExit(f'TLE 中找不到 {sat_name}, 可用: {list(sats)}')
    sat = Satrec.twoline2rv(*sats[key])
    tz = zoneinfo.ZoneInfo('Asia/Shanghai')
    base = datetime.datetime.strptime(t0_local, '%Y-%m-%d %H:%M:%S').replace(tzinfo=tz)
    fd = np.zeros(len(times_sec))
    def gd(tsec):
        # jday 需要 UTC (2026-10-08 修: 原先喂本地时间差8小时)
        t = (base + datetime.timedelta(seconds=float(tsec))).astimezone(datetime.timezone.utc)
        y, mo, d, H, M, S = t.year, t.month, t.day, t.hour, t.minute, t.second + t.microsecond * 1e-6
        jd, fr = jday(y, mo, d, H, M, S)
        e, r, v = sat.sgp4(jd, fr)
        if e != 0:
            raise SystemExit(f'sgp4 错误 {e} @ {t}')
        return r, v
    lat, lon, alt = np.radians(site[0]), np.radians(site[1]), site[2]
    Re = 6378137.0
    def site_ecf(tsec):
        gmst = (280.46061837 + 360.98564736629 * ((base.timestamp() + tsec) / 86400.0 + 2440587.5 - 2451545.0)) % 360
        g = np.radians(gmst)
        x = (Re + alt) * np.cos(lat) * np.cos(g + lon)
        y = (Re + alt) * np.cos(lat) * np.sin(g + lon)
        z = (Re + alt) * np.sin(lat)
        return np.array([x, y, z])
    # 1s 网格差分, 再插值到 times_sec
    grid = np.arange(0, times_sec[-1] + 2.0, 1.0)
    rng = np.zeros(len(grid))
    for i, tg in enumerate(grid):
        r, v = gd(tg)
        rng[i] = np.linalg.norm(np.array(r) * 1e3 - site_ecf(tg))
    rr = np.gradient(rng)  # m/s, 正=远离
    fd_grid = -rr / 299792458.0  # 接收频偏/载波频率 (接近为正)
    return np.interp(times_sec, grid, fd_grid)  # 乘 f_target 得 Hz, 由调用方


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("iqfile", help="rtl_sdr 原始 IQ 文件 (uint8 I/Q 交错)")
    ap.add_argument("--center", type=float, required=True, help="录制时中心频率 Hz")
    ap.add_argument("--target", type=float, required=True, help="目标信道频率 Hz")
    ap.add_argument("--mode", choices=["if12k", "audio"], default="if12k")
    ap.add_argument("--out", required=True, help="输出 WAV 文件")
    ap.add_argument("--rate", type=float, default=2.4e6, help="原始采样率 Hz")
    ap.add_argument("--out-rate", type=float, default=48000.0, help="输出采样率 Hz")
    ap.add_argument("--lpf-khz", type=float, default=None,
                    help="信道半带宽 kHz (默认: if12k 用 16, audio 用 40)")
    ap.add_argument("--doppler-auto", action="store_true",
                    help="数据驱动多普勒跟踪 (谱质心) 后再鉴频")
    ap.add_argument("--doppler", action="store_true", help="TLE 多普勒预校正")
    ap.add_argument("--tle", default="/home/shao/projects/SDR/jingan/tle/satellites.txt")
    ap.add_argument("--sat", default="JAMX01")
    ap.add_argument("--pass-start", default=None, help="本块首样本本地时间 'YYYY-MM-DD HH:MM:SS'")
    args = ap.parse_args()

    raw = np.fromfile(args.iqfile, dtype=np.uint8).astype(np.float32)
    n = (raw.size // 2) * 2
    iq = (raw[:n] - 127.5) / 127.5
    z = iq[0::2] + 1j * iq[1::2]
    print(f"读取 {z.size} 复采样, {z.size / args.rate:.1f} s")

    # 频移到零中频 (+ 可选 TLE 多普勒)
    t = np.arange(z.size, dtype=np.float64) / args.rate
    ph = 2 * np.pi * (args.target - args.center) * t
    if args.doppler:
        if not args.pass_start:
            raise SystemExit("--doppler 需要 --pass-start")
        tg = np.arange(0, z.size / args.rate, 1.0)
        fd_per_hz = tle_doppler(args.tle, args.sat, args.pass_start, tg)  # Δf/f
        fd_hz = np.interp(t, tg, fd_per_hz) * args.target
        ph = ph + 2 * np.pi * np.concatenate([[0], np.cumsum((fd_hz[1:] + fd_hz[:-1]) / 2 / args.rate)])
        print(f"TLE 多普勒: fd {fd_hz[0] / 1e3:+.2f}k → {fd_hz[-1] / 1e3:+.2f}k Hz")
    z = z * np.exp(-1j * ph).astype(np.complex64)

    # 抗混叠低通 + 抽取到 48 kS/s 复数
    half_bw = (args.lpf_khz or (16 if args.mode == "if12k" else 40)) * 1e3
    from math import gcd
    g = gcd(int(args.out_rate), int(args.rate))
    up, down = int(args.out_rate) // g, int(args.rate) // g
    z = resample_poly(z, up, down, window=("kaiser", 8.0))
    print(f"抽取: {args.rate/1e6:.2f} MS/s -> {args.out_rate/1e3:.0f} kS/s 复数 "
          f"(信道半带宽 {half_bw/1e3:.0f} kHz, 抽取后奈奎斯特 {args.out_rate/2/1e3:.0f} kHz)")

    if args.mode == "if12k":
        # 上变频到 +12 kHz 实数 IF
        t2 = np.arange(z.size, dtype=np.float64) / args.out_rate
        s = (z * np.exp(2j * np.pi * 12000.0 * t2)).real
        real = s.astype(np.float32)
    else:
        if args.doppler_auto:
            fds, dt = spectral_centroid_track(z, fs=int(args.out_rate))
            tt = np.arange(len(fds)) * dt
            fd_i = np.interp(np.arange(z.size) / args.out_rate, tt, fds)
            corr = 2 * np.pi * np.concatenate([[0], np.cumsum((fd_i[1:] + fd_i[:-1]) / 2 / args.out_rate)])
            z = z * np.exp(-1j * corr).astype(np.complex64)
            print(f"自动多普勒: fd {fds[0]:+.0f} → {fds[-1]:+.0f} Hz (已补偿)")
        ph = np.angle(z[1:] * np.conj(z[:-1]))
        audio = ph / (2 * np.pi) * args.out_rate
        audio = audio - audio.mean()  # 去残余直流
        real = audio

    peak = np.abs(real).max()
    if peak > 0:
        real = real / peak * 0.89
    pcm = (real * 32767).astype("<i2")

    with wave.open(args.out, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(args.out_rate))
        w.writeframes(pcm.tobytes())
    print(f"写出 {args.out}: {len(pcm)} 采样, {len(pcm) / args.out_rate:.1f} s, 模式 {args.mode}")


if __name__ == "__main__":
    main()
