function make_fm_demod_model(norm_gain)
%MAKE_FM_DEMOD_MODEL  程序化生成"FM 解调"Simulink 模型（实验任务(2)，手册图1 方案）
%
%   From Workspace①(回放 rtl_data.mat) ──┬─ Spectrum Analyzer⑤ (RF IQ 谱)
%                                        └─ MATLAB Function②(FM解调) ─┬─ Spectrum Analyzer⑥ (基带谱)
%                                                                     └─ Downsample③(÷5) ─ Gain(音量归一)
%                                                                          ─┬─ Audio Device Writer④ (扬声器)
%                                                                           └─ To Multimedia File (stereo.wav)
%
% 与手册的差异：RTL-SDR Receiver① 换成 From Workspace 回放（数据已离线录制为
% rtl_data.mat，提交材料里的音频必须与该数据对应）；其余 ②③④⑤⑥ 与手册一致，
% 且并联了 To Workspace 记录供报告离线画谱与校验。
% norm_gain：音量归一化增益（峰值 0.9 / 实测峰值），两遍仿真标定（第一遍传占位值）。

if nargin < 1, norm_gain = 1e-5; end
mdl = 'fm_demod';
fs  = 240000;
frame_period = 2000/fs;   % 1/120 s

%% ---------- 新建模型 ----------
if bdIsLoaded(mdl), close_system(mdl, 0); end
new_system(mdl); open_system(mdl);
set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
    'FixedStep', num2str(frame_period), 'StopTime', '20');
set_param(mdl, 'Description', sprintf([ ...
    'FM 解调模型（积分点4 实验，对应指导手册图1）\n' ...
    '①From Workspace 回放 rtl_data.mat（240kHz，每帧2000点，帧周期1/120s）\n' ...
    '②MATLAB Function：共轭相乘法 FM 解调（输出瞬时频偏 Hz）\n' ...
    '⑤频谱仪=RF IQ 谱  ⑥频谱仪=解调基带谱  ③Downsample(5) -> 48kHz\n' ...
    '音量归一 Gain(%.4g) -> ④Audio Device Writer 播放 + To Multimedia File 写 stereo.wav\n' ...
    'To Workspace: m_log(全速率解调) / st48_log(48kHz 音频，供校验)'], norm_gain));

%% ---------- 添加块 ----------
NL = newline;
b_src = add_block('simulink/Sources/From Workspace', [mdl '/IQ数据回放(①)']);
set_param(b_src, 'Position', [50 130 190 170]);
set_src_data(b_src, 'rtlsdr_data');
try_set(b_src, 'SampleTime', num2str(frame_period), 'OutputAfterFinalValue', 'SettingToZero');

b_dem = add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/FM解调(②共轭相乘法)']);
set_param(b_dem, 'Position', [280 125 420 175]);
set_demod_script(mdl, [mdl '/FM解调(②共轭相乘法)']);

b_sa5 = add_block(['dspsnks4/Spectrum' NL 'Analyzer'], [mdl '/频谱仪(⑤RF IQ)']);
set_param(b_sa5, 'Position', [280 40 420 80]);
try_set(b_sa5, 'SampleRate', num2str(fs), 'OpenAtSimulationStart', 'off');

b_sa6 = add_block(['dspsnks4/Spectrum' NL 'Analyzer'], [mdl '/频谱仪(⑥基带)']);
set_param(b_sa6, 'Position', [520 40 660 80]);
try_set(b_sa6, 'SampleRate', num2str(fs), 'OpenAtSimulationStart', 'off');

b_ds = add_block('dspsigops/Downsample', [mdl '/Downsample(③)']);
set_param(b_ds, 'Position', [520 125 580 175]);
try_set(b_ds, 'N', '5', 'phase', '0', ...
    'InputProcessing', 'Columns as channels (frame based)', ...
    'RateOptions', 'Enforce single-rate processing');

b_fix = add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/尺寸固定(400x1)']);
set_param(b_fix, 'Position', [610 125 730 175]);
set_fixsize_script([mdl '/尺寸固定(400x1)']);

b_gn = add_block('simulink/Math Operations/Gain', [mdl '/音量归一Gain']);
set_param(b_gn, 'Gain', num2str(norm_gain), 'Position', [770 125 840 165]);

b_adw = add_block(['dspsnks4/Audio Device' NL 'Writer'], [mdl '/扬声器(④)']);
set_param(b_adw, 'Position', [900 60 1030 100]);
try_set(b_adw, 'InheritSampleRate', 'off', 'SampleRate', '48000');

