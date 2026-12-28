# RTL-SDR 设备参数与接收能力（联调参考）

> 用途：后续系统联调时的设备参数唯一参考。
> 设备定位：**RTL2832U + R820T 接收棒，只能收、不能发**。
> 标注约定：✅实测 = 2026-11-28 在本机现场探测（MATLAB `sdrinfo` + 属性越界校验）；其余为 R820T/RTL2832U 公开规格或本项目文档记录，联调中如遇矛盾以实测为准。

---

## 1. 设备身份

| 项目 | 值 | 来源 |
|---|---|---|
| 电台名称 | `Generic RTL2832U` | ✅ sdrinfo |
| 调谐器 | Rafael Micro **R820T**（非 T2） | ✅ sdrinfo |
| USB VID:PID | `0bda:2832` ↔ `0bda:2838`（同一根棒会漂移，脚本需两个都认） | ✅ usbipd list |
| RTL 晶振 | 28.8 MHz | ✅ sdrinfo |
| Tuner 晶振 | 28.8 MHz | ✅ sdrinfo |
| 采样模式 | Quadrature（零中频 I/Q） | ✅ sdrinfo |
| OffsetTuning | Disabled（未开偏置调谐，DC 尖峰就在中心频点） | ✅ sdrinfo |
| 电台地址 | `'0'`（MATLAB/pyrtlsdr 默认枚举第一台） | ✅ |
| 收发方向 | 只收 | 规格 |
| 接入方式 | ① Windows 直连（MATLAB RTL-SDR 支持包）；② usbipd-win 透传进 WSL（pyrtlsdr / GNU Radio） | 项目配置 |

⚠️ **设备独占**：同一时刻只能被一个句柄打开。Windows 侧（MATLAB）占着时 WSL 打不开，反之亦然。冲突时报 `LIBUSB_ERROR_BUSY (-6)`。排查见 [SDR插拔与WSL读取指南.md](SDR插拔与WSL读取指南.md)。

---

## 2. 接收能力（联调重点）

### 2.1 频率范围

| 项目 | 值 |
|---|---|
| 可收频率 | **24 ~ 1766 MHz**（R820T 规格） |
| 接口层上限 | 4.295 GHz（uint32 限制，实际仍受调谐器 1766 MHz 约束）✅ |
| 24 MHz 以下 | 直接收不可用。librtlsdr 有 direct sampling（Q 通道直采）模式可收 HF 0~24 MHz，本机**未验证**，仅作备选 |

**DC 尖峰**：零中频架构在中心频率处始终有一根 DC 分量尖峰。联调时目标信号**不要放在中心频点正中**——偏置几百 kHz 采样，软件端再数字下变频回来。

### 2.2 ADC 与动态范围

| 项目 | 值 |
|---|---|
| ADC | 8 bit I + 8 bit Q，**无符号**（原始字节 0~255） |
| 理论动态范围 | ≈48 dB，实际有效位约 7 bit |
| pyrtlsdr 读出 | `read_samples()` 返回 `(字节−127.5)/127.5` 的复数浮点 |
| 项目存档格式 | `.cf32`（complex64），工具 `PySDR_learn/00_tools/iq_io.py` |

推论：强信号易削顶、弱信号量化噪声大，**增益档位选择是联调的第一调参点**。

### 2.3 采样率

| 项目 | 值 |
|---|---|
| 合法区间（MATLAB 属性校验）✅ | **(225k, 300k] ∪ (900k, 3.2M]** Hz |
| 禁区 | **300 kS/s ~ 900 kS/s 之间不可用**（RTL2832 USB 带宽缺口，越界报错） |
| 本机实测稳定上限 | **2.4 MS/s**（USB 2.0 + usbipd 透传；再高会狂丢样，项目文档记录） |
| 常用取值 | 宽带默认 2.4 MS/s（`rtl_capture.py -s` 默认值）；窄带 250 kS/s |
| 实时带宽 | ≈ 采样率（复采样，无奈奎斯特折半） |

联调建议：需要 300k~900k 带宽的场景，用 1 MS/s 以上采样后软件抽取（decimate）得到。

### 2.4 增益

增益表 ✅（R820T 标准 29 级，dB）：

```
0.0  0.9  1.4  2.7  3.7  7.7  8.7  12.5  14.4  15.7
16.6 19.7 20.7 22.9 25.4 28.0 29.7 32.8  33.8  36.4
37.2 38.6 40.2 42.1 43.4 43.9 44.5 48.0  49.6
```

| 项目 | 值 |
|---|---|
| 总范围 | 0.0 ~ 49.6 dB |
| 控制方式 | AGC（`EnableTunerAGC=true`）或手动 |
| 表外值 | 会被驱动**吸附到最近表值**（如填 45 → 实际 44.5 dB） |
| 本机经验 ✅ | 室内弱信号 FM 用 45 dB（实际 44.5）手动增益 |

联调建议：**解调类实验优先手动增益**——AGC 引入的幅度起伏会污染需要稳定幅度的环节（相干解调、同步）；只在纯观测频谱时用 AGC。

### 2.5 频率精度与 ppm 校正

| 项目 | 值 |
|---|---|
| 本机频偏 ✅ | **+37 ppm（LO 偏高）**，三法收敛：USRP 精测 37、FM 台法 +37~+40（热态，冷启动约 +32 随热机爬升）、单音法扣除发端后一致 |
| 组合测量值（收本实验室 PLUTO） | −42.5 ppm @433.25 MHz、−41.9 ppm @433.65 MHz = δp_eff − δ_r = (−5) − (+37) |
| 发端（AD9361/TX 链）误差 | **≈ −5 ppm**（偏低；两个频点独立复现 −5.5/−4.9）。疑似 TX 基带音被采样率缩放（100k→~97.7k，比例≈2.048/2.000）或 AD9361 自身偏差 |
| 补偿接口 | MATLAB：`FrequencyCorrection`（ppm，只收 double 整数）；pyrtlsdr：`sdr.freq_correction`；命令行：`rtl_* -p` |
| 温漂 | 开机后前 ~10 分钟内漂移明显，**重要联调先热机 10 分钟** |

