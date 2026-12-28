# RTL-SDR 频偏（ppm）测量

RTL-SDR 的 28.8 MHz 晶振廉价，频率误差通常在 ±20~100 ppm，直接使用会导致下变频中心频率偏移、解调失败。本目录用多种方法实测并交叉验证本机 dongle 的频偏。

**结论（2026-12-01 实测）：+37~+40 ppm（热态）**。后续全部实验的频偏预校正参数均以此为准，例如 `qpsk_exam/config.m` 的 `CFG.ppm = 37`。

## 方法与代码（`code/`）

| 脚本 | 方法 | 说明 |
|---|---|---|
| `scan_fm_stations.m` | 频段扫描 | 扫 87~108 MHz，列出各台强度与邻台间距，选出强且孤立的台作标定参考源 |
| `measure_ppm_fm.m` | FM 台标定法（推荐） | FM 广播电台载波锚定在高精度频率标准上，可当参考源：15 秒自动测出 ppm 并回填验证 |
| `measure_ppm_tone.m` | 单音法 | 书附录 A.3 的接收端复刻：PLUTO LO 433.55 MHz + 基带 +100 kHz 单音，RTL-SDR 收并测偏移 |
| `probe_tone2.m` / `diag_tone.m` | 单音法辅助探针 | 多频点一致性与 ISM 频段诊断 |
| `freq_offset_demo.py` | 原理验证（WSL/Python） | 复现书 A.3 核心算法：FFT 找峰、频偏折算 ppm，合成信号自测 |

## 结果图件（`figures/`）

- `method_triangulation.png`、`probe_consistency.png`：多频点三角测量与一致性验证
- `ppm_result_fc87.6MHz_final.png` 等：各参考台（87.6/92.4/433.65 MHz）标定结果
- `drift_curve.png`：开机热漂移曲线
- `fm_band_scan.png`：FM 频段扫描总览

运行日志存档在 `logs/`。
