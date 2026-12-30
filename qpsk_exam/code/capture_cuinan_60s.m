function capture_cuinan_60s(gainDb, ppm, fc, FsADC)
% capture_cuinan_60s —— 实录 60 s 考核信号 + 静态分析
% 用法：capture_cuinan_60s                          % 默认 40 dB / ppm 37 / 450 MHz / 2.4 MS/s
%       capture_cuinan_60s(20, 37, 420e6)           % 指定增益 / ppm / 中心频率
%       capture_cuinan_60s(20, 37, 500e6, 2.0e6)    % 500 kBaud 信号：FsADC 用 2 MS/s（sps=4）
% 采集：FsADC 须为符号率的偶数倍（300 kBaud→2.4M、500 kBaud→2.0M），
%       手动增益（AGC 关，防削顶）、ppm=dongle 标定值
%       帧长 11024、存 int16 复数 mat
% 静态分析：频谱测中心偏移/占用带宽/3dB 带宽 → 符号率验证（RC β=0.5：占用 (1+β)×Rsym）；
%           匹配滤波后星座初看；测得参数存 txt 供解调脚本引用
% 输出：qpsk<fc>_<增益>_<时间戳>.mat + cuinan_capture_<增益>_<时间戳>.png/.txt

if nargin < 1, gainDb = 40; end
if nargin < 2, ppm = 34; end   % 当前 dongle 标定值（正式值在 config.m）
if nargin < 3 || isempty(fc), fc = 450e6; end
if nargin < 4 || isempty(FsADC), FsADC = 2.4e6; end
tagG = sprintf('g%d', gainDb);

%% ---------- 采集参数 ----------
frameLen = 11024;
durS    = 60;
stamp   = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>
outMat  = sprintf('qpsk%.0f_%s_%s.mat', fc/1e6, tagG, stamp);

fprintf('[capture] fc=%.4g MHz  Fs=%.4g  增益 %d dB  ppm=%d  时长 %g s\n', ...
    fc/1e6, FsADC, gainDb, ppm, durS);

rx = comm.SDRRTLReceiver( ...
    'CenterFrequency',     fc, ...
    'SampleRate',          FsADC, ...
    'EnableTunerAGC',      false, ...
    'TunerGain',           gainDb, ...
    'FrequencyCorrection', ppm, ...
    'OutputDataType',      'double', ...
    'SamplesPerFrame',     frameLen);

nFr  = round(durS * FsADC / frameLen);
xAll = complex(zeros(nFr * frameLen, 1, 'single'));
peakAll = 0;  rmsRun = 0;
t0 = tic;
for k = 1:nFr
    frame = rx();                          % 实时采集，60 s 数据约需 60 s+
    xAll((k-1)*frameLen + (1:frameLen)) = single(frame);
    pk = max(abs(frame));
    peakAll = max(peakAll, pk);
    rmsRun  = rmsRun + sum(abs(frame).^2);
    if mod(k, 500) == 0
        fprintf('  %d/%d 帧 (%.1f s)  本段峰值 %.3f\n', k, nFr, k*frameLen/FsADC, pk);
    end
end
release(rx);
rmsAll = sqrt(rmsRun / numel(xAll));
fprintf('[capture] 完成：%.1f s 实际用时，全程峰值 %.3f，RMS %.4f', toc(t0), peakAll, rmsAll);
if peakAll > 0.95
    fprintf('  ← 接近满幅，建议增益降到 %d dB 重录', gainDb-10);
elseif peakAll < 0.05
    fprintf('  ← 信号很弱，建议增益升到 %d dB 重录', gainDb+10);
end
fprintf('\n');

% 存盘（int16 减半体积；回放时 double() 转回）
x16 = int16(xAll * 32767);
save(outMat, 'x16', 'fc', 'FsADC', 'gainDb', 'ppm', 'frameLen', '-v7');
fprintf('[capture] 已存 %s（%d 复样本，int16）\n', outMat, numel(x16));

%% ---------- 静态分析 ----------
x = double(x16) / 32767;
x = x(:);
Fs = FsADC;

