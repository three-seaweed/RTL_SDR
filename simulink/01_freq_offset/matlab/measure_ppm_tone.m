function measure_ppm_tone(fc_rtlsdr, gain_db, dur_s, tone_bb_hz, ref_rf_hz, fs)
%MEASURE_PPM_TONE  单音法测 RTL-SDR ppm（书 Appendix A.3 的接收端复刻）
%
%   measure_ppm_tone                                  % 默认 = 本项目当前配置
%   measure_ppm_tone(433.55e6, 40, 12, 100e3, 433.65e6)
%
% 当前项目配置（2026-12-01）：
%   PLUTO LO = 433.55 MHz（读回精确）+ 基带 +100 kHz 单音 → 单音标称 RF = 433.65 MHz
%   RTL 调到 PLUTO 的 LO（433.55），单音落在基带 +100 kHz 干净区，远离 DC 泄漏尖峰。
%
% 参数含义：
%   fc_rtlsdr : RTL 调谐频率 = 单音标称 RF − 想要的基带偏移（本项目 433.55e6）
%   tone_bb_hz: 单音标称基带偏移，搜索窗 = 此值 ± 25 kHz（本项目 100e3）
%   ref_rf_hz : 单音标称 RF —— ppm 公式的参考（本项目 433.65e6）。
%               注意：必须是"单音的射频频率"，不是 RTL 的调谐频率！
%               （教训：参考填成调谐频率会把 100 kHz 基带偏移当成频偏，
%               报出 +230 ppm 一类的荒唐值）
%   fs        : 采样率，默认 300e3（bin=36.6 Hz；谱窗 ±150 kHz，单音 +100k
%               离边 50k。合法区间 (225k,300k] ∪ (900k,3.2M]，勿用中间禁区）
%
% 测量原理：RTL LO 误差 ε(ppm) 使谱峰实测偏移 m = 标称偏移 + fc·(δp_eff − ε)。
%   ppm_meas = (fc + m − ref_rf)/ref_rf × 1e6     （= δp_eff − ε，含发端误差）
%   校正量   = −round(ppm_meas)                    （填回 FrequencyCorrection）
%
% 算法 = 书 rtlsdr_rx_ppm.slx 的 argmax 找峰 + 增强：
%   ① 去每帧均值（书两级去 DC 的等价一行）；
%   ② 只在预期偏移 ±25 kHz 窗内找峰——无窗 argmax 会抓带边伪影/ISM 突发
%     （实测教训：−50 kHz 遥控器突发、+1181 kHz fftshift 折叠伪影都报过荒唐值）；
%   ③ 三点抛物线插值 → 亚 bin 精度；
%   ④ 峰 SNR < 8 dB 或 |ppm| > 200 时拒绝输出校正结论（噪声不算数）。
%
% 从 WSL 跑：
%   cp measure_ppm_tone.m /mnt/c/Users/28624/sdr_work/
%   cd /mnt/c/Users/28624/sdr_work
%   "/mnt/d/Program Files/MATLAB/R2024a/bin/matlab.exe" -wait -batch ^
%       "measure_ppm_tone" -logfile tone.log

if nargin < 1 || isempty(fc_rtlsdr),  FC = 433.55e6; else, FC = fc_rtlsdr;  end
if nargin < 2 || isempty(gain_db),    GAIN = 40;       else, GAIN = gain_db; end
if nargin < 3 || isempty(dur_s),      DUR  = 12;       else, DUR  = dur_s;   end
if nargin < 4 || isempty(tone_bb_hz), TB  = 100e3;    else, TB  = tone_bb_hz; end
if nargin < 5 || isempty(ref_rf_hz),  REF = 433.65e6; else, REF = ref_rf_hz; end
if nargin < 6 || isempty(fs),         FS  = 300e3;     else, FS  = fs;       end

