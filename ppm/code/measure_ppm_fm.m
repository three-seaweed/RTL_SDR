function measure_ppm_fm(fc, gain_db)
%MEASURE_PPM_FM  用 FM 广播电台当"标准频率源"，实测你这只 RTL-SDR 的 ppm 误差
%
%   measure_ppm_fm               % 默认 fc=98.0 MHz, gain=42 dB
%   measure_ppm_fm(101.7e6, 45)  % 指定电台标称频率与增益
%
% 背景：RTL-SDR 的 28.8 MHz 晶振便宜，误差常在 ±20~100 ppm 量级。FM 广播
% 电台的载波锚定在高精度频率标准上，可以当作参考源：把 RTL-SDR 调到某台
% 的标称频率，收到的基带谱若整体偏离 0 Hz，这个偏移就是设备频偏。
%
% 对应 desktopSDR 书：Appendix A.3（第 580 页，书里用 PLUTO 发单音作参考源，
% 这里改用 FM 电台，不需要 PLUTO）。
%
% 流程：
%   1) comm.SDRRTLReceiver 以 fs=2.4 MHz 采集，长平均功率谱 + 功率重心
%      估计电台中心 → f_offset (Hz)
%   2) e_ppm = round( -f_offset / (fc × 10^-6) )   （书式 A.1 的校正约定）
%   3) 自动验证：把 e_ppm 填回 FrequencyCorrection 再测一次，应回到 0 Hz
%
% 从 WSL 调 Windows MATLAB 跑（脚本需放在 Windows 可见目录）：
%   "/mnt/d/Program Files/MATLAB/R2024a/bin/matlab.exe" -wait -batch \
%       "cd('C:\\Users\\28624\\sdr_work'); measure_ppm_fm(101.7e6, 45)" \
%       -logfile meas.log
% 不知道选哪个台？先跑 scan_fm_stations 找本地强台。

%% ---------- 参数（可用函数参数覆盖）----------
if nargin < 1 || isempty(fc),     FC = 103.9e6; else, FC = fc;     end
if nargin < 2 || isempty(gain_db), GAIN_DB = 42; else, GAIN_DB = gain_db; end
FS        = 2.4e6;    % 采样率（RTL-SDR 有效范围 0.9~3.2 MHz 内）
FRMLEN    = 4096;     % 每帧采样数
MEAS_S1   = 15;       % 第一遍测量时长（秒），晶振预热后可短些
MEAS_S2   = 8;        % 第二遍验证时长（秒）
NFFT      = 4096;     % 谱分析 FFT 长度（分辨率 = FS/NFFT ≈ 586 Hz）

%% ---------- 设备自检 ----------
try
    info = sdrinfo;
catch
    error('sdrinfo 不可用：RTL-SDR 支持包没装好，见 README「环境准备」。');
end
if isempty(info)
    error('未检测到 RTL-SDR。检查 USB 与驱动（Windows 需先用 Zadig 换 WinUSB）。');
end
if isfield(info, 'RadioAddress')
    fprintf('检测到 RTL-SDR: %s\n', info(1).RadioAddress);
else
    fprintf('检测到 RTL-SDR。\n');
end

%% ---------- 第一遍：测频偏 ----------
fprintf('\n[1/2] fc = %.4f MHz, 采集 %d s ...（预热 1 分钟后数值更稳）\n', ...
    FC/1e6, MEAS_S1);
[f_off, P, fax] = collect_and_estimate(FC, 0, GAIN_DB, MEAS_S1);
e_ppm = double(round(-f_off / (FC * 1e-6)));   % double：FrequencyCorrection 参数要求
fprintf('  电台中心估计 f_offset = %+.1f Hz (%+.3f kHz)\n', f_off, f_off/1e3);
fprintf('  → 建议校正量 e_ppm = %d ppm\n', e_ppm);

%% ---------- 第二遍：填入校正后验证 ----------
fprintf('\n[2/2] 设 FrequencyCorrection = %+d ppm 再测 %d s 验证...\n', e_ppm, MEAS_S2);
[f_off2, P2, fax2] = collect_and_estimate(FC, e_ppm, GAIN_DB, MEAS_S2);
fprintf('  校正后残余频偏 = %+.1f Hz（理想接近 0；几百 Hz 内都算正常）\n', f_off2);

