function make_freq_offset_model
%MAKE_FREQ_OFFSET_MODEL  程序化生成"频偏自动测量"Simulink 模型
%
% 生成的模型 freq_offset_fm.slx 等价于 desktopSDR 书中
% synch/rtlsdr_ppm/rtlsdr_rx_ppm.slx（Appendix A.3, 第 580 页）的接收端，
% 但把参考源从"PLUTO 发的单音"换成"FM 广播电台"，不需要 PLUTO：
%
%   ┌──────────────┐   ┌─────────────┐   ┌──────────────────────────┐
%   │ RTL-SDR      │──▶│ Spectrum    │   │ Constant fc ──▶ Gain(-1e-6) ─┐
%   │ Receiver     │   │ Analyzer    │   │                            ▼
%   │ fs=2.4MHz    │──▶│ MATLAB      │──▶ Display(Hz)          Product(÷)──▶round──▶Display(ppm)
%   └──────────────┘   │ Function:   │────────────────────────────▲
%                      │ FFT 找峰   │────────────────────────────┘
%                      └─────────────┘
%
% 运行后：模型自动开始前先双击 RTL-SDR Receiver 块核对参数（脚本会尽量
% 自动设置；个别参数名在不同版本有差异，设置不上的会提示你手动改），
% 点 Run，两个 Display 分别实时显示频偏(Hz)和建议校正量(ppm)。
%
% 前置条件：MATLAB 2024a + "Simulink Support Package for RTL-SDR Radio"
% （装好后命令行 sdrinfo 能看到设备）。
% 可选：DSP System Toolbox（提供 Spectrum Analyzer 实时频谱块）。没有也能跑：
% 脚本会自动改用 To Workspace 记录 IQ，停止后运行 plot_fm_spectrum 离线画谱
% （本机 R2024a 许可证实测不含 DSP System Toolbox，即走的这条路）。

mdl = 'freq_offset_fm';
fc  = 100e6;      % 改成本地强 FM 台标称频率（脚本会同时写进 Constant 块）
gain_db = 30;     % 调谐增益

%% ---------- 新建模型 ----------
if bdIsLoaded(mdl), close_system(mdl, 0); end
new_system(mdl); open_system(mdl);
set_param(mdl, 'SolverType','Fixed-step', 'Solver','FixedStepDiscrete', ...
    'FixedStep','auto', 'StopTime','inf');
set_param(mdl, 'Description', sprintf([ ...
    '频偏自动测量模型（desktopSDR 书 Appendix A.3 学习版）\n' ...
    '用法：双击 RTL-SDR Receiver 核对 fc=%g MHz / gain=%d dB / fs=2.4MHz / 每帧 8192 采样，' ...
    '点 Run。Display1=频偏(Hz)，Display2=建议 ppm 校正量（填回本块的 Frequency correction 参数后重跑应回到 ~0Hz）。\n' ...
    '若模型里是 IQ to Workspace 块（替代频谱仪），点 Stop 后在命令行运行 plot_fm_spectrum 看频谱。'], ...
    fc/1e6, gain_db));

%% ---------- 添加块 ----------
% 1) RTL-SDR 接收块（支持包库）
b_rx = try_add_block(mdl, {'sdrrlib/RTL-SDR Receiver'}, 'RTL-SDR Receiver fs=2.4MHz');
% 常见参数名逐个尝试（不同版本名字可能不同，失败只提示不报错）
try_set(b_rx, {'CenterFrequencySource','Dialog'}, ...
           {'CenterFrequency', num2str(fc)}, ...
           {'GainSource','Dialog'}, ...
           {'Gain', num2str(gain_db)}, ...   % 对话框标签 "Tuner gain (dB)"（老版本叫 TunerGain）
           {'ADCRate','2.4e6'}, ...          % 对话框标签 "Sampling rate (Hz)"
           {'FrameLength','8192'}, ...       % 对话框标签 "Samples per frame"，必须等于 MATLAB Function 的 nfft
           {'OutputDataType','double'}, ...
           {'FrequencyCorrection','0'});

