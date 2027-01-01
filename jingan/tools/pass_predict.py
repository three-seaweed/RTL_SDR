#!/usr/bin/env python
"""过境预报: 北邮站址, 双星 (JAMX01 / ASRTU-1).

用法 (sdr 环境):
    python pass_predict.py [起始YYYY-MM-DD] [天数]

默认从今天北京时 00:00 起预报 3 天. 只列最高仰角 >= 15 度的过境.
"""
import sys
from datetime import datetime, timedelta, timezone

import numpy as np
from sgp4.api import Satrec, jday

TLE_FILE = __file__.rsplit("/", 2)[0] + "/tle/satellites.txt"

# 北邮 (北京邮电大学本部): 39.9636N, 116.3571E, ~50 m
SITE_LAT, SITE_LON, SITE_ALT_KM = 39.9636, 116.3571, 50e-3
MIN_ELEV_DEG = 15.0
CST = timezone(timedelta(hours=8))


def load_sats():
    sats = {}
    name = None
    l1 = l2 = None
    for line in open(TLE_FILE, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line:
            continue
        if not line.startswith(("1 ", "2 ")):
            name = line
        elif line.startswith("1 "):
            l1 = line
        else:
            l2 = line
            sat = Satrec.twoline2rv(l1, l2)
            sats[sat.satnum] = (name.split("—")[0].strip(), sat)
    return sats


def main():
    sats = load_sats()
    print(f"已加载 {len(sats)} 颗星: " + ", ".join(n for n, _ in sats.values()))
    if len(sys.argv) > 1:
        start = datetime.strptime(sys.argv[1], "%Y-%m-%d").replace(tzinfo=CST)
        days = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    else:
        now = datetime.now(CST)
        start = now.replace(hour=0, minute=0, second=0, microsecond=0)
        days = 3

    # 预报窗口: 北京时 start 00:00 起 days 天
    t0 = start.timestamp()
    t1 = t0 + days * 86400
    step = 30.0
    ts = np.arange(t0, t1, step)

    for satnum, (name, sat) in sats.items():
        print(f"\n===== {name} (NORAD {satnum}) =====")
        jd, fr = _jdays(ts)
        e, r, v = sat.sgp4_array(jd, fr)
        gmst = sat.thetagst_array(jd, fr) if hasattr(sat, "thetagst_array") else None
        az, el = _azel(r, gmst, ts)
        above = el > MIN_ELEV_DEG
        # 找连续段
        i = 0
        found = 0
        while i < len(above):
            if above[i] and (i == 0 or not above[i - 1]):
                j = i
                while j + 1 < len(above) and above[j + 1]:
                    j += 1
                seg = slice(i, j + 1)
                k = np.argmax(el[seg])
                peak = el[seg][k]
                aos = datetime.fromtimestamp(ts[i], CST)
                los = datetime.fromtimestamp(ts[j], CST)
                tca = datetime.fromtimestamp(ts[i + k], CST)
                print(f"  AOS {aos:%m-%d %H:%M}  TCA {tca:%H:%M}  LOS {los:%m-%d %H:%M}  "
                      f"最高 {peak:4.1f}°  方位 A{az[seg][0]:3.0f}°→A{az[seg][k]:3.0f}°→A{az[seg][-1]:3.0f}°  "
                      f"时长 {int(ts[j]-ts[i])//60}m{int(ts[j]-ts[i])%60:02d}s")
                found += 1
                i = j + 1
            else:
                i += 1
        if not found:
            print("  (窗口内无 >=15° 过境)")


def _jdays(ts):
    """unix seconds -> (jd, fr) arrays for sgp4_array."""
    days = ts / 86400.0 + 2440587.5
    jd = np.floor(days)
    fr = days - jd
    return jd, fr


def _azel(r_teme, gmst, ts):
    """TEME position -> az/el at site (简化: 忽略极移/章动, 精度足够预报用)."""
    # GMST: 用简化公式
    d = ts / 86400.0
    t = (d - 10957.5) / 36525.0  # J2000 起儒略世纪 (J2000 = unix 天 10957.5)
    gmst_deg = (280.46061837 + 360.98564736629 * (d - 10957.5) + t * t * 0.000387933) % 360
    lon_rad = np.radians(SITE_LON)
    lat_rad = np.radians(SITE_LAT)
    # 站心 ENU
    g = np.radians(gmst_deg)  # 格林尼治恒星时: TEME->ECEF 只绕 g 旋转
    x, y, z = r_teme[:, 0], r_teme[:, 1], r_teme[:, 2]
    ecef_x = np.cos(g) * x + np.sin(g) * y
    ecef_y = -np.sin(g) * x + np.cos(g) * y
    ecef_z = z
    # 站心坐标 (WGS84 椭球)
    Re = 6378.137
    f = 1 / 298.257223563
    N = Re / np.sqrt(1 - f * (2 - f) * np.sin(lat_rad) ** 2)
    sx = N * np.cos(lat_rad) * np.cos(lon_rad)
    sy = N * np.cos(lat_rad) * np.sin(lon_rad)
    sz = N * (1 - f * (2 - f)) * np.sin(lat_rad)
    dx = ecef_x - sx
    dy = ecef_y - sy
    dz = ecef_z - sz
    # ENU 投影用站址经纬度, 与旋转角无关
    e = -np.sin(lon_rad) * dx + np.cos(lon_rad) * dy
    n = -np.sin(lat_rad) * np.cos(lon_rad) * dx - np.sin(lat_rad) * np.sin(lon_rad) * dy + np.cos(lat_rad) * dz
    u = np.cos(lat_rad) * np.cos(lon_rad) * dx + np.cos(lat_rad) * np.sin(lon_rad) * dy + np.sin(lat_rad) * dz
    rng = np.sqrt(e * e + n * n + u * u)
    el = np.degrees(np.arcsin(u / rng))
    az = np.degrees(np.arctan2(e, n)) % 360
    return az, el


if __name__ == "__main__":
    main()
