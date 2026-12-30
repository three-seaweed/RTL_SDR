function out = scan_new_band(f1, f2, varargin)
%SCAN_NEW_BAND 频带扫描找信号：逐频点测占用带宽/谱中心，命中点精测并给采样率建议
%
%   out = scan_new_band(f1, f2, 'Name', Value, ...)
%
% f1/f2 扫描起止频率 [Hz]（默认 310–320 MHz，步进 2 MHz）；未命中自动扩围 ±4 MHz
% 并把增益提高 20 dB 重扫一遍。参数（见 qpsk_opts）：
%   'extra' 附加复核频点（如已外测的提高版 426e6；A/B 两次看稳定性）
%   'gain'/'ppm'/'fs' 采集参数（缺省取 config.m，与实收一致）
% 每个频点驻留 ~0.28 s @2.4 MS/s；命中（峰值超底噪 10 dB 且占用 >120 kHz）加长
% 驻留 1.26 s 精测。产出：logs\scan_new_band_<时间戳>.txt。
if nargin < 1 || isempty(f1), f1 = 310e6; end
if nargin < 2 || isempty(f2), f2 = 320e6; end
opt = qpsk_opts(struct(), varargin{:});
Fs = opt.fs;  frameLen = 11024;

if ~exist('logs', 'dir'), mkdir('logs'); end
stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>
fidL = fopen(fullfile('logs', ['scan_new_band_' stamp '.txt']), 'w');

plog(fidL, '=== scan_new_band %s：%.0f–%.0f MHz，Fs=%.1f MS/s，增益 %d dB，ppm=%d ===', ...
    stamp, f1/1e6, f2/1e6, Fs/1e6, opt.gain, opt.ppm);

rx = comm.SDRRTLReceiver('SampleRate', Fs, 'EnableTunerAGC', false, ...
    'TunerGain', opt.gain, 'FrequencyCorrection', opt.ppm, ...
    'OutputDataType', 'double', 'SamplesPerFrame', frameLen);

% ---- 1) 第一遍扫描（步进 2 MHz，驻留 0.28 s）----
plog(fidL, '---- 第 1 遍扫描 %.0f–%.0f MHz（增益 %d dB）----', f1/1e6, f2/1e6, opt.gain);
plog(fidL, '%10s %+12s %10s %10s %10s %8s', 'fc/MHz', 'center/kHz', ...
    'occ/kHz', 'Rsym/kBd', 'peak/dB', 'rms');
hits = zeros(0, 4);
for fc = (f1/1e6:2:f2/1e6)*1e6
    [cOff, occ, peakEx, rmsV] = probe(rx, fc, 60, Fs, frameLen);
    det = peakEx > 10 && occ > 120e3;
    tag = ''; if det, tag = '  <== 命中'; end
    plog(fidL, '%10.1f %+12.2f %10.1f %10.1f %10.1f %8.4f%s', ...
        fc/1e6, cOff/1e3, occ/1e3, occ/1.5e3, peakEx, rmsV, tag);   % Rsym 粗估按 β=0.5
    if det, hits(end+1, :) = [fc cOff occ peakEx]; end %#ok<AGROW>
end

% ---- 2) 未命中则扩围 ±4 MHz 并提增益重扫 ----
if isempty(hits)
    plog(fidL, '---- 未命中：扩围 %.0f–%.0f MHz，增益提至 %d dB 重扫 ----', ...
        (f1-4e6)/1e6, (f2+4e6)/1e6, opt.gain + 20);
    release(rx);  rx.TunerGain = opt.gain + 20;
    for fc = ((f1-4e6)/1e6:2:(f2+4e6)/1e6)*1e6
        [cOff, occ, peakEx, rmsV] = probe(rx, fc, 60, Fs, frameLen);
        det = peakEx > 10 && occ > 120e3;
        tag = ''; if det, tag = '  <== 命中'; end
        plog(fidL, '%10.1f %+12.2f %10.1f %10.1f %10.1f %8.4f%s', ...
            fc/1e6, cOff/1e3, occ/1e3, occ/1.5e3, peakEx, rmsV, tag);
        if det, hits(end+1, :) = [fc cOff occ peakEx]; end %#ok<AGROW>
    end
end

% ---- 3) 命中点精测（0.1 MHz 栅格归并，驻留 1.26 s）----
if isempty(hits)
    plog(fidL, '!! %.0f–%.0f MHz 全频段未发现占用>120 kHz 的信号——请确认发信机已开机', ...
        (f1-4e6)/1e6, (f2+4e6)/1e6);