% 2) 频谱分析仪（眼看电台是否居中）。Spectrum Analyzer 块属于 DSP System
%    Toolbox（库 dspobs），不在 Simulink 核心库里。本机若无该工具箱则降级：
%    用 To Workspace 记录最后 3 帧 IQ，停止后跑 plot_fm_spectrum 画离线谱。
b_sa = try_add_opt(mdl, {'dspobs/Spectrum Analyzer (Frequency-Domain)', ...
                         'dspobs/Spectrum Analyzer'}, 'Spectrum Analyzer');
has_sa = ~isempty(b_sa);
if ~has_sa
    b_tw = try_add_block(mdl, {'simulink/Sinks/To Workspace'}, 'IQ to Workspace');
    set_param(b_tw, 'VariableName', 'iq_frames', 'SaveFormat', 'Timeseries', ...
        'MaxDataPoints', '24576');   % 只留最后 3 帧（8192×3），防内存爆
    fprintf('  本机无 DSP System Toolbox，已用 To Workspace 替代 Spectrum Analyzer；\n');
    fprintf('  模型停止后在命令行运行 plot_fm_spectrum 可看离线频谱。\n');
end

% 3) MATLAB Function：书 rtlsdr_rx_ppm.slx 里的找峰算法（nfft=8192 @2.4MHz）
b_mf = try_add_block(mdl, {'simulink/User-Defined Functions/MATLAB Function'}, 'FFT Peak Frequency');
eml = find(sfroot, '-isa','Stateflow.EMChart', 'Path', [mdl '/FFT Peak Frequency']);
if ~isempty(eml)
    eml.Script = sprintf([ ...
    'function freq_offset = fcn(sig)\n' ...
    '%%#codegen\n' ...
    'nfft = 8192;               %% FFT 长度 = RTL-SDR 每帧采样数\n' ...
    'fs = 2.4e6;                %% 必须与 RTL-SDR Receiver 采样率一致\n' ...
    'sig = sig - mean(sig);     %% 去 DC（书模型用 Mean+Subtract 实现）\n' ...
    'delta_f = fs/nfft;\n' ...
    'fft_sig = fftshift(fft(sig, nfft));\n' ...
    '[~, max_idx] = max(fft_sig);   %% 复数按幅值比较（与 MATLAB 一致）\n' ...
    'offset_idx = max_idx - 1 - nfft/2;\n' ...
    'freq_offset = offset_idx * delta_f;\n' ...
    'end\n']);
    fprintf('  已写入 MATLAB Function 找峰代码（书 Appendix A.3 原法）。\n');
else
    warning('MATLAB Function 块创建失败，请手动添加并粘贴 README 中的代码。');
end

% 4) ppm 换算链：Constant(fc) → Gain(-1e-6) → Product(除) → round → Display
b_fc = try_add_block(mdl, {'simulink/Sources/Constant'}, 'Centre Frequency (Hz)');
set_param(b_fc, 'Value', num2str(fc));
b_gn = try_add_block(mdl, {'simulink/Math Operations/Gain'}, 'Transform to PPM');
set_param(b_gn, 'Gain', '-1e-6');
b_dv = try_add_block(mdl, {'simulink/Math Operations/Product'}, 'Divide');
set_param(b_dv, 'Inputs', '/*');        % 端口1除、端口2乘：out = in2/in1
b_rd = try_add_block(mdl, {'simulink/Math Operations/Rounding Function'}, 'Rounding');
set_param(b_rd, 'Operator', 'round');
b_d1 = try_add_block(mdl, {'simulink/Sinks/Display'}, 'Frequency Offset (Hz)');
b_d2 = try_add_block(mdl, {'simulink/Sinks/Display'}, 'PPM Correction Required');

