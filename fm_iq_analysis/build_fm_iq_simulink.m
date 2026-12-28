%% 自动构建 FM 复基带信号分析与解调 Simulink 模型脚本（适配 MATLAB R2024a）
% 功能：
%   1. 在工作区准备测试复基带信号 xL_sim（若工作区已有 xL 与 Fs 则直接复用）
%   2. 自动创建 Simulink 模型 fm_iq_analysis_model.slx，包含：
%      - 信号源：From Workspace（按帧输出复基带信号，可随时替换为 RTL-SDR Receiver）
%      - 时域分支：Complex to Real-Imag（分离 I/Q）+ Complex to Magnitude-Angle（求包络 A）→ Scope
%      - 频域对比分支：
%          * 原始 x_L(t)
%          * 共轭 x_L*(t)（Math Function -> conj）
%          * 时间反转 x_L(-t)（Flip 帧内反转）
%          * 共轭+时间反转 x_L*(-t)
%        → Spectrum Analyzer（多通道同屏对比 PSD）
%      - FM 解调验证分支：相位差分鉴频（MATLAB Function 实现共轭相乘鉴频）→ 频谱观察

clearvars -except xL Fs; clc;

%% 1. 准备 Simulink 输入数据（帧格式）
if ~exist('Fs', 'var') || isempty(Fs)
    Fs = 240e3;
end
frameLen = 1024;  % 每帧 1024 点，帧周期 = frameLen / Fs

if ~exist('xL', 'var') || isempty(xL)
    % 若未先运行 analyze_fm_iq.m，则生成 0.5 秒仿真 FM 复基带信号
    N = floor(0.5 * Fs / frameLen) * frameLen;
    t = (0:N-1).' / Fs;
    m_t = 0.6*cos(2*pi*1e3*t) + 0.1*cos(2*pi*19e3*t) + 0.3*cos(2*pi*2e3*t).*cos(2*pi*38e3*t);
    phi = 2*pi*75e3 * cumsum(m_t) / Fs;
    xL = exp(1j*(phi + 2*pi*4.2e3*t)) + 0.05*(randn(N,1) + 1j*randn(N,1));
end

% 将一维列向量按 frameLen 切分为帧，构造 From Workspace 所需的 timeseries
nFrames = floor(length(xL) / frameLen);
x_mat = reshape(xL(1:nFrames*frameLen), frameLen, nFrames); % frameLen x nFrames
t_frames = (0:nFrames-1).' * (frameLen / Fs);
% timeseries 数据维度为 [frameLen x 1 x nFrames] 时，From Workspace 输出 frameLen x 1 帧信号
iq_ts = timeseries(reshape(x_mat, frameLen, 1, nFrames), t_frames);
assignin('base', 'iq_ts', iq_ts);
assignin('base', 'Fs_sim', Fs);
assignin('base', 'frameLen_sim', frameLen);

%% 2. 创建并配置 Simulink 模型
mdl = 'fm_iq_analysis_model';
if bdIsLoaded(mdl)
    close_system(mdl, 0);
end
if isfile([mdl '.slx'])
    delete([mdl '.slx']);
end

new_system(mdl);
open_system(mdl);

% 固定步长离散求解器
set_param(mdl, ...
    'SolverType', 'Fixed-step', ...
    'Solver', 'FixedStepDiscrete', ...
    'FixedStep', sprintf('%.12g', frameLen / Fs), ...
    'StopTime', sprintf('%.6f', (nFrames - 1) * frameLen / Fs));

% 加载所需库
load_system('simulink');
load_system('dspsigops');
load_system('dspsnks4');
load_system('dspmathops');

% --- 2.1 输入源：From Workspace ---
blk_src = [mdl '/IQ_Source'];
add_block('simulink/Sources/From Workspace', blk_src, ...
    'VariableName', 'iq_ts', ...
    'SampleTime', sprintf('%.12g', frameLen / Fs), ...
    'Interpolate', 'off', ...
    'OutputAfterFinalValue', 'Setting to zero', ...
    'Position', [40, 220, 140, 260]);

% --- 2.2 时域分支：I(t), Q(t), A(t) ---
blk_ri = [mdl '/Complex_to_IQ'];
add_block('simulink/Math Operations/Complex to Real-Imag', blk_ri, ...
    'Output', 'Real and imag', ...
    'Position', [240, 70, 310, 120]);

blk_mag = [mdl '/Complex_to_Amp'];
add_block('simulink/Math Operations/Complex to Magnitude-Angle', blk_mag, ...
    'Output', 'Magnitude', ...
    'Position', [240, 145, 310, 185]);

blk_scope_td = [mdl '/Time_Domain_Scope'];
add_block('simulink/Sinks/Scope', blk_scope_td, ...
    'NumInputPorts', '3', ...
    'Position', [460, 80, 520, 175]);

% --- 2.3 频域对称性变换分支 ---
% x_L(-t)：对每帧进行时间反转（Flip）
blk_flip = [mdl '/Time_Reverse'];
add_block('dspsigops/Flip', blk_flip, ...
    'Position', [240, 270, 310, 305]);

