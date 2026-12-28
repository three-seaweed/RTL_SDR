# FM 广播复基带信号（IQ）分析

以 103.9 MHz FM 广播台实测复基带信号 x_L(t) = I(t) + jQ(t) 为对象，做时域波形、功率谱（含镜像对称性检查）分析，验证复包络模型与接收链路质量，并顺带标定新设备的载波频偏（Hz 与 ppm）。

## 流水线

| 步骤 | 脚本 | 说明 |
|---|---|---|
| 1. 采集 | `capture_fm_iq.m` | `comm.SDRRTLReceiver` 实测采集，手动增益从 45 dB 起自动降档直到削顶率 < 0.5%，存 `.mat` |
| 2. 分析 | `analyze_fm_iq.m` | 主分析脚本：支持 RTL-SDR 原始 uint8、float32/int16、`.mat` 等多种 IQ 格式；无实测数据时自动生成仿真复基带信号（L+R、19 kHz 导频、38 kHz L-R 加频偏），克隆即可运行；自动估计当前数据载波频偏 |
| 一键 | `run_fm_capture_analyze.m` / `run_analyze_only.m` | 采集-分析流水线运行器（经工作区变量 `IQ_FILE`/`IQ_FS` 传递数据） |
| 模型 | `build_fm_iq_simulink.m` | 程序化生成配套 Simulink 模型 |

## 交付物

- 报告：`FM广播复基带信号分析实验报告.docx` / `.pdf`
- 图件：`results/fig1_time_domain.png`、`fig2_psd_iq_xL.png`、`fig3_psd_symmetry.png`
- 实测数据：`results/fm_capture_103.9MHz.mat`
- 方法反思：`AI协同反思.docx` / `.pdf`
