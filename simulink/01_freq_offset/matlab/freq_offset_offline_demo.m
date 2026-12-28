function freq_offset_offline_demo
%FREQ_OFFSET_OFFLINE_DEMO  频偏测量原理验证（不需要 RTL-SDR 硬件）
%
% 对应 desktopSDR 书：
%   Appendix A.3 "RTL-SDR Frequency Error Correction"（第 580 页）
%   模型 synch/rtlsdr_ppm/rtlsdr_rx_ppm.slx 中的 MATLAB Function 算法
%
% 做两件事：
%   [A] 合成一个已知频偏的复单音 + 噪声，用书的 FFT 峰值法把它测回来，
%       验证"分辨率 = fs/NFFT"和 ±1 bin 的测量精度；
%   [B] 读入书配套的 RTL-SDR 实录数据 wfm_stereo_150kHzoffset.mat
%       （录制时故意把接收中心频率偏离电台 150 kHz），
%       分别用"单音法(书原法)"和"重心法(长平均功率谱)"估计频偏，
%       两者之差即录制设备的真实频偏 → 折算成 ppm。
%
% 用法：把本文件放到任意目录，直接运行
%   >> freq_offset_offline_demo
% 若 [B] 找不到录音文件，请修改下面 BOOK_REC_DATA 路径（Windows 下书库
% 在 D:\Program Files\desktopSDR_supportFiles_v2_0__2021a）。

%% ---------- 可调参数 ----------
BOOK_REC_DATA = ['D:\Program Files\desktopSDR_supportFiles_v2_0__2021a' ...
    '\fm\rtlsdr_rx\rec_data\wfm_stereo_150kHzoffset.mat'];
FC_HZ    = 100e6;      % [B] 录音时调谐的标称中心频率（用于折算 ppm）
SYNTH_FS = 2.4e6;      % [A] 合成信号采样率（RTL-SDR 常用 2.4 MHz）
SYNTH_F0 = 1.9e3;      % [A] 合成的已知频偏（≈100MHz 下 19ppm 对应的量级）
NFFT     = 8192;       % FFT 长度（书原值）

%% ---------- [A] 合成单音自测 ----------
fprintf('===== [A] 合成单音自测（书 Appendix A.3 算法） =====\n');
fprintf('设定频偏 = %+.2f Hz, fs = %.1f MHz, NFFT = %d, 分辨率 = %.2f Hz\n', ...
    SYNTH_F0, SYNTH_FS/1e6, NFFT, SYNTH_FS/NFFT);

rng(42);
n  = NFFT*8;
t  = (0:n-1).'/SYNTH_FS;
sig = exp(1i*2*pi*SYNTH_F0*t) ...                       % 复单音
    + (randn(n,1)+1i*randn(n,1))/sqrt(2)*10^(-20/20);  % 20 dB SNR 噪声

est = fft_peak(sig(1:NFFT), SYNTH_FS, NFFT);
fprintf('FFT 峰值法测得 = %+.2f Hz, 误差 = %+.2f Hz（应 ≤ 1 个 bin）\n\n', ...
    est, est-SYNTH_F0);

%% ---------- [B] 书实录数据分析 ----------
fprintf('===== [B] 书实录数据 %s =====\n', BOOK_REC_DATA);
if exist(BOOK_REC_DATA, 'file') ~= 2
    fprintf('找不到录音文件，跳过 [B]。请检查 BOOK_REC_DATA 路径。\n');
    return;
end

S  = load(BOOK_REC_DATA);       % v7.3 (HDF5) .mat，MATLAB 原生可读
ts = S.rtlsdr_data;             % 书 rtlsdr_save_data.slx 存的 timeseries
iq = squeeze(ts.Data);          % (每帧采样数 × 帧数) 复矩阵
fr = size(iq,1);
fs = fr / median(diff(ts.Time));          % 帧时间差 → 采样率
fprintf('数据 %d 帧 × %d 采样, fs = %.0f kHz\n', size(iq,2), fr, fs/1e3);