% 1) 功率谱：中心偏移 / 占用带宽 / 3dB 带宽
nfft = 16384;
[pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
pdb  = 10*log10(pxx + eps);
pdbS  = movmean(pdb, round(30e3/(Fs/nfft)));     % 30 kHz 平滑（带缘）
pdbS2 = movmean(pdb, round(5e3 /(Fs/nfft)));     % 5 kHz 平滑（3dB）
edgeN = round(numel(f)/6);
floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
inBand  = pdbS > floorDb + 6;
[~, imax] = max(pdbS);
iL = imax; while iL > 1             && inBand(iL-1), iL = iL - 1; end
iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
cOff = (f(iL)+f(iR))/2;
occBW = f(iR) - f(iL);
p3 = max(pdbS2(iL:iR)) - 3;
jL = find(pdbS2(iL:imax) >= p3, 1, 'first') + iL - 1;
if isempty(jL), jL = iL; end
jR = find(pdbS2(iR:-1:imax) >= p3, 1, 'first'); jR = iR - jR + 1;
if isempty(jR), jR = iR; end
bw3 = f(jR) - f(jL);

fprintf('\n---------- 静态分析（第一问答案素材）----------\n');
fprintf('信号中心偏移（相对 %.4g MHz 调谐）： %+.2f kHz\n', fc/1e6, cOff/1e3);
fprintf('占用带宽（底噪+6dB）： %.1f kHz\n', occBW/1e3);
fprintf('3dB 带宽： %.1f kHz\n', bw3/1e3);
fprintf('若 RRC β=0.5：Rsym = 占用/1.5 ≈ %.0f kBaud；3dB ≈ Rsym → %.0f kBaud\n', ...
    occBW/1.5e3, bw3/1e3);

% 2) 匹配滤波后星座初看（sps 由占用带宽自适应：300k@2.4M→8 / 500k@2.0M→4；
%    发端为完整升余弦 RC 成形，收端仍用 RC 形状）
sps = max(2, round(Fs / (occBW/1.5)));
rrcObj = comm.RaisedCosineReceiveFilter('RolloffFactor', 0.5, ...
    'FilterSpanInSymbols', 10, 'InputSamplesPerSymbol', sps, 'DecimationFactor', sps/2);
y = rrcObj(x);
y = y / sqrt(mean(abs(y).^2));
n0 = (0:numel(y)-1).';
% 按测得的中心偏移旋转补偿后取中段画星座（此时未同步，看环形/模糊形态）
y = y .* exp(-1j*2*pi*cOff/(Fs/2)*n0);
seg = y(round(numel(y)/3) : round(numel(y)/3)+2e5);

fig = figure('Visible','off','Position',[60 60 1300 450]);
subplot(1,2,1);
plot(f/1e3, pdb, 'Color',[.72 .72 .72]); hold on;
plot(f/1e3, pdbS, 'b', 'LineWidth', 1.2);
yl = ylim;                                   % 先取值再传参（ylim(1) 是设置不是取值！）
patch([f(iL) f(iR) f(iR) f(iL)]/1e3, [yl(1) yl(1) yl(2) yl(2)], ...
    'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(cOff/1e3, 'r--', sprintf('中心 %+.1f kHz', cOff/1e3));
grid on; xlabel('频率 (kHz)'); ylabel('PSD (dB)');
title(sprintf('实录 60s @%ddB：占用 %.0f kHz，3dB %.0f kHz', gainDb, occBW/1e3, bw3/1e3));
subplot(1,2,2);
plot(real(seg), imag(seg), '.', 'MarkerSize', 2);
grid on; axis square; xlim([-2 2]); ylim([-2 2]);
xlabel('I'); ylabel('Q'); title('RRC 匹配+粗频偏补偿后星座（未同步）');
print(fig, '-dpng', '-r110', sprintf('cuinan_capture_%s_%s.png', tagG, stamp));
close(fig);

% 3) 指标存 txt
fid = fopen(sprintf('cuinan_capture_%s_%s.txt', tagG, stamp), 'w');
fprintf(fid, '文件=%s\nfc=%.6g Hz\nFs=%.6g Hz\n增益=%d dB\nppm校正=%d\n', ...
    outMat, fc, Fs, gainDb, ppm);
fprintf(fid, '时长=%.2f s\n样本数=%d\n全程峰值=%.4f\nRMS=%.5f\n', ...
    numel(x)/Fs, numel(x), peakAll, rmsAll);
fprintf(fid, '中心偏移=%+.2f Hz\n占用带宽=%.1f Hz\n3dB带宽=%.1f Hz\n', ...
    cOff, occBW, bw3);
fprintf(fid, '若β=0.5: Rsym_est=占用/1.5=%.1f kBaud\n', occBW/1.5e3);
fclose(fid);
fprintf('分析图/指标已存（cuinan_capture_%s_%s.png/.txt）\n', tagG, stamp);
disp('=== capture+analyze done ===');
end