%% ---------- 结果与用法 ----------
fig = figure('Name','FM 台标定 ppm','Color','w','Visible','on');
subplot(2,1,1);
plot(fax/1e3, 10*log10(P/max(P))); grid on;
xlabel('基带频率 (kHz)'); ylabel('归一化功率 (dB)');
title(sprintf('校正前：电台偏在 %+.1f kHz', f_off/1e3)); xline(f_off/1e3,'--');
subplot(2,1,2);
plot(fax2/1e3, 10*log10(P2/max(P2))); grid on;
xlabel('基带频率 (kHz)'); ylabel('归一化功率 (dB)');
title(sprintf('校正后（%+d ppm）：残余 %+.0f Hz', e_ppm, f_off2)); xline(f_off2/1e3,'--');
try   % 无界面(-batch)环境下把图存成 PNG，方便从 WSL 侧查看
    png = fullfile(fileparts(mfilename('fullpath')), ...
        sprintf('ppm_result_fc%.3fMHz_gain%ddB.png', FC/1e6, GAIN_DB));
    exportgraphics(fig, png, 'Resolution', 130);
    fprintf('\n频谱对比图已保存：%s\n', png);
catch
end

fprintf(['\n结论：这只 RTL-SDR 的校正量约为 %+d ppm。\n' ...
    '  • 脚本使用：comm.SDRRTLReceiver(..., ''FrequencyCorrection'', %+d)\n' ...
    '  • Simulink：RTL-SDR Receiver 块 → Frequency correction (ppm) = %+d\n' ...
    '  • GNU Radio：RTL-SDR Source → ppm 校正 = %d\n' ...
    '注意：ppm 会随温度缓慢漂移，数字接收机用前建议重测。\n'], ...
    e_ppm, e_ppm, e_ppm, e_ppm);
end

%% ================= 子函数 =================
function [f_ctr, P, fax] = collect_and_estimate(fc, ppm, gain_db, dur_s)
% 采集 dur_s 秒，长平均功率谱 + 峰两侧 -15dB blob 的功率重心
rx = comm.SDRRTLReceiver( ...
    '0', ...                          % 第一只设备的 RadioID
    'CenterFrequency',     fc, ...
    'EnableTunerAGC',      false, ... % 手动增益（AGC 会抬噪底，不利测量）
    'TunerGain',           gain_db, ...
    'SampleRate',          2.4e6, ...
    'SamplesPerFrame',     4096, ...
    'OutputDataType',      'single', ...
    'FrequencyCorrection', ppm);
cleanupObj = onCleanup(@() release(rx));

nfft   = 4096;
P      = zeros(nfft,1);
nframe = round(dur_s * 2.4e6 / 4096);
for k = 1:nframe
    x  = rx();
    P  = P + abs(fftshift(fft(x, nfft))).^2;
    if mod(k, max(1, round(nframe/4))) == 0    % 每完成 1/4 汇报一次进度
        fprintf('    进度 %3d%%\n', round(100*k/nframe));
    end
end
fax = ((0:nfft-1).' - nfft/2) * (2.4e6/nfft);
[~, k] = max(P);
thr = max(P) * 10^(-15/10);
w  = round(120e3 / (2.4e6/nfft));        % FM 信道就 ~200kHz 宽：
lo = max(k - w, 1);  hi = min(k + w, nfft);  % blob 硬限制在峰 ±120kHz 内，
lo0 = k; while lo0 > lo   && P(lo0-1) > thr, lo0 = lo0-1; end  % 防止邻台谱肩
hi0 = k; while hi0 < hi   && P(hi0+1) > thr, hi0 = hi0+1; end  % 在衰落时混进来
lo = lo0; hi = hi0;
f_ctr = sum(fax(lo:hi).*P(lo:hi)) / sum(P(lo:hi));
if abs(f_ctr) > 30e3                      % 30kHz 在 FM 频段 ≈ 340ppm，
    warning(['测得频偏 %.1f kHz 过大——fc=%g MHz 处可能没有电台' ...
        '（或压到了杂散/邻台）。请用 scan_fm_stations 重选台。'], ...
        f_ctr/1e3, fc/1e6);
end
end

% ----------------------------------------------------------------------
% 方法出处：R. W. Stewart et al., "Software Defined Radio using MATLAB &
% Simulink and the RTL-SDR", 2nd Ed., Strathclyde Academic Media, 2022
% (Appendix A.3)。本文件为针对"无 PLUTO、用 FM 台作参考源"的学习改写版。
% ----------------------------------------------------------------------
