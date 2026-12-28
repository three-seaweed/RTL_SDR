function make_stereo_separation_model(G, scL, scR)
%MAKE_STEREO_SEPARATION_MODEL  程序化生成"左右声道分离"模型（实验任务(5)，手册图4 方案）
%
%   ①FM解调 ─┬─ ②FIR低通(0-15k) ─────────────────────────┬─(+/-)─ L声道/R声道
%            │                                           │
%            ├─ ③FIR带通(18.7-19.3k导频) ─ ④倍频(平方)    │
%            │        │               ─ ⑤FIR带通(36.5-39.5k)─┼─ ⑥相干乘积 ─ ⑦FIR低通(0-15k) ─ ⑧增益G
%            │        └─> pilot_log        └─> carrier_log │
%            └──────────────────────────(全速率 m)────────┘
%   L声道 -> Downsample(5) -> 归一Gain -> To Multimedia File(L.wav)；R声道同理 + ⑨扬声器
%
% 滤波器实现为 DSP System Toolbox 的 Discrete FIR Filter 块（Numerator 为自设计
% Kaiser 窗线性相位 FIR，见 fir_design.m）。相位相干设计：导频带通 255 阶（群延时
% 127 样点）+ 38k 载波带通 227 阶（113 样点），127+113=240，38000×240/240000=38
% 为整数圈 => 恢复载波相位误差 cos=+1，L-R 符号/幅度正确；②⑦ 两只低通同参数
% （延时 127 样点）保证 L+R 与 L-R 包络对齐。
% 手册的 Lowpass/Bandpass Filter（最小阶设计）块在 R2024a 下无法脚本化配置，
% 且最小阶设计不保证 38k 相干相位条件，故按手册"滤波器参数需要自己设计"的
% 要求自设计系数装入 Discrete FIR Filter 块。
%
% 参数：G = 增益（两遍仿真标定 G = 1/(|Ĉ|·cosψ)，Ĉ 为 38k 载波锁相复幅度）；
%       scL/scR = L/R 声道音量归一化增益（峰值 0.9/实测峰值）。

if nargin < 2, scL = 1; scR = 1; end
mdl = 'fm_stereo_separation';
fs  = 240000;
frame_period = 2000/fs;

%% ---------- 滤波器设计（系数装入 Discrete FIR Filter 块） ----------
hp = fir_design('bpf', fs, 18700, 19300, 255, 5.0);   % ③ 导频带通（延时 127）
hc = fir_design('bpf', fs, 36500, 39500, 227, 5.0);   % ⑤ 38k 载波带通（延时 113）
hl = fir_design('lpf', fs, 15000, 18000, 255, 5.0);   % ②/⑦ 0-15k 低通（延时 127）
tau_sum = (length(hp)-1)/2 + (length(hc)-1)/2;
coh = 38000*tau_sum/fs;
assert(abs(coh - round(coh)) < 1e-9, '滤波器阶数不满足 38k 相位相干条件');

%% ---------- 新建模型 ----------
if bdIsLoaded(mdl), close_system(mdl, 0); end
new_system(mdl); open_system(mdl);
set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
    'FixedStep', num2str(frame_period), 'StopTime', '20');
set_param(mdl, 'Description', sprintf([ ...
    'FM 立体声左右声道分离模型（积分点4 实验，对应指导手册图4）\n' ...
    '①FM解调(共轭相乘法) -> ②FIR低通0-15k = L+R；③FIR带通18.7-19.3k取19k导频 ->\n' ...
    '④倍频(平方) -> ⑤FIR带通36.5-39.5k得38k相干载波 -> ⑥与全速率m相乘(DSB相干解调)\n' ...
    '-> ⑦FIR低通0-15k = L-R -> ⑧增益G=%.4g -> 与L+R相加减 -> L/R\n' ...
    'L/R -> Downsample(5) -> 归一Gain(%.4g/%.4g) -> To Multimedia File(L.wav/R.wav) + 扬声器⑨\n' ...
    '滤波器为 Discrete FIR Filter 块(Kaiser 窗线性相位 FIR, 群延时127/127/113样点)'], G, scL, scR));

