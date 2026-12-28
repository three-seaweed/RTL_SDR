# 02_rrc_matched：RRC 成形/匹配滤波 · 眼图 · 误码率（2026-12-06）

参考模型：`D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\digital\simulation\pulse\RRC_matched.slx`
（QPSK 基带链路：Bernoulli 2bit/帧 → QPSK Gray(π/4) → Upsample R=10 → RRC 成形(β=0.25,101阶) → Gain(R) → RRC 匹配 → Scope；fs=100 MHz，Rs=10 MBaud）

## 内容（对应作业三项）
**最终实测结果（BER，离线逐位比对）**：

| Eb/N0 (dB) | QPSK 理论 | 情况1（成形+匹配） | 情况2（仅收端） | 情况3（仅发端） |
|---|---|---|---|---|
| 0 | 7.83×10⁻² | 7.93×10⁻² | 0.3154 | 0.3160 |
| 2 | 3.75×10⁻² | 3.76×10⁻² | 0.2757 | 0.2743 |
| 4 | 1.25×10⁻² | 1.28×10⁻² | 0.2258 | 0.2250 |
| 6 | 2.39×10⁻³ | 2.58×10⁻³ | 0.1719 | 0.1726 |
| 8 | 1.91×10⁻⁴ | 1.78×10⁻⁴ | 0.1177 | 0.1187 |
| 10 | 3.87×10⁻⁶ | 3.33×10⁻⁶（5 错/1.5e6 bit） | 0.06851 | 0.06851 |

- 情况1 全程贴理论（匹配滤波对最佳）；情况2/3 因单边 RRC 的符号级 ISI（相邻符号 ±6%·h0，合成 rms 12.5%，眼张开 ~75%）出现 **~7% 误码地板**（10 dB 实测 6.85%，与 Q(1.5)≈6.7% 吻合）。
- **情况2 ≈ 情况3（BER 曲线重合，10 dB 错误数仅差 2）**——信号域等价 + Eb/N0 公平口径下判决统计相同；"收端无限带 → 噪声大 8 倍"的直觉被 Eb/N0 功率口径折算抵消（情况2 注入功率 10 W vs 情况3 1 W）。

1. **三种滤波器配置**（`models/RRC_case1~3.slx`）：情况1 原架构（双滤波器）；情况2 删 Pulse Shaping Filter I/Q（Upsample 直连 Gain）；情况3 删 Matched Filte r I/Q（Gain 直连输出）。A/B 两点挂 To Workspace（A=成形级输出，B=收端输出）。
2. **A 点频谱 + B 点眼图**（`figures/spec_*.png, eye_*.png`）：实信号 pwelch 必须加 `'centered'` 出双边谱；眼图由 B 点数据按 2 符号窗叠加 300 条迹线。
3. **误码仪**（`models/BER_case1~3.slx`）：I/Q 合复数 →（成形）→ Gain → AWGN(Eb/No 模式, SignalPower 实测 1/10/1 W) →（匹配）→ Downsample(R,phase0) → Downsample(2,phase1)[每帧 1 符号，保证解调比特帧与发端帧同构] → QPSK Demod(Bit,Gray,π/4) → Error Rate Calculation。

## 关键坑（勿重犯）
- **comm AWGN 块解释执行模式按 SamplesPerSymbol 属性换算噪声方差**（默认 1 → 噪声小 R 倍 = +10 dB 偏移）；设 `SamplesPerSymbol='R'` 后 0 dB 实测方差 4.97 ≈ 理论 5.0。SymbolPeriod 在解释模式下不生效。
- **sim() 在函数里报"无法创建变量 tout/静态工作区"**——函数内必须 ，再取 。
- **ERC 块接收延时为帧粒度**，与解调 2 符号/帧输出的比特流存在半帧奇偏移，任何 st_delay 都对不齐（BER 恒 0.5）→ 弃用 ERC，改 txlog/rxlog 双路捕获 + 离线按标定 lag 逐位比对（lag: 23/13/13 bit，无噪验证 0 误码）。
- 延时标定必须无噪短仿真扫 lag；flatten 比特流时 squeeze+转置方向守卫（无守卫会整流错位误判 0.5）。

- **ERC 对帧输入的接收延时是帧粒度**；解调器以 2 符号/帧输入时输出比特流相对发端有半帧（奇数比特）偏移，st_delay 任何取值都对不齐（BER 恒 0.5）——加一级 Downsample(2,phase1) 让解调每帧收 1 符号后，帧延时为整数（case1=11，case2/3=6），ERC 正常。
- 延时标定必须**无噪短仿真 + 扫描 st_delay 找 BER=0**，不能只信理论链计算。
- 标定自洽检查：每级 101 阶滤波器群延时 50 采样 = 5 符号 = 5 帧。
- A 点平均功率：情况1/3 ≈ 1.0 W，情况2 = 10 W（Gain=R 直接作用于冲激、占空 1/R）。
- 后台跑 MATLAB 必须 `powershell Start-Process` 脱离 WSL 会话；`-batch ... &` 内嵌后台会随会话被杀。

## 复现
```bash
matlab.exe -batch "cd('C:\Users\28624\sdr_work\rrc_lab'); build_models"  # 生成 6 个模型（含延时标定）
matlab.exe -batch "cd('C:\Users\28624\sdr_work\rrc_lab'); run_case(1)"       # 单案扫描（可 2 进程并行）
matlab.exe -batch "cd('C:\Users\28624\sdr_work\rrc_lab'); run_case(2); run_case(3)"
matlab.exe -batch "cd('C:\Users\28624\sdr_work\rrc_lab'); collect_ber"      # 汇总 ber_results + BER 曲线
```
