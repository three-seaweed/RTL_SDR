% exam_live.m —— 【方向 A：实发实收一条龙】考试实战入口
% 用法（正式入口走 config.m：run_basic_live / run_adv_live）：
%   R = exam_live(316e6, 20, 34, 60, '', 2.4e6)      % 基础版 200 kBaud：2.4 MS/s（sps=12）
%   R = exam_live(426e6, 20, 34, 60, '', 2.4e6)      % 提高版 300 kBaud：2.4 MS/s（sps=8）
%   R = exam_live(426e6, 20, 34, 60, '口令', 2.4e6)  % 已知口令时直接指定
%   R = exam_live(316e6, 20, 34, 10)                 % 快验：只采 10 s
% 流程：RTL 采集 → 存原始 mat → 静态分析（频谱+第一问参数）→ 解调（符号率/口令全部自动）
%       → 全部图 + decoded.txt + summary.txt → figs_live_<时间戳>/ 目录
% 依赖：qpsk_rx_process.m（同目录）；RTL-SDR 插在 Windows 侧
% 注意：FsADC 须为符号率的偶数倍（RRC 滤波 sps→sps/2 解抽）：200 kBaud→2.4M(12sps)、
%       300 kBaud→2.4M(8sps)、500 kBaud→2.0M(4sps)；AGC 关闭；峰值 >0.95 会提示降增益
function R = exam_live(fc, gainDb, ppm, durS, msgHead, FsADC)
if nargin < 1 || isempty(fc),     fc = 316e6;  end
if nargin < 2 || isempty(gainDb), gainDb = 20; end
if nargin < 3 || isempty(ppm),    ppm = 34;    end   % 当前 dongle 标定值（正式值在 config.m）
if nargin < 4 || isempty(durS),   durS = 60;   end
if nargin < 5, msgHead = ''; end                     % '' = 自动推断口令
if nargin < 6 || isempty(FsADC),  FsADC = 2.4e6; end
Fs = FsADC;                                          % 采集/处理同采样率
frameLen = 11024;
stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>

%% ---------- 1. 采集 ----------
fprintf('[live] RTL 采集：fc=%.4g MHz  Fs=%.4g  增益 %d dB  ppm=%d  时长 %g s\n', ...
    fc/1e6, Fs, gainDb, ppm, durS);
rx = comm.SDRRTLReceiver( ...
    'CenterFrequency',     fc, ...
    'SampleRate',          Fs, ...
    'EnableTunerAGC',      false, ...
    'TunerGain',           gainDb, ...
    'FrequencyCorrection', ppm, ...
    'OutputDataType',      'double', ...
    'SamplesPerFrame',     frameLen);
nFr = round(durS * Fs / frameLen);
xAll = complex(zeros(nFr * frameLen, 1, 'single'));
peakAll = 0;  rmsRun = 0;
t0 = tic;
for k = 1:nFr
    frame = rx();
    xAll((k-1)*frameLen + (1:frameLen)) = single(frame);
    peakAll = max(peakAll, max(abs(frame)));
    rmsRun  = rmsRun  + sum(abs(frame).^2);
    if mod(k, 500) == 0
        fprintf('  %d/%d 帧（%.1f s）峰值 %.3f\n', k, nFr, k*frameLen/Fs, ...
            max(abs(frame)));
    end
end
release(rx);
rmsAll = sqrt(rmsRun / numel(xAll));
fprintf('[live] 完成：实际 %.1f s，全程峰值 %.3f，RMS %.4f', toc(t0), peakAll, rmsAll);
if peakAll > 0.95
    fprintf('  ← 削顶！建议增益 %d dB 重跑\n', gainDb-10);
elseif peakAll < 0.05
    fprintf('  ← 信号过弱！建议增益 %d dB 重跑\n', gainDb+10);
else
    fprintf('  电平健康\n');
end