%% ---------- 添加块 ----------
NL = newline;
b_src  = add_block('simulink/Sources/From Workspace', [mdl '/IQ数据回放']);
set_param(b_src, 'Position', [40 90 180 130]);
set_src_data(b_src, 'rtlsdr_data');
try_set(b_src, 'SampleTime', num2str(frame_period), 'OutputAfterFinalValue', 'SettingToZero');

b_dem = add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/①FM解调']);
set_param(b_dem, 'Position', [240 85 380 135]);
set_demod_script([mdl '/①FM解调']);

b_mlog = add_log_block(mdl, 'm_log', [440 260 560 290]);

% ② L+R 支路
b_lpfS = add_fir_block(mdl, '②FIR低通0-15k(L+R)', hl, [440 30 580 70]);
b_Slog = add_log_block(mdl, 'S_log', [640 30 760 60]);

% ③④⑤ 载波恢复支路
b_bpfp = add_fir_block(mdl, '③FIR带通18.7-19.3k(导频)', hp, [440 140 580 180]);
b_plog = add_log_block(mdl, 'pilot_log', [640 140 760 170]);
b_prod1 = add_block('simulink/Math Operations/Product', [mdl '/④倍频(平方)']);
set_param(b_prod1, 'Position', [640 210 700 260]);
b_bfpc = add_fir_block(mdl, '⑤FIR带通36.5-39.5k(38k载波)', hc, [770 210 910 250]);
b_clog = add_log_block(mdl, 'carrier_log', [970 210 1090 240]);

% ⑥⑦⑧ L-R 支路
b_prod2 = add_block('simulink/Math Operations/Product', [mdl '/⑥相干乘积(DSB解调)']);
set_param(b_prod2, 'Position', [1150 130 1210 180]);
b_lpfD = add_fir_block(mdl, '⑦FIR低通0-15k(L-R)', hl, [1260 130 1400 170]);
b_Dlog = add_log_block(mdl, 'D_raw_log', [1460 130 1580 160]);
b_gain = add_block('simulink/Math Operations/Gain', [mdl '/⑧增益G']);
set_param(b_gain, 'Gain', num2str(G), 'Position', [1470 190 1540 230]);

% L/R 声道 + 下采样 + 归一 + 存wav/扬声器
b_addL = add_block('simulink/Math Operations/Add', [mdl '/L声道(L+R)+(L-R)']);
set_param(b_addL, 'Position', [1650 40 1710 90]);
b_addR = add_block('simulink/Math Operations/Add', [mdl '/R声道(L+R)-(L-R)']);
set_param(b_addR, 'Inputs', '+-', 'Position', [1650 120 1710 170]);
b_Llog = add_log_block(mdl, 'L_log_out', [1790 30 1910 60]);
b_Rlog = add_log_block(mdl, 'R_log_out', [1790 120 1910 150]);

b_dsL = add_block('dspsigops/Downsample', [mdl '/Downsample(5)L']);
set_param(b_dsL, 'Position', [1790 220 1850 260]);
try_set(b_dsL, 'N', '5', 'phase', '0', ...
    'InputProcessing', 'Columns as channels (frame based)', ...
    'RateOptions', 'Enforce single-rate processing');
b_dsR = add_block('dspsigops/Downsample', [mdl '/Downsample(5)R']);
set_param(b_dsR, 'Position', [1790 320 1850 360]);
try_set(b_dsR, 'N', '5', 'phase', '0', ...
    'InputProcessing', 'Columns as channels (frame based)', ...
    'RateOptions', 'Enforce single-rate processing');