else
    seen = [];
    for ih = 1:size(hits, 1)
        fcT = round((hits(ih, 1) + hits(ih, 2)) / 1e5) * 1e5;   % 真实中心归 0.1 MHz 栅格
        if any(abs(seen - fcT) < 1e5), continue; end
        seen(end+1) = fcT; %#ok<AGROW>
        report(rx, fidL, sprintf('命中精测%d', ih), fcT, 550, Fs, frameLen);
    end
end

% ---- 4) 附加复核频点（A/B 两次看稳定性；如提高版外测 426.0747 → 调 426.000 预期偏移 +74.7 kHz）----
if ~isempty(opt.extra)
    plog(fidL, '---- 附加复核 @%.4f MHz（A/B 两次看稳定性）----', opt.extra/1e6);
    report(rx, fidL, '复核A', opt.extra, 550, Fs, frameLen);
    report(rx, fidL, '复核B', opt.extra, 550, Fs, frameLen);
end

release(rx);
fclose(fidL);
out = struct('hits', hits, 'log', fullfile('logs', ['scan_new_band_' stamp '.txt']));
disp('SCAN_DONE');
end

function [cOff, occ, peakEx, rmsV] = probe(rx, fc, nFr, Fs, frameLen)
% 调到 fc 抓 nFr 帧 → 谱分析：谱中心偏移 / 占用带宽 / 峰值超出底噪 dB / RMS
release(rx);
rx.CenterFrequency = fc;
buf = complex(zeros(nFr*frameLen, 1, 'single'));
for k = 1:nFr
    buf((k-1)*frameLen + (1:frameLen)) = rx();
end
x = double(buf);  x = x(:);
rmsV = sqrt(mean(abs(x).^2));
nfft = 4096;
[pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
pdbS = movmean(10*log10(pxx + eps), max(5, round(30e3/(Fs/nfft))));
edgeN = round(numel(f)/6);
floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
inB = pdbS > floorDb + 6;
[~, im] = max(pdbS);
iL = im; while iL > 1             && inB(iL-1), iL = iL - 1; end
iR = im; while iR < numel(inB) && inB(iR+1), iR = iR + 1; end
cOff = (f(iL) + f(iR)) / 2;
occ  = f(iR) - f(iL);
peakEx = max(pdbS) - floorDb;
end

function report(rx, fidL, tag, fc, nFr, Fs, frameLen)
[cOff, occ, peakEx, rmsV] = probe(rx, fc, nFr, Fs, frameLen);
rsEst = occ / 1.5;
sps24 = round(Fs / rsEst);
sps20 = round(2.0e6 / rsEst);
plog(fidL, '[%s] 调谐 %.4f MHz：中心偏移 %+.2f kHz → 真实中心 %.6f MHz', ...
    tag, fc/1e6, cOff/1e3, (fc + cOff)/1e6);
plog(fidL, '    占用 %.1f kHz → Rs≈%.1f kBaud；峰值超出底噪 %.1f dB，RMS %.4f', ...
    occ/1e3, rsEst/1e3, peakEx, rmsV);
if mod(sps24, 2) == 0 && abs(Fs/sps24 - rsEst)/max(rsEst, 1) < 0.02
    plog(fidL, '    采样率建议：2.4 MS/s（sps=%d，Rsym=%.0f kBaud）可用', ...
        sps24, Fs/sps24/1e3);
elseif mod(sps20, 2) == 0 && abs(2.0e6/sps20 - rsEst)/max(rsEst, 1) < 0.02
    plog(fidL, '    采样率建议：2.4 MS/s 不匹配（sps=%d），改用 2.0 MS/s（sps=%d，Rsym=%.0f kBaud）', ...
        sps24, sps20, 2.0e6/sps20/1e3);
else
    plog(fidL, '    采样率建议：2.4/2.0 MS/s 均非偶数倍（sps=%d/%d），需按 Rs≈%.1f kBaud 另选 %.2f MS/s（8 倍、偶数）', ...
        sps24, sps20, rsEst/1e3, round(8*rsEst/1e5)*1e5/1e6);
end
end

function plog(fidL, fmt, varargin)
s = sprintf(fmt, varargin{:});
fprintf('%s\n', s);
fprintf(fidL, '%s\n', s);
end
