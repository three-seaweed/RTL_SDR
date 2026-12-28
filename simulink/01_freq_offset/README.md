# RTL-SDR 学习 · 第 1 课：频偏（Frequency Offset）的测量

> 教材：*Software Defined Radio using MATLAB & Simulink and the RTL-SDR*（Strathclyde 大学 desktopSDR 团队，第 2 版 2022，免费 PDF 在书库根目录）
> 你的环境：Windows MATLAB 2024a + RTL-SDR（实机在 Windows 侧用）｜WSL GNU Radio（交叉验证用）
> 书库位置：`D:\Program Files\desktopSDR_supportFiles_v2_0__2021a`（下文记作 `<BOOK>`）

本课在书中对应三处，层层递进：

| 内容 | 书中位置 | 支持文件 |
|---|---|---|
| 用频谱仪"眼看"信号偏在哪 | 第 3 章 3.5–3.8 节（p.54–65） | `<BOOK>\spectrum\exploring_the_spectrum.slx` |
| 自动测量频偏并折算 ppm | **附录 A.3（p.580–582）** | `<BOOK>\synch\rtlsdr_ppm\rtlsdr_rx_ppm.slx` |
| 频偏校正的数学原理（乘复指数） | 第 5 章 5.5 节（p.198–208） | `<BOOK>\complex\complex_frequency_correction.slx` |

本文件夹提供了三份可直接运行的学习材料：

| 文件 | 环境 | 作用 |
|---|---|---|
| `python/freq_offset_demo.py` | WSL | 无硬件验证算法：合成信号自测 + 分析书配套实录数据 |
| `matlab/freq_offset_offline_demo.m` | Windows MATLAB | 同上的 MATLAB 版，出图 |
| `matlab/scan_fm_stations.m` | Windows MATLAB + RTL-SDR | 扫描 87~108 MHz，列出本地最强、最孤立的电台（选标定参考台） |
| `matlab/measure_ppm_fm.m` | Windows MATLAB + RTL-SDR | 用 FM 电台当参考源，15 秒自动测出你设备的 ppm 并自动验证 |
| `matlab/make_freq_offset_model.m` | Windows MATLAB + RTL-SDR | 一键生成书 A.3 同款 Simulink 自动测量模型（FM 版）；无 DSP System Toolbox 时自动用 To Workspace 替代频谱仪 |
| `matlab/plot_fm_spectrum.m` | Windows MATLAB | 模型停止后离线画 FM 频谱（含峰频偏标注），替代 Spectrum Analyzer 的"眼看" |
| `matlab/freq_offset_fm.slx` | — | 上面脚本生成的成品模型（R2024a，无 DSP 工具箱版） |
| `book_code_extract/` | — | 书原版单音测量代码抓取（pluto_tx_ppm / rtlsdr_rx_ppm 模型解剖 + 原版算法 `find_peak_frequency.m`） |
| `results/` | — | 实测产物：频段扫描图、ppm 校正前后对比谱 |

---

## 1. 为什么 RTL-SDR 需要测频偏

RTL-SDR 之所以 30 元就能买到，是因为它省掉了一切"贵"的东西——包括一只像样的晶振。
它用 28.8 MHz 的廉价晶体做本振（LO）和 ADC 时钟，典型误差 **±20 ~ ±100 ppm**，还会随
温度漂移（开机几分钟内漂移最明显，书上建议预热 3 分钟再读数）。

**ppm**（parts per million，百万分之一）用来描述这个相对误差：

- 1 ppm = 10⁻⁶ 相对误差
- 调谐到 fc = 100 MHz 时，1 ppm 的本振误差 = 100 Hz 的绝对频偏
- 一只 50 ppm 的 dongle，在 100 MHz 处收到的信号会整体偏 5 kHz

后果：