b_tmf = add_block('dspsnks4/To Multimedia File', [mdl '/存stereo.wav']);
set_param(b_tmf, 'Position', [900 150 1030 190]);
try_set(b_tmf, 'outputFilename', fullfile(fileparts(mfilename('fullpath')), '..', 'stereo.wav'), ...
    'fileType', 'WAV', 'audioDatatype', '16-bit integer');

b_logm = add_block('simulink/Sinks/To Workspace', [mdl '/m_log(全速率解调)']);
set_param(b_logm, 'Position', [520 230 640 260]);
set_param(b_logm, 'VariableName', 'm_log', 'SaveFormat', 'Array', 'MaxDataPoints', 'inf');

b_loga = add_block('simulink/Sinks/To Workspace', [mdl '/st48_log(48kHz音频)']);
set_param(b_loga, 'Position', [1090 150 1210 180]);
set_param(b_loga, 'VariableName', 'st48_log', 'SaveFormat', 'Array', 'MaxDataPoints', 'inf');

%% ---------- 连线 ----------
L = @(a, ap, b, bp) add_line(mdl, get_param(a, 'PortHandles').Outport(ap), ...
                                get_param(b, 'PortHandles').Inport(bp), 'autorouting', 'on');
L(b_src, 1, b_dem, 1);
L(b_src, 1, b_sa5, 1);
L(b_dem, 1, b_sa6, 1);
L(b_dem, 1, b_ds, 1);
L(b_dem, 1, b_logm, 1);
L(b_ds, 1, b_fix, 1);
L(b_fix, 1, b_gn, 1);
L(b_gn, 1, b_adw, 1);
L(b_gn, 1, b_tmf, 1);
L(b_gn, 1, b_loga, 1);

%% ---------- 保存 ----------
try
    print(['-s' mdl], '-dpng', fullfile(fileparts(mfilename('fullpath')), 'model_fm_demod.png'));
catch
    fprintf('（无头环境下导出模型图失败，不影响模型本身）\n');
end
outdir = fileparts(mfilename('fullpath'));
save_system(mdl, fullfile(outdir, [mdl '.slx']));
fprintf('模型已生成: %s (音量归一=%.4g)\n', fullfile(outdir, [mdl '.slx']), norm_gain);
end

%% ================= 工具函数 =================
function set_fixsize_script(blkpath)
% R2024a 的 Downsample 块（单速率、帧模式）输出为可变尺寸 400x1；
% 音频块（Audio Device Writer / To Multimedia File）要求固定尺寸，
% 这里用一个小 MATLAB Function 把可变尺寸 400x1 固定化（内容不变）。
eml = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', blkpath);
if isempty(eml), error('MATLAB Function 块创建失败'); end
eml.Script = sprintf([ ...
    'function y = fixsize(u)  %%#codegen\n' ...
    '%% u 为 Downsample 输出的可变尺寸 400x1 帧，这里固定为 400x1（内容不变）\n' ...
    'y = u(1:400);\n' ...
    'end\n']);
eml.SupportVariableSizing = true;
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

function set_demod_script(mdl, blkpath)
eml = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', blkpath);
if isempty(eml), error('MATLAB Function 块创建失败'); end
eml.Script = sprintf([ ...
    'function y = fm_demod(u)\n' ...
    '%%#codegen\n' ...
    '%% FM 解调（共轭相乘法）：对相邻采样点做 u(n)*conj(u(n-1)) 后取辐角，\n' ...
    '%% 等价于相位差 phi(n)-phi(n-1)，但规避了 angle 主值在 +/-pi 处的折返跳变。\n' ...
    '%% 输出 y 为瞬时频偏（Hz）。附带一阶直流阻断(~10Hz)：去除 CFO 残差与\n' ...
    '%% RTL-SDR 零中频直流尖峰（否则扬声器播放与 wav 文件都带直流偏移）。\n' ...
    'fs = 240000;                 %% 采样率，与数据录制设置一致\n' ...
    'R = exp(-2*pi*10/fs);        %% 直流阻断等效高通转折 ~10 Hz\n' ...
    'persistent prev zi           %% 跨帧保持：上一样点 + 滤波器状态\n' ...
    'if isempty(prev)\n' ...
    '    prev = u(1);\n' ...
    '    zi = 0;\n' ...
    'end\n' ...
    'd = u .* conj([prev; u(1:end-1)]);   %% 相邻样点共轭相乘 -> e^{j·Δphi}\n' ...
    'inst = angle(d) * (fs/(2*pi));       %% Δphi/Δt = 瞬时频偏(Hz)\n' ...
    'prev = u(end);\n' ...
    '[y, zf] = filter([1 -1], [1 -R], inst, zi);   %% y(n)=x(n)-x(n-1)+R·y(n-1)\n' ...
    'zi = zf;\n' ...
    'end\n']);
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