% x_L*(t)：复共轭
blk_conj = [mdl '/Complex_Conj'];
add_block('simulink/Math Operations/Math Function', blk_conj, ...
    'Operator', 'conj', ...
    'Position', [240, 340, 310, 375]);

% x_L*(-t)：共轭后再时间反转
blk_conj_flip = [mdl '/Conj_Time_Reverse'];
add_block('dspsigops/Flip', blk_conj_flip, ...
    'Position', [360, 340, 430, 375]);

% 频谱分析仪 1：观察 I(t), Q(t), x_L(t) 的 PSD
blk_sa_iq = [mdl '/PSD_I_Q_xL'];
add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'), blk_sa_iq, ...
    'NumInputPorts', '3', ...
    'Position', [580, 175, 650, 245]);

% 频谱分析仪 2：对比 x_L(t), x_L(-t), x_L*(t), x_L*(-t) 的 PSD
blk_sa_sym = [mdl '/PSD_Symmetry_Compare'];
add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'), blk_sa_sym, ...
    'NumInputPorts', '4', ...
    'Position', [580, 285, 650, 375]);

% --- 2.4 FM 解调验证分支（共轭相乘鉴频）---
% y[n] = angle(x[n] * conj(x[n-1])) * Fs / (2*pi)
blk_delay = [mdl '/Unit_Delay_1Sample'];
add_block('dspsigops/Delay', blk_delay, ...
    'InputProcessing', 'Columns as channels (frame based)', ...
    'DelayLength', '1', ...
    'Position', [240, 445, 300, 480]);

blk_conj_d = [mdl '/Conj_Delayed'];
add_block('simulink/Math Operations/Math Function', blk_conj_d, ...
    'Operator', 'conj', ...
    'Position', [340, 445, 395, 480]);

blk_prod = [mdl '/Discrim_Mult'];
add_block('simulink/Math Operations/Product', blk_prod, ...
    'Position', [440, 420, 485, 470]);

blk_ang = [mdl '/Phase_Angle'];
add_block('simulink/Math Operations/Complex to Magnitude-Angle', blk_ang, ...
    'Output', 'Angle', ...
    'Position', [520, 425, 585, 465]);

blk_gain_fm = [mdl '/Hz_Scale'];
add_block('simulink/Math Operations/Gain', blk_gain_fm, ...
    'Gain', sprintf('%.12g', Fs / (2*pi)), ...
    'Position', [620, 425, 675, 465]);

blk_sa_fm = [mdl '/FM_Demod_Baseband_PSD'];
add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'), blk_sa_fm, ...
    'NumInputPorts', '1', ...
    'Position', [730, 420, 795, 470]);

%% 3. 使用端口句柄进行可靠连线（避免 R2024a 库块字符串解析失败）
connect_ports = @(srcBlk, srcIdx, dstBlk, dstIdx) ...
    add_line(mdl, ...
        getfield(get_param(srcBlk, 'PortHandles'), 'Outport', {srcIdx}), ...
        getfield(get_param(dstBlk, 'PortHandles'), 'Inport',  {dstIdx}), ...
        'autorouting', 'on');

% 时域分支连线
connect_ports(blk_src, 1, blk_ri,  1);
connect_ports(blk_src, 1, blk_mag, 1);
connect_ports(blk_ri,  1, blk_scope_td, 1); % I(t)
connect_ports(blk_ri,  2, blk_scope_td, 2); % Q(t)
connect_ports(blk_mag, 1, blk_scope_td, 3); % A(t)

% 频谱分析仪 1：I(t), Q(t), x_L(t)
connect_ports(blk_ri,  1, blk_sa_iq, 1);
connect_ports(blk_ri,  2, blk_sa_iq, 2);
connect_ports(blk_src, 1, blk_sa_iq, 3);

% 频谱分析仪 2：x_L(t), x_L(-t), x_L*(t), x_L*(-t)
connect_ports(blk_src,       1, blk_flip,      1);
connect_ports(blk_src,       1, blk_conj,      1);
connect_ports(blk_conj,      1, blk_conj_flip, 1);
connect_ports(blk_src,       1, blk_sa_sym,    1); % Ch1: x_L(t)
connect_ports(blk_flip,      1, blk_sa_sym,    2); % Ch2: x_L(-t)
connect_ports(blk_conj,      1, blk_sa_sym,    3); % Ch3: x_L*(t)
connect_ports(blk_conj_flip, 1, blk_sa_sym,    4); % Ch4: x_L*(-t)

% FM 鉴频验证连线
connect_ports(blk_src,     1, blk_prod,    1);
connect_ports(blk_src,     1, blk_delay,   1);
connect_ports(blk_delay,   1, blk_conj_d,  1);
connect_ports(blk_conj_d,  1, blk_prod,    2);
connect_ports(blk_prod,    1, blk_ang,     1);
connect_ports(blk_ang,     1, blk_gain_fm, 1);
connect_ports(blk_gain_fm, 1, blk_sa_fm,   1);

%% 4. 保存模型
save_system(mdl);
fprintf('[完成] 已生成 Simulink 模型：%s.slx\n', mdl);
fprintf('提示：点击 Simulink 工具栏 Run 即可查看时域波形、PSD 对比及 FM 解调后的复合基带谱（含 19 kHz 导频）。\n');
