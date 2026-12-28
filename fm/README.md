# 积分点4：解调 FM 调频立体声

以 RTL-SDR 实测的 FM 立体声广播 IQ 数据（`data/rtl_data.mat`，240 kHz、20 s）为对象，
在 Simulink 中按指导手册框图完成 FM 解调与左右声道分离。**实验报告见 `实验报告.docx`**（含全部六问解答与图件）。

## 交付物

| 类别 | 文件 |
|---|---|
| 报告 | `实验报告.docx` |
| Simulink 模型 | `matlab/fm_demod.slx`（任务2 FM 解调）、`matlab/fm_stereo_separation.slx`（任务5 声道分离） |
| 数据 | `data/rtl_data.mat`（RTL-SDR 录制，2401 帧 × 2000 点） |
| 音频 | `stereo.wav`、`L.wav`、`R.wav`（48 kHz / 16-bit PCM，由模型内 To Multimedia File 块写出） |
| 图件 | `results/fig1~fig9*.png` + `results/measurements.txt` |
| 模型框图 | `matlab/model_fm_demod.png`、`matlab/model_stereo_separation.png` |

## 模型与手册的对应

模块全部按手册图 1 / 图 4 搭建：Matlab Function（共轭相乘法 FM 解调）、Downsample（÷5）、
Spectrum Analyzer（⑤⑥）、Audio Device Writer（④⑨扬声器）、To Multimedia File（写三个 wav）、
Product（倍频/相干乘积）、Gain（⑧）、Add（±）。数据为离线录制，故 ① 用 From Workspace 回放。

差异点（详见报告 2.2 节）：
- 四只滤波器用 **Discrete FIR Filter 块**装入自设计 Kaiser 窗线性相位系数
  （手册的 Lowpass/Bandpass Filter 最小阶设计块无法脚本化配置，且不保证 38 kHz 相干相位条件）；
- R2024a 的 Downsample 块单速率模式输出为可变尺寸，音频块前加一个
  "尺寸固定(400x1)" MATLAB Function 桥接（内容不变）；
- 解调 MATLAB Function 内含 10 Hz 直流阻断（去除 CFO 残差与 ADC 直流）；
- G 不用滑块手调：运行时以实测 38 kHz 载波幅度标定 G = 2/(C_a·cosψ)；
- 解调输出为频偏量纲（Hz），播放/存盘前经音量归一化 Gain（峰值 0.9/实测，多遍仿真自动标定）。

## 复现步骤（MATLAB R2024a）

```matlab
cd matlab
run_fm_demod            % 生成 fm_demod.slx 并两遍仿真 -> stereo.wav + 图1~4 + 导频测量(g_value.mat)
run_stereo_separation   % 生成 fm_stereo_separation.slx 并三遍仿真 -> L.wav/R.wav + 图5~11 + 校验
```

脚本需与 `data/rtl_data.mat` 保持 `matlab/../data/` 的相对位置；模型由脚本程序化生成（`make_*.m`）。

**数据说明**：`data/rtl_data.mat`（74 MB）不随仓库分发。重新录制一份 240 kHz、20 s 的 FM 广播 IQ 存放到该相对路径即可复现全部结果。

## 关键测量

- 导频：18999.60 Hz（−21 ppm 采样钟差）、幅度 A_p = 2881 Hz 频偏
- 相位相干设计：导频带通 255 阶（延时 127）+ 38k 载波带通 227 阶（延时 113），
  127+113=240，38000×240/240000=38 整圈 → cos 相位误差 = +1，L−R 符号正确
- 增益标定：实测载波幅度 C_a = 4.358×10⁶（理论 A_p²/2 仅差 −0.2%）→ G = 2/C_a = 4.589×10⁻⁷
- 校验：两模型解调逐位一致（偏差 0）；max|(L+R)/2−S| = 4.8 Hz（rms 的 0.13%）；corr(L+R, L−R) = +0.045