b_fixL = add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/尺寸固定(400x1)L']);
set_param(b_fixL, 'Position', [1880 220 2000 260]);
set_fixsize_script([mdl '/尺寸固定(400x1)L']);
b_fixR = add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/尺寸固定(400x1)R']);
set_param(b_fixR, 'Position', [1880 320 2000 360]);
set_fixsize_script([mdl '/尺寸固定(400x1)R']);

b_gL = add_block('simulink/Math Operations/Gain', [mdl '/归一Gain(L)']);
set_param(b_gL, 'Gain', num2str(scL), 'Position', [2050 220 2120 260]);
b_gR = add_block('simulink/Math Operations/Gain', [mdl '/归一Gain(R)']);
set_param(b_gR, 'Gain', num2str(scR), 'Position', [2050 320 2120 360]);

b_tmfL = add_block('dspsnks4/To Multimedia File', [mdl '/存L.wav']);
set_param(b_tmfL, 'Position', [2180 220 2310 260]);
try_set(b_tmfL, 'outputFilename', fullfile(fileparts(mfilename('fullpath')), '..', 'L.wav'), ...
    'fileType', 'WAV', 'audioDatatype', '16-bit integer');
b_tmfR = add_block('dspsnks4/To Multimedia File', [mdl '/存R.wav']);
set_param(b_tmfR, 'Position', [2180 320 2310 360]);
try_set(b_tmfR, 'outputFilename', fullfile(fileparts(mfilename('fullpath')), '..', 'R.wav'), ...
    'fileType', 'WAV', 'audioDatatype', '16-bit integer');

b_L48 = add_log_block(mdl, 'L48_log', [2180 150 2300 180]);
b_R48 = add_log_block(mdl, 'R48_log', [2180 400 2300 430]);

b_adw = add_block(['dspsnks4/Audio Device' NL 'Writer'], [mdl '/扬声器(⑨听R声道)']);
set_param(b_adw, 'Position', [2180 470 2310 510]);
try_set(b_adw, 'InheritSampleRate', 'off', 'SampleRate', '48000');

%% ---------- 连线 ----------
L = @(a, ap, b, bp) add_line(mdl, get_param(a, 'PortHandles').Outport(ap), ...
                                get_param(b, 'PortHandles').Inport(bp), 'autorouting', 'on');
L(b_src, 1, b_dem, 1);
L(b_dem, 1, b_mlog, 1);
L(b_dem, 1, b_lpfS, 1);
L(b_dem, 1, b_bpfp, 1);
L(b_dem, 1, b_prod2, 1);
L(b_lpfS, 1, b_Slog, 1);
L(b_lpfS, 1, b_addL, 1);
L(b_lpfS, 1, b_addR, 1);
L(b_bpfp, 1, b_plog, 1);
L(b_bpfp, 1, b_prod1, 1);
L(b_bpfp, 1, b_prod1, 2);
L(b_prod1, 1, b_bfpc, 1);
L(b_bfpc, 1, b_clog, 1);
L(b_bfpc, 1, b_prod2, 2);
L(b_prod2, 1, b_lpfD, 1);
L(b_lpfD, 1, b_Dlog, 1);
L(b_lpfD, 1, b_gain, 1);
L(b_gain, 1, b_addL, 2);
L(b_gain, 1, b_addR, 2);
L(b_addL, 1, b_Llog, 1);
L(b_addR, 1, b_Rlog, 1);
L(b_addL, 1, b_dsL, 1);
L(b_addR, 1, b_dsR, 1);
L(b_dsL, 1, b_fixL, 1);
L(b_dsR, 1, b_fixR, 1);
L(b_fixL, 1, b_gL, 1);
L(b_fixR, 1, b_gR, 1);
L(b_gL, 1, b_tmfL, 1);
L(b_gL, 1, b_L48, 1);
L(b_gR, 1, b_tmfR, 1);
L(b_gR, 1, b_R48, 1);
L(b_gR, 1, b_adw, 1);