%% ---------- 连线 ----------
% 用 PortHandles 句柄连线（支持包库块刚 add 完时，'块名/端口' 字符串形式
% 可能还没法解析，句柄方式最稳）
addLineAuto = @(a, ap, b, bp) add_line(mdl, ...
    get_param(a, 'PortHandles').Outport(ap), ...
    get_param(b, 'PortHandles').Inport(bp), 'autorouting', 'on');
if has_sa
    addLineAuto(b_rx, 1, b_sa, 1);
else
    addLineAuto(b_rx, 1, b_tw, 1);
end
addLineAuto(b_rx, 1, b_mf, 1);
addLineAuto(b_mf, 1, b_d1, 1);
addLineAuto(b_mf, 1, b_dv, 2);
addLineAuto(b_fc, 1, b_gn, 1);
addLineAuto(b_gn, 1, b_dv, 1);
addLineAuto(b_dv, 1, b_rd, 1);
addLineAuto(b_rd, 1, b_d2, 1);

%% ---------- 布局微调 + 保存 ----------
try
    set_param([mdl '/'], 'ZoomFactor','FitSystem');
catch
end
outdir = fileparts(mfilename('fullpath'));
save_system(mdl, fullfile(outdir, [mdl '.slx']));
fprintf('\n模型已生成并保存：%s\n', fullfile(outdir, [mdl '.slx']));
if has_sa
    extra_step = '';
else
    extra_step = sprintf('  4. 点 Stop 停止后运行 plot_fm_spectrum，画离线频谱确认台是否居中\n');
end
fprintf(['下一步：\n' ...
    '  1. 双击 RTL-SDR Receiver 核对参数（fc=%.4f MHz、gain=%d dB、fs=2.4MHz、每帧 8192）\n' ...
    '  2. 点 Run 跑 1~2 分钟（晶振预热），读 Display 的 ppm 值\n' ...
    '  3. 把该整数填回块的 Frequency correction (ppm) 参数，重跑应看到频偏回到 ~0 Hz\n' ...
    '%s'], fc/1e6, gain_db, extra_step);
end

%% ================= 工具函数 =================
function blk = try_add_block(mdl, candidates, name)
% 依次尝试候选库路径，成功一个就返回块路径字符串（不同 MATLAB 版本库路径
% 略有差异）。注意：add_block 的返回值是数值句柄，sprintf('%s',句柄) 会拼出
% 乱码，所以这里返回构造好的路径字符串。
blk = '';
for c = candidates
    try
        add_block(c{1}, [mdl '/' name]);
        blk = [mdl '/' name];
        return;
    catch
    end
end
error('添加块 "%s" 失败（试过: %s）。检查对应工具箱/支持包是否安装。', ...
    name, strjoin(candidates, ', '));
end

function blk = try_add_opt(mdl, candidates, name)
% 与 try_add_block 类似，但失败不报错、返回空串（用于可选块，如频谱仪）
blk = '';
for c = candidates
    try
        add_block(c{1}, [mdl '/' name]);
        blk = [mdl '/' name];
        return;
    catch
    end
end
end

function try_set(blk, varargin)
% 传入若干 {'参数名','值'} cell 对，拼平后逐对 set_param，失败提示手动设置
pairs = [varargin{:}];
for k = 1:2:numel(pairs)
    try
        set_param(blk, pairs{k}, pairs{k+1});
    catch
        fprintf('  提示：无法自动设置 %s = %s，请双击 "%s" 手动确认。\n', ...
            pairs{k}, pairs{k+1}, get_param(blk,'Name'));
    end
end
end

% ----------------------------------------------------------------------
% 模型结构出处：R. W. Stewart et al., "Software Defined Radio using MATLAB
% & Simulink and the RTL-SDR", 2nd Ed., Strathclyde Academic Media, 2022
% (synch/rtlsdr_ppm/rtlsdr_rx_ppm.slx，见其附带许可证)。本文件为程序化
% 重建的学习版。
% ----------------------------------------------------------------------
