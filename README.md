# RTL-SDR 学习与实验仓库

基于 RTL-SDR（RTL2832 + R820T2）与 MATLAB/Simulink 的软件无线电学习仓库，覆盖从硬件频偏标定、模拟调制解调到数字通信 QPSK 完整接收链路的系列实验。

Simulink 系列实验遵循 desktopSDR 教材 *Software Defined Radio using MATLAB & Simulink and the RTL-SDR*（第 2 版）的路线推进。环境分工：Windows 侧 MATLAB R2024a 负责 Simulink 仿真与 RTL-SDR 硬件接入（WinUSB 驱动 + RTL-SDR 支持包），WSL 侧 GNU Radio 与 Python 负责交叉验证。

## 仓库结构

| 目录 | 内容 | 主要入口 |
|---|---|---|
| [`qpsk_exam/`](qpsk_exam/) | 《通信系统建模与仿真》QPSK 现场考核实战包：Barker13×2 帧同步、RRC 匹配滤波、分段 CFO 补偿、解扰初相搜索，信号全自动解调（BER=0）。通用接口 `qpsk_exam('live', fc)`：中心频率/带宽/采样率全是入参，代码不写死任何频点 | `qpsk_exam.m`、`code/exam_live.m`、`run_exam.ps1` |
| [`ppm/`](ppm/) | RTL-SDR 晶振频偏（ppm）测量：FM 广播台标定法、单音法、频段扫描，实测 +37~+40 ppm | `code/measure_ppm_fm.m` |
| [`simulink/`](simulink/) | desktopSDR 书 Simulink 路线实验：`01_freq_offset` 频偏测量与校正、`02_rrc_matched` RRC 成形/匹配滤波、眼图、误码率 | 各子目录 `README.md` |
| [`fm/`](fm/) | FM 立体声广播解调与左右声道分离：共轭相乘法鉴频、Kaiser 窗 FIR 滤波器组、19/38 kHz 导频相干提取 | `matlab/run_fm_demod.m` |
| [`fm_iq_analysis/`](fm_iq_analysis/) | FM 广播复基带 IQ 信号的时域、频域与对称性分析 | `capture_fm_iq.m` → `analyze_fm_iq.m` |
| [`docs/`](docs/) | 设备参数与接收能力、RTL-SDR 插拔与 WSL 读取指南、学习路径 | — |

## 实验概览

**ppm 频偏标定（`ppm/`）**：RTL-SDR 的 28.8 MHz 晶振误差通常在 ±20~ +100 ppm。以 FM 广播电台载波为标准频率源，15 秒自动测出本机频偏并回填验证，多频点三角测量交叉验证。结论 +37~+40 ppm（热态），后续全部实验的 `ppm` 参数均以此为准。

**Simulink 教材实验（`simulink/`）**：第 1 课复现书附录 A.3 的频偏自动测量模型；第 2 课搭建 QPSK 基带链路，对比三种 RRC 滤波器配置（双侧成形+匹配 / 仅收端 / 仅发端）的误码率，验证匹配滤波的最优性与单边 RRC 的约 7% 误码地板，并整理了 AWGN 块噪声换算、ERC 延时等关键坑位记录。

**FM 立体声解调（`fm/`）**：按实验指导手册框图在 Simulink 中完成 FM 鉴频、导频提取与左右声道分离，输出立体声/L/R 三路音频与全套图件，报告含六问解答。

**FM 复基带 IQ 分析（`fm_iq_analysis/`）**：采集 103.9 MHz 广播台的复包络信号，分析时域波形、功率谱对称性与正交性，自动估计新设备的载波频偏。

**QPSK 现场考核（`qpsk_exam/`）**：完整 QPSK 接收实战包，已在 450/420/500 MHz 三代真实考核信号上全自动解出（含带频率扰动的提高难度信号，最佳 BER=0）。顶层通用接口 `qpsk_exam(mode, fc, ...)`：`live` 实收一条龙、`offline` 离线解调、`capture` 采集+静态分析、`plots` 出图、`scan` 频带扫描、`simcheck` 无硬件自检——中心频率、采样率、增益、时长全部是入参，带宽标定（占用/3dB/6dB/成形判别）与符号率推定（谱线法）各只有一份实现。帧同步、口令、帧长、条数、解扰初相全部自动从信号推断；历届信号用同一条命令只换 `fc`。代码导读与考核报告随本地副本分发，不入库。

## 环境要求

- MATLAB R2024a + Simulink + Communications Toolbox（`fm/` 实验另用到 DSP System Toolbox）
- RTL-SDR dongle：Windows 侧 WinUSB 驱动 + MATLAB RTL-SDR Support Package
- 交叉验证（可选）：WSL2 + Python（NumPy/Matplotlib）

## 数据说明

原始 IQ 录波与大型数据文件不随仓库分发（单文件最大 74 MB）：

- `fm/data/rtl_data.mat`（74 MB）与根目录 `data/` 下的原始录波未入库，可按 `docs/` 中的采集方法重新录制；
- `fm_iq_analysis/analyze_fm_iq.m` 在无实测数据时自动生成仿真 FM 复基带信号，克隆后可直接运行；
- `qpsk_exam/` 的考核信号录制文件（单份 244 MB）已移出仓库，重新采集入口 `qpsk_exam('live', fc)`；`qpsk_exam/tools/`（Zadig 二进制）、`qpsk_exam/docs/`（代码导读等中文文档）与 `qpsk_exam/report/`（考核报告）仅随本地副本分发，不入库。
