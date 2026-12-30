function [x, lvl, matFile] = qpsk_acquire(fc, gainDb, ppm, durS, Fs)
%QPSK_ACQUIRE RTL-SDR 实时采集（唯一实现，exam_live / qpsk_capture 共用）
%
%   [x, lvl, matFile] = qpsk_acquire(fc, gainDb, ppm, durS, Fs)
%
% AGC 关闭、手动增益、ppm 校正；帧长 11024 逐帧收取并打印进度。
% 返回 double 复列向量、电平信息 lvl（peak/rms/建议）、存盘路径 matFile
% （data\exam_live_<fc>MHz_g<gain>_<时间戳>.mat，字段 x16/fc/FsADC/gainDb/ppm/frameLen，
%  与 exam_offline 的读取约定一致）。无信号时（峰值 < 0.05）给出提示但照常返回。
frameLen = 11024;
stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>
fprintf('[acq] RTL 采集：fc=%.4g MHz  Fs=%.4g  增益 %d dB  ppm=%d  时长 %g s\n', ...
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
        fprintf('  %d/%d 帧（%.1f s）峰值 %.3f\n', k, nFr, k*frameLen/Fs, max(abs(frame)));
    end
end
release(rx);
rmsAll = sqrt(rmsRun / numel(xAll));
fprintf('[acq] 完成：实际 %.1f s，全程峰值 %.3f，RMS %.4f', toc(t0), peakAll, rmsAll);
if peakAll > 0.95
    fprintf('  ← 削顶！建议增益 %d dB 重跑\n', gainDb-10);
elseif peakAll < 0.05
    fprintf('  ← 信号过弱或无信号！建议增益 %d dB，或检查发信机/频点\n', gainDb+10);
else
    fprintf('  电平健康\n');
end
lvl = struct('peak', peakAll, 'rms', rmsAll, 'gainDb', gainDb);

x = double(xAll);
if ~exist('data', 'dir'), mkdir('data'); end
matFile = fullfile('data', sprintf('exam_live_%.4gMHz_g%d_%s.mat', fc/1e6, gainDb, stamp));
x16 = int16(xAll * 32767);
FsADC = Fs;
save(matFile, 'x16', 'fc', 'FsADC', 'gainDb', 'ppm', 'frameLen', '-v7');
fprintf('[acq] 原始数据已存 %s\n', matFile);
end