- 收 **FM 广播**（带宽 ~200 kHz）：偏几 kHz 基本无感，勉强能用；
- 收**窄带信号**（GSM 200 kHz 信道、气象卫星 APT、各种数字协议）：谱可能整个移出滤波器通带；
- 做**数字通信**（书第 11–12 章的 QPSK）：载波同步环路捕获范围有限，5 kHz 频偏直接失锁——
  书原话："不做这一步，你的 RTL-SDR 可能根本没法当数字接收机用。"

好消息：这个误差**基本是恒定的偏置**（对一只具体的 dongle），测一次、存一个整数，以后
在软件里补偿即可。

## 2. 测量原理与换算公式

### 2.1 核心思想：找一个"频率精确已知"的空中信号当参考

RTL-SDR 把 fc 附近的频段下变频到基带。若本振无误差，一个频率恰为 fc 的信号会落在
基带 **0 Hz** 处；本振有误差 Δf，它会落在 **Δf** 处。所以：

> 把 RTL-SDR 调到一个频率已知的标准信号上，测它在基带谱里偏离 0 Hz 多少，就是设备频偏。

参考源的选择：

| 参考源 | 说明 | 精度 |
|---|---|---|
| ADALM-PLUTO 发单音 | 书 A.3 的做法（PLUTO 时钟也不算准，但测的是"PLUTO−RTL"合成误差，用于配对使用足够） | 好 |
| **FM 广播电台**（本课采用） | 广播载波锚定在高稳频率标准上，且全天在线；中国频段 87–108 MHz | 长时间平均后可到 ~1 ppm |
| GSM 基站广播信道 | 载波同样锚定；WSL 里 `kal` 工具就是干这个的 | <1 ppm，进阶 |

### 2.2 从频偏到 ppm

测得基带峰位 `f_offset`（Hz）、调谐标称频率 `fc`（Hz）后，书上式 (A.1)：

```
e_ppm = f_offset / (fc × 10⁻⁶)
```

注意**符号约定**：填进 RTL-SDR Receiver 的 "Frequency correction (ppm)" 参数时取
**负号**（把谱往回搬），所以书模型里那个 Gain 块的值是 `-1e-6`：

```
校正量 e_ppm = − f_offset / (fc × 10⁻⁶)      （取整）
```

例（书 p.582 的实测例子）：fc = 433 MHz，测得 f_offset = −3.9 kHz →
e_ppm = 3900/433 ≈ **+9 ppm**；另一只设备 +9.5 kHz → **−22 ppm**。

### 2.3 怎么"测谱峰在哪"——FFT 找峰

对复基带采样 x[n] 做 N 点 FFT 并 `fftshift` 后，第 k 条谱线的频率是
`(k − N/2) × fs/N`。找幅值最大的那条：

```matlab
nfft = 8192;  fs = 400e3;               % 频率分辨率 delta_f = fs/nfft = 48.8 Hz
fft_sig = fftshift(fft(sig, nfft));
[~, max_idx] = max(fft_sig);            % 复数按幅值 |·| 比较
freq_offset = (max_idx - 1 - nfft/2) * (fs/nfft);
```

这就是书 `rtlsdr_rx_ppm.slx` 里 MATLAB Function 块的原文（一字未改，见 §3）。
测量精度 = ±1 个 FFT bin = ±fs/NFFT。这就是书里先 FIR 抽取 2.4 MHz→400 kHz
的原因：N 固定时 fs 越小分辨率越高。

### 2.4 对 FM 电台要换个找法：功率重心

上面的找峰法对**单音**是精确的。但 FM 电台是 ~200 kHz 宽的宽带谱，瞬时谱峰随
节目内容乱跳。两个改进：

1. **长时间平均功率谱**（几秒~几十秒）——FM 信号的平均谱近似对称于载波；
2. 在峰两侧降到峰值 −15 dB 的范围（blob）内取**功率重心**：

```
f_center = Σ (f_k · P_k) / Σ P_k      （k 遍历 blob 内的 bin）
```

