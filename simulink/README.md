# Simulink 学 RTL-SDR（desktopSDR 书学习笔记）

教材：*Software Defined Radio using MATLAB & Simulink and the RTL-SDR*（第 2 版）
+ 支持文件在 `D:\Program Files\desktopSDR_supportFiles_v2_0__2021a`（WSL 里是
`/mnt/d/Program Files/...`）。书 PDF 就在支持文件根目录。

环境分工：**Windows MATLAB 2024a** 跑 Simulink/接硬件（RTL-SDR 在 Windows 侧，
需 WinUSB 驱动 + RTL-SDR 支持包）；**WSL** 跑 GNU Radio 和 Python 做交叉验证。

## 课程进度

| # | 主题 | 书对应章节 | 状态 |
|---|------|-----------|------|
| 1 | [频偏测量与 ppm 校正](01_freq_offset/README.md) | ch3.5–3.8、ch5.5、附录 A.3 | ✅ 已完成讲解与脚本 |
| 2 | MATLAB/Simulink 基本功 + 复信号/复频谱/正交调制 | ch4、ch5 | 下一步 |
| 3 | AM 调制/解调 + PLL 与载波同步 | ch6、ch7（接收用 rec_data 回放） | |
| 4 | FM 理论系统化 + 全套 FM 接收机 | ch9–ch10 | 立体声部分已由积分点 4 完成 |
| 5 | 数字通信理论仿真（星座/RRC/眼图/三级同步/差分编码） | ch11 | RRC 成形/匹配·眼图·误码率已完成（[02_rrc_matched](02_rrc_matched/README.md)），其余待做 |
| 6 | QPSK 桌面收发实战（PLUTO 外控发射 + RTL-SDR 接收） | ch12 | |
| — | AM/PLUTO 发射 | ch8 | 被 PLUTO 支持包卡住，装包后解锁 |

支持文件目录 ↔ 章节：`spectrum/`=ch3、`matlab_simulink/`=ch4、`complex/`=ch5、
`am/`=ch6+8、`synch/`=ch7、`fm/`=ch9+10、`digital/`=ch11+12、
`rtlsdr_book_library/`=全书公用库、`audio_sources/`=信源 wav、`my_models/`=自留地。
每个 `rtlsdr_rx` 模型都配 `rec_data/*.mat`，可离线回放（发射机不是必需品）。

## 第 1 课产出（`01_freq_offset/`）

- `README.md` —— 原理、书中 `rtlsdr_rx_ppm.slx` 模型解剖、四条实操路线、实战记录
- `python/freq_offset_demo.py` —— WSL 无硬件验证（合成信号 + 书实录数据）
- `matlab/freq_offset_offline_demo.m` —— MATLAB 无硬件版
- `matlab/scan_fm_stations.m` —— 扫 FM 频段选标定参考台
- `matlab/measure_ppm_fm.m` —— FM 台标定法实测 ppm（全自动含回填验证）
- `matlab/make_freq_offset_model.m` —— 一键生成书 A.3 同款 Simulink 模型
- `results/` —— 实测图谱（频段扫描 + ppm 校正前后对比）

**本机实测结论（2026-11-27）**：R820T dongle 校正量 **+37~+40 ppm**（热态），
参考台 87.6 MHz，室内 45 dB 增益；详见第 1 课 README §4.2.1。
从 WSL 调 Windows MATLAB 的命令模板也记录在该节。

## 注意

- 书模型首次打开若弹 "MISSING DIRECTORIES"，先在 MATLAB 里
  `addpath(genpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a')); savepath;`
- RTL-SDR 有效采样率只有两段：225.001–300.001 kHz 和 900.001 kHz–3.2 MHz。