%% ---------- 保存 ----------
try
    print(['-s' mdl], '-dpng', fullfile(fileparts(mfilename('fullpath')), 'model_stereo_separation.png'));
catch
    fprintf('（无头环境下导出模型图失败，不影响模型本身）\n');
end
outdir = fileparts(mfilename('fullpath'));
save_system(mdl, fullfile(outdir, [mdl '.slx']));
fprintf('模型已生成: %s (G=%.4g, 归一L=%.4g, 归一R=%.4g)\n', fullfile(outdir, [mdl '.slx']), G, scL, scR);
end

%% ================= 工具函数 =================
function blk = add_fir_block(mdl, name, taps, pos)
% DSP System Toolbox 的 Discrete FIR Filter 块，装入自设计系数
blk = add_block('dsparch4/Discrete FIR Filter', [mdl '/' name]);
set_param(blk, 'Position', pos);
ok = false;
for pn = {'Numerator', 'Coefficients'}
    for expr = {sprintf('%.16g ', taps), sprintf('[%s]', sprintf('%.16g ', taps))}
        try
            set_param(blk, pn{1}, expr{1});
            ok = true;
            fprintf('  %s: 系数经参数 %s 装入 (%d taps)\n', name, pn{1}, numel(taps));
            break
        catch
        end
    end
    if ok, break; end
end
if ~ok, error('Discrete FIR Filter 系数设置失败: %s', name); end
end

function blk = add_log_block(mdl, name, pos)
blk = add_block('simulink/Sinks/To Workspace', [mdl '/' name]);
set_param(blk, 'Position', pos);
set_param(blk, 'VariableName', name, 'SaveFormat', 'Array', 'MaxDataPoints', 'inf');
end

function set_fixsize_script(blkpath)
% R2024a 的 Downsample 块（单速率、帧模式）输出为可变尺寸 400x1；
% 音频块要求固定尺寸，用小 MATLAB Function 固定化（内容不变）。
eml = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', blkpath);
if isempty(eml), error('MATLAB Function 块创建失败'); end
eml.Script = sprintf([ ...
    'function y = fixsize(u)  %%#codegen\n' ...
    '%% u 为 Downsample 输出的可变尺寸 400x1 帧，这里固定为 400x1（内容不变）\n' ...
    'y = u(1:400);\n' ...
    'end\n']);
eml.SupportVariableSizing = true;
end

function set_demod_script(blkpath)
eml = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', blkpath);
if isempty(eml), error('MATLAB Function 块创建失败'); end
eml.Script = sprintf([ ...
    'function y = fm_demod(u)\n' ...
    '%%#codegen\n' ...
    '%% FM 解调（共轭相乘法）+ 一阶直流阻断(~10Hz)，与模型1完全一致。\n' ...
    'fs = 240000;\n' ...
    'R = exp(-2*pi*10/fs);\n' ...
    'persistent prev zi\n' ...
    'if isempty(prev)\n' ...
    '    prev = u(1);\n' ...
    '    zi = 0;\n' ...
    'end\n' ...
    'd = u .* conj([prev; u(1:end-1)]);\n' ...
    'inst = angle(d) * (fs/(2*pi));\n' ...
    'prev = u(end);\n' ...
    '[y, zf] = filter([1 -1], [1 -R], inst, zi);\n' ...
    'zi = zf;\n' ...
    'end\n']);
end

function set_src_data(blk, varname)
for pn = {'VariableName', 'Data'}
    try
        set_param(blk, pn{1}, varname);
        return
    catch
    end
end
error('无法设置 From Workspace 数据参数');
end

function try_set(blk, varargin)
for k = 1:2:numel(varargin)
    try
        set_param(blk, varargin{k}, varargin{k+1});
    catch
        fprintf('  提示：无法自动设置 %s = %s（可忽略）\n', varargin{k}, varargin{k+1});
    end
end
end