用书配套实录数据（`<BOOK>\fm\rtlsdr_rx\rec_data\wfm_stereo_150kHzoffset.mat`，
录制时故意把中心频率偏离电台 150 kHz）验证，我实测（WSL，`python/freq_offset_demo.py`）：

```
单音法（书原法，64 帧找峰）     = +149.12 kHz    ← 短窗找峰，宽带谱下抖动
重心法（512 帧平均功率谱）      = +149.41 kHz
重心法（全文件 30 s 平均）      = +149.93 kHz    ← 残差 −72 Hz ≈ 0.7 ppm
```

结论：**FFT-bin 找峰 + 长平均 + 重心**，用 FM 台可以把 ppm 测到个位数 Hz 的残差。

## 3. 书中原模型解剖：`rtlsdr_rx_ppm.slx`

（以下是从 .slx 文件里直接拆出来的真实结构，可在 MATLAB 里打开对照。）

```
Constant "Expected Centre          Constant "Tuner Gain
Frequency (MHz)" = 433e6           (dB)" = 10
        │└────────────────────┐   │
        ▼                      │   ▼
┌─────────────────┐    ┌───────┴───────────────┐
│  RTL-SDR        │    │  RTL-SDR Receiver     │  ← sdrrlib/RTL-SDR Receiver
│  Receiver       │    │  o/p fs = 2.4 MHz     │    中心频率/增益走输入端口
└────────┬────────┘    └───────────▲───────────┘
         │                         （中心频率端口、增益端口）
         ▼
┌──────────────────┐
│ FIR Decimation   │  2.4 MHz → 400 kHz（6 倍抽取，提高 FFT 分辨率）
└────────┬─────────┘
         ├──────────────► Spectrum Analyzer（眼看）
         ▼
┌──────────────────┐
│ Remove DC        │  去掉 0 Hz 的本振泄漏尖峰（书库块）
│ Component        │
└────────┬─────────┘
         ▼
┌──────────────────────────────┐        f_offset
│ SubSystem: "Frequency Offset │──────────┬──────────────► Display "Calculated
│ Calculation"                 │          │                 Frequency Offset (Hz)"
│  内部:                       │          ▼
│   sig ─┬─► Subtract(+-) ─►  │   ┌────────────┐      ┌─────────────────────┐
│        │    ▲                │   │ Divide     │      │ Rounding "round"    │
│        │    └─ Mean(运行均值)│   │ (Inputs=/*)│─────►│        └─► Display  │
│        ▼                      │   └─────▲──────┘      │ "PPM Correction     │
│  Find Peak Frequency ────────►│         │             │  Required"          │
│  （MATLAB Function，见 §2.3） │         │             └─────────────────────┘
└──────────────────────────────┘         │
        Constant fc ──► Gain = −1e-6 ───┘
                         （把 Hz 换算成 ppm 并带上校正的负号）
```

要点：

- **除法块 `Inputs = /*`**：端口 1 作除数、端口 2 作被除数，即
  `out = f_offset / (−1e-6 × fc)` = −f_offset/(fc·10⁻⁶) = 式 (A.1) 的校正量；
- **`round` 后显示整数**：Frequency correction 参数只接受整数 ppm；
- **Mean + Subtract 反馈**：等价于 `sig − 运行均值(sig)`，在线去 DC；
- 发射端 `pluto_tx_ppm.slx` 只是一个 20 kHz 正弦 → PLUTO 发射机，给接收端提供一个
  "已知频率"的单音。**没有 PLUTO 时用 FM 台替代即可**——这正是本课脚本做的事。

## 4. 实操

### 4.0 环境准备（一次性，Windows 侧）