% --- 方法 1：书的单音法（短窗 FFT 找峰，对宽带 FM 台会抖动）---
x_tail = reshape(iq(:, end-63:end), 1, []);      % 最后 64 帧摊平（按时间序）
f_peak = fft_peak(x_tail, fs, min(fr,4096));

% --- 方法 2：重心法（长平均功率谱 + 功率重心，对 FM 台稳定）---
[f_ctr, P, fax] = fm_centroid(iq(:, end-511:end), fs, min(fr,4096));

fprintf('单音法（书原法, 64 帧找峰）  = %+8.2f kHz\n', f_peak/1e3);
fprintf('重心法（512 帧平均功率谱）  = %+8.2f kHz\n', f_ctr/1e3);
resid = f_ctr - 150e3;                     % 录音已知故意偏 150 kHz
fprintf('已知录音偏移 150.000 kHz → 设备真实频偏 ≈ %+.0f Hz\n', resid);
fprintf('折算校正量 e_ppm = round(%+.2f) = %+d ppm  @ fc = %.0f MHz\n\n', ...
    -resid/(FC_HZ*1e-6), round(-resid/(FC_HZ*1e-6)), FC_HZ/1e6);

%% ---------- 画平均功率谱 ----------
figure('Name','频偏测量','Color','w');
plot(fax/1e3, 10*log10(P/max(P)));
xlabel('基带频率 (kHz)'); ylabel('归一化功率 (dB)');
title(sprintf('wfm\_stereo\_150kHzoffset 实录平均谱：峰/重心法测得 %+.1f / %+.1f kHz', ...
    f_peak/1e3, f_ctr/1e3));
xline(f_peak/1e3,'--','单音法');
xline(f_ctr/1e3,'-.','重心法','LabelOrientation','horizontal');
xlim([-fs/2e3, fs/2e3]); grid on;
end

%% ================= 子函数 =================
function f_off = fft_peak(x, fs, nfft)
% 书 rtlsdr_rx_ppm.slx 中 MATLAB Function 块的等价实现：
% fftshift 后取最大幅值谱线，位置 × 频率分辨率 = 频偏
x = x(:) - mean(x);                       % 去 DC（书里用 Mean+Subtract 实现）
delta_f  = fs/nfft;
fft_sig  = fftshift(fft(x(1:nfft), nfft));
[~, k]   = max(fft_sig);                  % max 对复数按 |.| 比较
f_off    = (k-1-nfft/2)*delta_f;
end

function [f_ctr, P, fax] = fm_centroid(frames, fs, nfft, thr_db)
% FM 广播电台是宽带谱，长期平均谱近似对称于载波 →
% 取峰两侧 -thr_db 范围(blob)内的功率重心作为载波中心估计
if nargin < 4, thr_db = -15; end
P = zeros(nfft,1);
for k = 1:size(frames,2)
    P = P + abs(fftshift(fft(frames(:,k), nfft))).^2;
end
fax = ((0:nfft-1).' - nfft/2) * (fs/nfft);
[~, k] = max(P);
thr = max(P)*10^(thr_db/10);
lo = k; while lo > 1      && P(lo-1) > thr, lo = lo - 1; end
hi = k; while hi < nfft   && P(hi+1) > thr, hi = hi + 1; end
f_ctr = sum(fax(lo:hi).*P(lo:hi)) / sum(P(lo:hi));
end

% ----------------------------------------------------------------------
% 算法出处：R. W. Stewart et al., "Software Defined Radio using MATLAB &
% Simulink and the RTL-SDR", 2nd Ed., Strathclyde Academic Media, 2022.
% 书中示例文件按其附带的许可证授权（见 support files 根目录
% desktopSDR_software_license_agreement.txt）。本文件为学习重写版。
% ----------------------------------------------------------------------
