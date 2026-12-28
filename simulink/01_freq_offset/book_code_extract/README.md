# 书原版单音测量代码抓取（Appendix A.3）

来源：`<BOOK>\synch\rtlsdr_ppm\`（`<BOOK>` = `D:\Program Files\desktopSDR_supportFiles_v2_0__2021a`）

| 文件 | 角色 |
|---|---|
| `pluto_tx_ppm.slx` | 发射端：PLUTO 发一只频率精确已知的单音 |
| `rtlsdr_rx_ppm.slx` | 接收端：RTL-SDR 收单音 → FFT 找峰 → 折算 ppm |

抓取方式：.slx 本质是 zip，解包读 `simulink/systems/*.xml`（块与连线）和
`simulink/stateflow/chart_*.xml`（MATLAB Function 源码）。算法本体已存为
[find_peak_frequency.m](find_peak_frequency.m)。

## 1. 发射端 pluto_tx_ppm.slx —— 关键在"−20 kHz"

从 XML 抓到的真实结构（SID/参数均为模型原值）：

```
Constant 'Intended Centre        Constant '20kHz Offset'
Frequency (MHz)' = 433e6         Value = 20e3
        │ (SID 3)                     │ (SID 1)
        ▼                             ▼
      ┌───────────── Sum 'Subtract' (+-) ─────────────┐
      │                 = 433e6 − 20e3 = 432.98e6      │
      ▼                                               ▼
DSP Sine Wave '20kHz Sine Wave' ──▶ ADALM-Pluto Radio Transmitter
(SID 2, dspsrcs4/Sine Wave)         (SID 8, plutoradiolib/…Transmitter)
  in1: 数据端口（复基带波形）          in2: 中心频率端口 = 432.98e6
```

（Sine Wave 块的频率/采样率藏在掩码 UserData 里，XML 读不出；书正文 p.581 写明
**20 kHz @ 200 kHz 采样**，与常数名 '20kHz Offset' 一致。）

### 频率记账——为什么减 20 kHz

设 PLUTO 晶振误差 Δp、RTL 晶振误差 Δr（都定义为"实际 LO − 标称值"）：

```
PLUTO 实际 LO   = 433e6 − 20e3 + Δp
发射单音基带    = +20 kHz  →  空中单音 RF = 433e6 − 20e3 + Δp + 20e3 = 433e6 + Δp
RTL 实际 LO     = 433e6 + Δr
基带谱峰位置    = RF − LO = Δp − Δr          ← 恰好落在 0 Hz 附近！
```

**测到的 f_offset = Δp − Δr**：不是 RTL 单独的误差，而是"RTL 相对这台 PLUTO"的
误差差。这就是附录 A.3 放在《硬件设置》一章的用意——书后续实验里 RTL 全部用来收
PLUTO 发的信号，配对校准最实用。

**为什么要 −20 kHz 而不是直接发 0 Hz（直流载波）**：0 Hz 的单音就是直流，
会和 LO 泄漏的 DC 尖峰重叠，而且接收端"去 DC"步骤会把它一起削掉。把单音设计到
基带 ≈0 Hz 附近但避开 DC 线，再用去 DC 清掉泄漏尖峰，argmax 才可靠。
（实测复现：对"恰好 0 Hz 的单音"跑找峰算法，测出 +37158 Hz——信号被去 DC 吃掉，
找到的是噪声峰。）

## 2. 接收端 rtlsdr_rx_ppm.slx

```
Constant 433e6 ──────────────┐ (中心频率端口)
Constant 10 dB ──┐           │ (增益端口)
                 ▼           ▼
            RTL-SDR Receiver (o/p fs=2.4 MHz)
                 │
                 ▼
            FIR Decimation (2.4 MHz → 400 kHz, ÷6)
                 ├──────────▶ Spectrum Analyzer（眼看）
                 ▼
            Remove DC Component（书库块，第一级去 DC）
                 ▼
            [Frequency Offset Calculation] 子系统：
                 in ─┬─▶ Subtract(+-) ──▶ Find Peak Frequency (MATLAB Function) ──▶ out
                     │      ▲
                     └─▶ Mean┘（运行均值 → 第二级去 DC）
                 ▼
       ┌──▶ Display 'Calculated Frequency Offset (Hz)'
       └──▶ Divide (Inputs=/*) ◀── Constant 433e6 ── Gain = −1e-6
                 ▼  out = f_offset / (−1e-6 × fc) = −f_offset/(fc·10⁻⁶)
            Rounding 'round' ──▶ Display 'PPM Correction Required'
```

要点：
- **两级去 DC**：库块 Remove DC + 子系统内 Mean/Subtract 反馈。DC 尖峰（LO 泄漏）
  若不去掉，argmax 会永远锁在 0 Hz。
- **先抽取再 FFT**：bin 分辨率 = fs/NFFT = 400e3/8192 = **48.83 Hz**。若直接在
  2.4 MHz 上做 8192 点 FFT，bin = 293 Hz，粗 6 倍。
- **Divide 块 `Inputs = /*`**：端口 1 是除数、端口 2 是被除数，实现
  `out = in2/in1`；Gain −1e-6 同时完成"ppm↔Hz 换算"和"校正量取负号"。
- **round 后显示**：支持包的 FrequencyCorrection 参数只收整数 ppm
  （实测还要求 double 类型，传 single 会报错）。

## 3. 核心算法逐行（find_peak_frequency.m）

```matlab
nfft = 8192;  fs = 400e3;
delta_f = fs/nfft;               % 48.83 Hz/bin
fft_sig = fft(sig, nfft);        % N 点谱：bin k=1..N ↔ 频率 (k−1)·fs/N（1-based！）
fft_sig = fftshift(fft_sig);     % 重排为 [−fs/2 … 0 … +fs/2)
[~, max_idx] = max(fft_sig);     % max 对复数按 |·| 幅值比较 → 找单音谱线
offset_idx = max_idx − 1 − nfft/2;
freq_offset = offset_idx * delta_f;
```

映射推导：fftshift 后数组位置 j（1-based）对应频率
`(j − 1 − N/2)·fs/N`，所以 `offset_idx = max_idx − 1 − nfft/2`。
精度：argmax 误差 ≤ ±½bin ≈ **±24.4 Hz**（433 MHz 上 ≈ 0.06 ppm）。

## 4. 与本仓库自写实现的对照

| | 书原版（.slx 内 MATLAB Function） | python/freq_offset_demo.py `fft_peak_offset` | matlab/freq_offset_offline_demo.m `fft_peak` |
|---|---|---|---|
| 输入 | 每帧 4096 采样，FFT 补零到 8192 | 前 8192 采样（可多帧平均找峰） | 前 nfft 采样 |
| 去 DC | Remove DC 块 + Mean/Subtract（两级） | `x − x.mean()` | `x − mean(x)` |
| 找峰 | argmax\|X\| | 相同 | 相同 |
| 频率映射 | (k−1−N/2)·fs/N | 相同 | 相同 |
| 后处理 | Simulink 除法链 → round | 直接算 ppm | 直接算 ppm |

另：`matlab/make_freq_offset_model.m` 注入模型的 MATLAB Function = 书原码 + `sig−mean(sig)`（把两级去 DC 合并成一行）。

## 5. 复现书原版实验需要什么

- 一台 **ADALM-PLUTO**（发端）。书做法：两台电脑各开一个 MATLAB 实例，或一台电脑
  同时跑两个模型；PLUTO 与 RTL-SDR 天线对天线（桌面距离即可）。
- 注意发射频率合法合规（书 p.581 提醒），433 MHz ISM 频段常用。
- **没有 PLUTO 的替代**：本机已用 FM 广播台当参考源实测（ broadband 版，见
  ../README.md §4.2.1），测得 +37~40 ppm；区别只在估计器——单音用 argmax（精确），
  宽带 FM 台用长平均功率谱 + 功率重心（统计）。