**填参规则：收 PLUTO 配对信号填 +42（含发端 −5 贡献）；收其他源（FM 台等）填 +37。**
单音法频率记账（RTL 调 LO、峰落 +100 kHz 干净区）：
`f_rtlsdr = RTL中心 + 实测峰位`，`ppm = (f_rtlsdr − 单音标称RF)/单音标称RF × 1e6`，
校正量 = −round(ppm)，回填验证峰应回到预期偏移 ±(bin/2 + ppm取整×fc)。

设置方向校验法：填入 ppm 后用已知频率信号（如 FM 台 87.6 MHz）复验，若偏差反而变大就取相反符号。ppm 数值联调前建议重测一次（方法见 `simulink/01_freq_offset/`）。

### 2.6 已知缺陷与杂散（本机实测教训）

| 缺陷 | 现象 | 对策 |
|---|---|---|
| 杂散锁定 ✅ | 92.4 MHz 频点实测锁到 **−900 kHz** 杂散 | 频偏测量/锁定必须做回填验证，不归零就换频点 |
| 邻道谱肩 ✅ | 邻台能量混入测量窗拉偏结果 | 谱质心测量把 blob 限制在峰 ±120 kHz 内 |
| DC 尖峰 | 中心频点恒有 DC 分量 | 目标信号偏置几百 kHz + 软件下变频 |
| IQ 不平衡 | 8-bit 直采镜像抑制有限 | 联调指标预留 ~30 dB 镜像抑制余量 |

---

## 3. 两套接入环境速查

### 3.1 WSL 侧（pyrtlsdr / GNU Radio）

```python
from rtlsdr import RtlSdr
sdr = RtlSdr()                          # 或 RtlSdr(device_index=0)
sdr.center_freq = 98e6                  # Hz
sdr.sample_rate  = 2.4e6                # Hz, ≤2.4 MS/s
sdr.gain         = 30                   # dB, 或 'auto'
sdr.freq_correction = 37                # ppm
samples = sdr.read_samples(256*1024)    # 复数浮点
sdr.close()                             # 必须关, 否则 BUSY -6
```

- 设备透传由 usbipd daemon 自动完成（插上后 ~10 s 内），插拔/PID 漂移/故障速查全部见 [SDR插拔与WSL读取指南.md](SDR插拔与WSL读取指南.md)
- 打开前确认内核 DVB 驱动未抢占（`blacklist-rtl2832.conf`）
- GNU Radio 3.10.9.2 已装，RTL-SDR Source 块参数与本节相同

### 3.2 Windows 侧（MATLAB R2024a，RTL-SDR 支持包）

探测命令（注意参数名是 **DeviceAddress**，不是 RadioAddress）✅：

```matlab
info = sdrinfo('DeviceAddress','0');   % 返回 §1 表中全部字段
```

`comm.SDRRTLReceiver` 属性全集 ✅（R2024a 实测）：

| 属性 | 说明 |
|---|---|
| `RadioAddress` | `'0'` |
| `CenterFrequency` | Hz，≤4.295e9 |
| `EnableTunerAGC` | 默认 true；手动增益时设 false |
| `TunerGain` | dB，AGC 开启时无效（有警告） |
| `SampleRate` | 合法区间见 §2.3 |
| `OutputDataType` | `'int16'`（默认）/ single / double |
| `SamplesPerFrame` | 默认 1024 |
| `FrequencyCorrection` | ppm 校正，见 §2.5 |
| `EnableBurstMode` / `NumFramesInBurst` | 突发模式 |

Simulink sdrrlib 块参数名与上面一一对应（对话框标签不同，块参数为 `Gain`/`ADCRate`/`FrameLength`/`CenterFrequency`/`FrequencyCorrection`/`OutputDataType`），详见学习进度记录。

---

## 4. 联调推荐参数组合（预置）

| 场景 | 中心频率 | 采样率 | 增益 | 备注 |
|---|---|---|---|---|
| FM 广播宽带观测 | 87.6 / 98 MHz | 2.4 MS/s | 30 dB 起调 | 98 MHz 已有实录样例 |
| FM 解调链路 | 目标台 | ≥1 MS/s | 手动 44.5 dB（室内弱信号 ✅） | 信号偏置中心几百 kHz |
| 频偏校准 | 87.6 MHz 参考台 | 2.4 MS/s | 手动，谱峰不削顶 | 谱质心限 ±120 kHz，回填验证 |
| ISM 遥控（keyfob） | 433.92 MHz | 1~2.4 MS/s | 手动从 30 dB 试起 | rtl_capture `-d keyfob` |

采集入口：`PySDR_learn/00_tools/rtl_capture.py`（参数 `-f -s -g -t -d -o`）。

## 5. 数据与文档资产

| 资产 | 位置 |
|---|---|
| 实录 IQ 样例（98 MHz / 2.4 MS/s / FM） | `data/rtl_98000000.0_2400000.0_fm_20261008_110625.cf32` |
| 频偏测量课程与结果 | `simulink/01_freq_offset/`（含 results/ 图谱） |
| 插拔/透传/故障速查 | [SDR插拔与WSL读取指南.md](SDR插拔与WSL读取指南.md) |
| 总体学习路线与硬件定位 | [SDR通信工程学习路径.md](SDR通信工程学习路径.md) |