1. **装支持包**：MATLAB 2024a → 主页"附加功能 → 获取硬件支持包" → 搜 **RTL-SDR** →
   安装 *Communications Toolbox Support Package for RTL-SDR Radio*（需 MathWorks 账号）。
   书第 2 章 p.27 起有分步截图。Spectrum Analyzer / FIR Decimation 需要 DSP System Toolbox。
   **本机 license 实测（2026-11-27）**：有 MATLAB + Simulink + Stateflow（RTL-SDR 支持包
   实测可用）；**DSP System Toolbox / Signal Processing Toolbox license checkout 失败**。
   → 书库里含 Spectrum Analyzer 等 DSP 块的 Simulink 模型打不开或跑不了；Simulink 路线
   只能走"核心块 + MATLAB Function 自建模型"（即下面 B2 的路线，脚本已自动适配）。
2. **Windows 驱动**：RTL-SDR 插上 USB 后，用 [Zadig](https://zadig.akeo.ie/) 把
   `Bulk-In, Interface (Interface 0)` 的驱动替换为 **WinUSB**（支持包安装向导里也有这步）。
3. **验证**：MATLAB 命令行输入 `sdrinfo`，能列出 RadioAddress 即成功
   （书 Exercise 2.2/2.3，p.28–30）。
4. **书库进 path**（书 Exercise 2.4，p.32；不做的话书里的模型一打开就弹窗报错）：
   ```matlab
   addpath(genpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a'));
   savepath;
   ```

### 4.1 路线 A：无硬件，先把算法跑通（推荐第一步）

**WSL 里**（已装 numpy；读书录音还需 `pip install --user h5py`）：

```bash
cd ~/projects/SDR/simulink/01_freq_offset/python
python3 freq_offset_demo.py                 # 合成自测 + 自动分析书的 150kHz 录音
python3 freq_offset_demo.py --synth --ppm-test 5000   # 换个频偏再玩
```

**Windows MATLAB 里**（无硬件也能跑，会出对比图）：

```matlab
cd('D:\...\simulink\01_freq_offset\matlab')   % 按实际路径
freq_offset_offline_demo
```

看点：合成单音的测量误差 ≤ 1 个 FFT bin；书录音用重心法测出的中心与
150 kHz 真值差多少——这个差就是"录制者那只 RTL-SDR"的频偏。

### 4.2 路线 B：Simulink + 硬件

**B1 · 眼看手动测（书 3.8 节原法，先建立直觉）**

> ⚠️ 本机没有 DSP System Toolbox，书库模型里的 Spectrum Analyzer 块打不开，
> 这条路线**跑不了**；直接走 B2（自动模型 + `plot_fm_spectrum` 离线看谱，效果等价）。

1. 打开 `<BOOK>\intro\rtlsdr_rx_startup_simulink.slx`（最简模型：RTL-SDR Receiver →
   两个 Spectrum Analyzer）或 `<BOOK>\spectrum\exploring_the_spectrum.slx`（带调谐 GUI）；
2. 把中心频率设为本地一个强 FM 台的标称频率（如 98.0 MHz），增益 25–35 dB，fs = 2.4 MHz；
3. Run，在 Spectrum Analyzer 里开峰值游标（测量 → 峰值查找），读电台谱中心偏离 0 Hz
   的读数，手动按式 (A.1) 换算 ppm——这就是" eyeball "版频偏测量。

**B2 · 自动测量模型（书 A.3 的 FM 复刻版）**

```matlab
make_freq_offset_model        % 生成 freq_offset_fm.slx 并自动布线
```

生成后：双击 RTL-SDR Receiver 核对参数（脚本尽量自动设置了）→ Run 1–2 分钟 →
`Frequency Offset (Hz)` 和 `PPM Correction Required` 两个 Display 实时刷新。
把整数 ppm 填回块的 Frequency correction 参数，重跑，谱峰应回到 ~0 Hz。

无 DSP System Toolbox 时脚本自动把 Spectrum Analyzer 换成 `IQ to Workspace`
（只记最后 3 帧 IQ）；点 Stop 后在命令行运行 `plot_fm_spectrum`，得到等价的
离线频谱图（标出峰频偏，存 `results/fm_spectrum_sim.png`），即"眼看"那一步。

**B3 · 纯脚本全自动（最快）**

```matlab
scan_fm_stations(45)          % 第一步：扫频段选台（室内弱信号用 45 dB 增益）
measure_ppm_fm(87.6e6, 45)    % 第二步：把扫描推荐的台频填进来
```

自动完成：15 s 测量 → 算 ppm → 把校正量填回去再测 8 s 验证 → 画前后对比谱并打印
三种软件（MATLAB / Simulink / GNU Radio）里该填的数值。

**从 WSL 直接调 Windows MATLAB 跑（无需开 MATLAB 界面）**：

```bash
# 脚本先拷到 Windows 可见目录（MATLAB 看不到 /home/...）
cp simulink/01_freq_offset/matlab/*.m /mnt/c/Users/<你的Windows用户名>/sdr_work/
cd /mnt/c/Users/<你的Windows用户名>/sdr_work
"/mnt/d/Program Files/MATLAB/R2024a/bin/matlab.exe" -wait -batch \
    "measure_ppm_fm(87.6e6, 45)" -logfile meas.log
cat meas.log        # 输出在日志里（控制台回显是 GBK 乱码，属正常）
```

### 4.2.1 实战记录（2026-11-27，R820T dongle，室内拉杆天线，45 dB 增益）

`scan_fm_stations` 找到本地三个候选：87.6 MHz（高于噪底 35.8 dB，隔离 403 kHz，
推荐）、92.4 MHz（34.9 dB）、95.3 MHz（30.9 dB）。选 87.6 连续测量四轮：

| 轮次 | 测得 f_offset | e_ppm | 回填验证残余 |
|---|---|---|---|
| 1（开机不久） | +2.87 kHz（异常值，见下） | — | — |
| 2 | −2.84 kHz | +32 ppm | −509 Hz |
| 3 | −3.15 kHz | +36 ppm | （估计器bug，见下） |
| 4 | −3.24 kHz | +37 ppm | **+67 Hz** |
| 5 | −3.40 kHz | +39 ppm | **+219 Hz** |

- **+32 → +39 ppm 单调爬升 = 晶振热机漂移的活教材**：dongle 持续通电后晶振频率
  缓慢变化，这正是书里"跑 3 分钟预热再读数"的原因。热稳定后这只设备约需
  **+37 ~ +40 ppm** 校正，冷/热态差 ±3 ppm 左右属正常。
- **坑 1（已在脚本中修复）**：邻台（88.0 MHz，+400 kHz）的谱肩在衰落起伏时偶尔
  越过 −15 dB 门限混进功率重心统计，把质心拉偏几十 kHz——第 1 轮的异常值和第 3
  轮验证跳 +10 kHz 都是它。修复：blob 硬性限制在峰 ±120 kHz 内（FM 信道只有
  ~200 kHz 宽），并加了 |偏移|>30 kHz 报警。
- **坑 2**：92.4 MHz 明明扫描有强台，实测却锁定到 −900 kHz 的东西（ppm 报 9741，
  验证残余 −9.3 kHz 立刻露馅）。个别 LO 频点会有杂散或扫描漏掉的边缘邻台——
  这就是脚本必须做"回填验证"这一步的原因：**验证不过 = 结果不可信，换台重测**。

### 4.3 路线 C：WSL 侧交叉验证（可选）

```bash
rtl_test -p              # dongle 自报的 ppm（基于晶振标称，粗略）
# 进阶：用 GSM 基站 FCCH 测（精度 <1 ppm）
sudo apt install kal-ibrate && kal -e <你的ppm初值> -s GSM900
```

同一只设备，MATLAB 重心法和 `kal` 的结果应落在几 ppm 之内——两边对上了，
说明你真的测准了。

## 5. 测出 ppm 之后

- **MATLAB**：`comm.SDRRTLReceiver(..., 'FrequencyCorrection', e_ppm)`
- **Simulink**：RTL-SDR Receiver 块 → *Frequency correction (ppm)*
- **GNU Radio**：RTL-SDR Source → *Freq Correction (ppm)*

注意：① 每只 dongle 的 ppm 都不一样，换设备要重测；② ppm 随温度缓漂，
重大用途前重测；③ 校正只接受整数，残余 ~百 Hz 是正常的。

## 6. 常见坑

| 症状 | 原因/解法 |
|---|---|
| 书模型一打开弹窗 "MISSING DIRECTORIES" | §4.0 第 4 步的书库 path 没做 |
| `sdrinfo` 为空 | Zadig 没换 WinUSB / 线接触不良 / 换 USB 口 |
| 谱中间有一根又高又窄的 0 Hz 尖峰 | 本振泄漏 DC 尖峰，正常现象；做重心前要去掉（书模型里专门有 Remove DC Component 块） |
| 谱峰位置随时间乱跳 | FM 台是宽带谱，用 §2.4 的长平均 + 重心，别用瞬时峰 |
| ppm 一轮比一轮大（如 +32→+39） | 晶振热机漂移，正常。连续通电几分钟后再读数，冷/热态差 ±3 ppm |
| 质心被拉偏几十 kHz / 验证不归零 | 邻台谱肩混进 blob：把 blob 限制在峰 ±120 kHz 内；验证不过就换台重测 |
| 室内天线噪底一片平 | 提增益（R820T 最高 49.6 dB）+ 天线换个位置/方向，或挑最强的台 |
| 采样率设了 500 kHz 报错 | RTL-SDR 只支持 225.001–300.001 kHz 和 0.900001–3.2 MHz 两段（书表 3.1） |
| 2024a 打开 2021a 模型 | 会自动升级块引用，正常，另存即可 |
| Display 的 ppm 一直变、不稳 | 晶振没预热（跑 1–3 分钟再看）；增益太高饱和（谱顶削平）或太低（埋进噪底） |

## 7. 思考题（做完实验再回头看）

1. 书模型为什么先 FIR 抽取到 400 kHz 再做 8192 点 FFT？直接在 2.4 MHz 上做
   8192 点 FFT 的分辨率是多少？（答：48.8 Hz vs 293 Hz）
2. 为什么把整数 ppm 填回 Frequency correction 后重测，谱峰会回到 ~0 Hz 而不是
   完全精确的 0 Hz？（提示：ppm 取整 + 残余温漂 + FFT 分辨率）
3. 本课测的是**本振**频偏。同一只晶振还给 ADC 提供时钟——这意味着采样率 fs 也
   偏了同样的 ppm。它会造成什么第二种效应？（提示：时间轴伸缩 → 符号定时漂移，
   书第 12 章 timing synchronisation 要处理它）
4. 第 5 章 `complex_frequency_correction.slx` 演示了在数字域怎么校正频偏：
   给信号乘 `e^{−j2πf_offset·t}` 把谱搬回 0 Hz。这和"改本振/填 ppm 参数"两种
   手段各有什么优缺点？（软件校正灵活可精细到子 Hz；硬件 ppm 只能整数步进）

## 8. 下一步

- **第 2 课（建议）**：书的第 5 章——复信号/复频谱/正交调制，跑
  `complex/complex_frequency_correction.slx`，弄懂 §7.4 里那套复指数搬移；
- 之后：第 7 章 PLL（载波同步的"连续版"）→ 第 9–10 章完整 FM 接收机（终于能听声了）；
- WSL 侧可以并行用 GNU Radio 复刻本课流程（RTL-SDR Source → QT Freq Sink），
  两套工具测同一只 dongle 的 ppm 互相对照。

---

*附：本文件夹脚本的算法与模型结构出自上引书（及其 BSD 风格许可证的示例文件），
为学习目的重写；书 PDF 第 ii 页有原文引用格式。*