x16 = int16(xAll * 32767);
FsADC = Fs;                                       % 存盘名与 exam_offline 读取约定一致
if ~exist('data', 'dir'), mkdir('data'); end      % 新录制统一存 data/
matFile = fullfile('data', sprintf('exam_live_%.4gMHz_g%d_%s.mat', fc/1e6, gainDb, stamp));
save(matFile, 'x16', 'fc', 'FsADC', 'gainDb', 'ppm', 'frameLen', '-v7');
fprintf('[live] 原始数据已存 %s\n', matFile);
clear xAll

%% ---------- 2. 静态分析（第一问：频谱） ----------
x = double(x16) / 32767;  x = x(:);
nfft = 16384;
[pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
pdb  = 10*log10(pxx + eps);
pdbS = movmean(pdb, max(9, round(30e3/(Fs/nfft))));
edgeN = round(numel(f)/6);
floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
inBand  = pdbS > floorDb + 6;
[~, imax] = max(pdbS);
iL = imax; while iL > 1             && inBand(iL-1), iL = iL - 1; end
iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
occBW = f(iR) - f(iL);
fprintf('\n[live] 静态分析：中心偏移 %+.2f kHz，占用带宽 %.0f kHz → 符号率 ≈ %.0f kBaud\n', ...
    ((f(iL)+f(iR))/2)/1e3, occBW/1e3, occBW/1.5e3);

%% ---------- 3. 解调（符号率/口令全自动） ----------
P = struct('Rsym', [], 'Message', msgHead, 'NMsg', []);   % Rsym 留空=占用带宽自动推定
R = qpsk_rx_process(x, Fs, P);
if isempty(R.frames)
    fprintf('未解出帧！粗频偏估计 %.2f kHz——检查频率/ppm/增益后重试\n', R.cOffEst/1e3);
    disp('=== exam_live done（失败）===');
    return;
end

%% ---------- 4. 答案表 ----------
sp = R.spec;
fprintf('\n══════════ 考核答案表（实收 %s）══════════\n', stamp);
fprintf('中心频率： %.4g MHz %+.2f kHz\n', fc/1e6, sp.center/1e3);
fprintf('带宽：占用 %.0f kHz；3dB %.0f kHz；6dB %.0f kHz\n', sp.occBW/1e3, R.bw3/1e3, R.bw6/1e3);
if R.RsLineDb >= 6
    fprintf('符号速率：谱宽粗估 %.0f kBaud → 包络谱线 %.3f kHz（高出 %.0f dB）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.RsLine/1e3, R.RsLineDb, R.Rsym/1e3, R.sps);
else
    fprintf('符号速率：谱宽粗估 %.0f kBaud（无包络谱线：RC 成形）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.Rsym/1e3, R.sps);
end
fprintf('脉冲成形：%s β=0.5（滚降沿 0.6·Rsym 处 %.1f dB；判据 RRC≈−7 dB，RC≈−14 dB，阈值 −10）\n', ...
    R.pulse, R.rolloffDb);
fprintf('帧结构：每帧 %d 符号 = 26 bit 头 + %d 条报文（口令 %s）\n', ...
    R.frameSize, R.NMsg, R.detectedMsg);
bers = [R.frames.berMask];
fprintf('解码：%d 帧，真锁 %d 帧，最佳 BER=%.4g\n', ...
    numel(R.frames), sum(bers < 0.1), R.berBest);
fprintf('══════════════════════════════════════════\n');

%% ---------- 5. 产出图与文件 ----------
outDir = sprintf('figs_live_%s', stamp);
if ~exist(outDir, 'dir'), mkdir(outDir); end

% 频谱
fig = figure('Visible','off','Position',[60 60 1000 480]);
plot(f/1e3, pdb, 'Color', [.72 .72 .72]); hold on;
plot(f/1e3, pdbS, 'b', 'LineWidth', 1.3);
yl = ylim;
patch([f(iL) f(iR) f(iR) f(iL)]/1e3, [yl(1) yl(1) yl(2) yl(2)], ...
    'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(sp.center/1e3, 'r--', sprintf('中心 %+.2f kHz', sp.center/1e3));
grid on; xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)');
title(sprintf('实收 %.0f s 频谱：占用 %.0f kHz', durS, occBW/1e3));
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig1_spectrum.png'));
close(fig);

% 星座三节点
mkSc(R.yRrc(1:min(end,2e5)), outDir, 'fig4_const_afterRRC',    '匹配滤波后');
mkSc(R.ySym(1:min(end,2e5)), outDir, 'fig5_const_afterTiming', '定时恢复后');
m0 = R.frames(R.bestFrameIdx).start;
mkSc(R.yCarr(m0:min(m0+R.frameSize-1,end)), outDir, ...
    'fig6_const_afterCarrier', sprintf('载波恢复后（帧 %d 符号）', R.frameSize));

% 相关峰
fig = figure('Visible','off','Position',[60 60 1050 420]);
n8 = min(numel(R.corrAbs), round(3.5*R.frameSize) + 40);
plot(0:n8-1, R.corrAbs(1:n8), 'b'); hold on;
pk = R.peaks(R.peaks <= n8);
plot(pk - 12, R.corrAbs(pk), 'r^', 'MarkerFaceColor', 'r');
grid on; xlabel('符号序号'); ylabel('|相关|');
title(sprintf('帧同步相关峰（帧周期 %d 符号）', R.frameSize));
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig8_preamble_corr.png'));
close(fig);

% decoded.txt / summary.txt
fb = R.frames(R.bestFrameIdx);
fid = fopen(fullfile(outDir, 'decoded.txt'), 'w');
fprintf(fid, '%% 实收解调（fc=%.4g MHz，口令 %s，帧长 %d 符号）\n', ...
    fc/1e6, R.detectedMsg, R.frameSize);
fprintf(fid, '%% 最佳帧：起始编号 %03d，BER=%.4g，报文体 BER=%.4g\n', ...
    fb.cnt, fb.ber, fb.berMask);
fprintf(fid, '\n%s', fb.text);
fclose(fid);

fid = fopen(fullfile(outDir, 'summary.txt'), 'w');
fprintf(fid, 'fc=%.6g MHz\nppm=%d\n增益=%d dB\n峰值=%.3f\nRMS=%.4f\n', ...
    fc/1e6, ppm, gainDb, peakAll, rmsAll);
fprintf(fid, '占用带宽=%.1f kHz\n3dB带宽=%.1f kHz\n6dB带宽=%.1f kHz\n符号速率=%g kBaud（包络谱线 %.3f kHz）\n脉冲成形=%s（滚降沿 %.1f dB）\n', ...
    occBW/1e3, R.bw3/1e3, R.bw6/1e3, R.Rsym/1e3, R.RsLine/1e3, R.pulse, R.rolloffDb);
fprintf(fid, '帧符号数=%d\n口令=%s\n每帧报文=%d\n', ...
    R.frameSize, R.detectedMsg, R.NMsg);
fprintf(fid, '解码帧数=%d\n最佳BER=%.6g\n', numel(R.frames), R.berBest);
fclose(fid);

fprintf('\n----- 最佳帧解码文本（起始编号 %03d）-----\n%s', fb.cnt, fb.text);
fprintf('------------------------------------------------------\n');
fprintf('全部产出已存 %s\n', outDir);
disp('=== exam_live done ===');
end

function mkSc(y, outDir, name, ttl)
fig = figure('Visible','off','Position',[60 60 560 520]);
plot(real(y), imag(y), '.', 'MarkerSize', 3); grid on; axis square;
hold on; plot(sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', ...
    'LineWidth', 1.6, 'MarkerSize', 12);
xlabel('I'); ylabel('Q'); title(ttl); xlim([-2.2 2.2]); ylim([-2.2 2.2]);
print(fig, '-dpng', '-r110', fullfile(outDir, [name '.png']));
close(fig);
end