FRMLEN = 4096;  NFFT = 8192;
fax  = ((0:NFFT-1).' - NFFT/2) * (FS/NFFT);       % bin 中心频率（fftshift 后）
mask = abs(fax - TB) <= 25e3;                     % 只在预期偏移 ±25 kHz 窗内找峰
if FS/2 <= abs(TB) + 30e3
    error('谱窗 ±%.0f kHz 装不下预期偏移 %+g kHz（留 30 kHz 边距），请增大 fs。', ...
        FS/2e3, TB/1e3);
end

%% ---------- 设备自检 ----------
try, info = sdrinfo; catch ME, error('sdrinfo 失败：%s', ME.message); end
if isempty(info), error('未检测到 RTL-SDR。'); end
fprintf('检测到 RTL-SDR (R820T)。fc = %.4f MHz, 增益 %.0f dB, fs = %.0f kHz, 采集 %d s x2\n', ...
    FC/1e6, GAIN, FS/1e3, DUR);
fprintf('参考：单音标称 RF = %.4f MHz（搜索窗 %.0f±25 kHz）\n', REF/1e6, TB/1e3);

%% ---------- 第一遍：测频偏 ----------
[f_off, P, snr_db] = collect(FC, 0, GAIN, DUR, FS, FRMLEN, NFFT, fax, mask);
fprintf('\n[1/2] 单音谱峰 = %+.1f Hz（预期标称 %+g Hz，bin=%.1f Hz）\n', f_off, TB, FS/NFFT);
fprintf('      峰高出噪底 %.1f dB\n', snr_db);
if snr_db < 8
    error(['峰不明显（SNR %.1f dB < 8dB）——搜索窗内没有可信单音。' ...
        '可能原因：发射端没开/频率不符/增益太低/窗位置填错。' ...
        '先跑 probe_tone2(%.4f*1e6) 用多 LO 探针定位单音真实频率。'], ...
        snr_db, REF/1e6);
end
f_rtlsdr_est = FC + f_off;                        % RTL 对单音绝对频率的估计
ppm_meas     = double(f_rtlsdr_est - REF) / REF * 1e6;   % 参考 = 单音标称 RF
if abs(ppm_meas) > 200
    error('测得 %+.0f ppm 超出 RTL 物理可能（|ppm|≤200）——峰大概率是干扰，拒绝输出。', ...
        ppm_meas);
end
ppm_correct  = double(-round(ppm_meas));          % FrequencyCorrection 只收 double 整数
fprintf('      RTL 估计单音 RF = %.6f MHz\n', f_rtlsdr_est/1e6);
fprintf('      ppm = (f_rtlsdr−%.2fMHz)/%.2fMHz×1e6 = %+.3f ppm  （δp_eff − δ_r）\n', ...
    REF/1e6, REF/1e6, ppm_meas);
fprintf('      建议校正量 = %+d ppm\n', ppm_correct);

%% ---------- 第二遍：回填验证 ----------
fprintf('\n[2/2] FrequencyCorrection = %+d，再采 %d s 验证...\n', ppm_correct, DUR);
[f_off2, ~, snr2] = collect(FC, ppm_correct, GAIN, DUR, FS, FRMLEN, NFFT, fax, mask);
resid = f_off2 - TB;
fprintf('      校正后峰位 = %+.1f Hz（预期 %+g Hz，残余 %+.1f Hz）\n', f_off2, TB, resid);
tol = FS/NFFT/2 + 0.5 * abs(REF) * 1e-6;          % bin 半宽 + ppm 取整（±0.5ppm）误差
if snr2 < 8
    error('验证遍 SNR 仅 %.1f dB——回填后峰丢了，校正结果不可信。', snr2);
end
if abs(resid) <= tol
    fprintf('      ✅ 验证通过（容差 ±%.0f Hz = bin/2 + 0.5ppm 取整）\n', tol);
else
    warning('残余 %+.0f Hz 超出容差 ±%.0f Hz——峰可能受干扰，建议重跑或用 probe 复核。', ...
        resid, tol);
end

%% ---------- 结果 ----------
figure('Name','单音 ppm 测量','Color','w');
plot(fax/1e3, 10*log10(P/max(P))); grid on; hold on;
xline(f_off/1e3,'--',sprintf('峰 %+.0f Hz', f_off));
xline(TB/1e3,':','标称偏移');
xlabel('基带频率 (kHz)'); ylabel('归一化功率 (dB)');
title(sprintf('单音标称 %.4f MHz：%+.2f ppm（校正量 %+d ppm，残余 %+.0f Hz）', ...
    REF/1e6, ppm_meas, ppm_correct, resid));
try
    png = fullfile(fileparts(mfilename('fullpath')), ...
        sprintf('tone_ppm_fc%.4fMHz.png', REF/1e6));
    exportgraphics(gcf, png, 'Resolution', 130);
    fprintf('\n谱图已保存：%s\n', png);
catch
end
fprintf(['\n结论：单音法组合误差 δp_eff − δ_r = %+.2f ppm（参考 %.4f MHz），' ...
    '建议校正量 %+d ppm。\n注意：此值含发端误差。本机 RTL 自身 δ_r ≈ %+d ppm' ...
    '（FM 台/USRP 标定），差值 ≈ %+.1f ppm 属于发端（AD9361/TX 采样率缩放）。\n'], ...
    ppm_meas, REF/1e6, ppm_correct, 37, ppm_meas + 37);
end

%% ================= 子函数 =================
function [f_peak, P, snr_db] = collect(fc, ppm, gain_db, dur_s, fs, frmlen, nfft, fax, mask)
rx = comm.SDRRTLReceiver('0', ...
    'CenterFrequency',     fc, ...
    'EnableTunerAGC',      false, ...
    'TunerGain',           gain_db, ...
    'SampleRate',          fs, ...
    'SamplesPerFrame',     frmlen, ...
    'OutputDataType',      'single', ...
    'FrequencyCorrection', ppm);
cleanup = onCleanup(@() release(rx));

P = zeros(nfft,1);
n = round(dur_s * fs / frmlen);
for k = 1:n
    x = rx();
    x = x - mean(x);                              % 去 DC（书两级去 DC 的等价一行）
    P = P + abs(fftshift(fft(x, nfft))).^2;       % 必须 fftshift：fax/mapping 按居中排列
    if mod(k, max(1,round(n/4))) == 0
        fprintf('    进度 %3d%%\n', round(100*k/n));
    end
end
Pm = P;  Pm(~mask) = 0;                           % 窗外置零再找峰
[~, k0] = max(Pm);
% 三点抛物线插值（对数域），亚 bin 精度
a = P(k0-1); b = P(k0); c = P(k0+1);
delta = 0.5*(a-c)/(a-2*b+c);                      % ∈ (−0.5, 0.5)
f_peak = ((k0-1) + delta - nfft/2) * (fs/nfft);   % (k−1−N/2+δ)·fs/N
snr_db = 10*log10(b / median(P));
if snr_db < 8                                      % 峰太弱 → 列出全谱强峰辅助诊断
    fprintf('    [诊断] 搜索窗内无可信峰，全谱 >6dB 的峰：\n');
    k = 3;  shown = 0;
    while k < nfft-3 && shown < 12
        if 10*log10(P(k)/median(P)) > 6 && P(k) >= P(k-1) && P(k) >= P(k+1)
            fprintf('      %+10.1f kHz  %5.1f dB\n', fax(k)/1e3, ...
                10*log10(P(k)/median(P)));
            shown = shown + 1;  k = k + 50;
        else
            k = k + 1;
        end
    end
end
end
