function R = run_qpsk_live(fc, gainDb, durS, ppm)
% RUN_QPSK_LIVE  考试在线接收：RTL-SDR 实采 QPSK → 同一接收链解调出文本/BER
%
%   run_qpsk_live                 % 默认 432 MHz / 增益30dB / 10 s / ppm=34
%   run_qpsk_live(433.5e6, 40)    % 考试给出的频率不同时改第一参
%   R = run_qpsk_live(...)        % 返回结果结构体
%
% 也可回放已保存的采集文件：run_qpsk_live('qpsk_live_432MHz_20261210.mat')
%
% 采前检查：
%   · SampleRate=2 MHz 必须落在 RTL 合法区 (225k,300k]∪(900k,3.2M] ✓
%   · EnableTunerAGC 必须 false，否则 TunerGain 不生效（AGC 会顶到削顶）
%   · ppm 填本机 dongle 实测频偏校正量；换设备要重新标定（单音法最准）

%% ---------- 参数 ----------
if nargin < 1 || isempty(fc),     fc = 432e6;  end
if nargin < 2 || isempty(gainDb), gainDb = 30; end
if nargin < 3 || isempty(durS),   durS = 10;   end
if nargin < 4 || isempty(ppm),    ppm = 34;    end   % 本机 2026-12 新 dongle 质心法实测
Fs = 2e6;
frameLen = 53304;                                     % 与考核示例数据同帧长

if ischar(fc) || isstring(fc)                         % 回放模式
    S = load(char(fc));
    ts = S.rtlsdr_data;
    x  = reshape(ts.Data.', [], 1);
    Fs = size(ts.Data,2)/(ts.Time(2)-ts.Time(1));
    fprintf('[live] 回放 %s（Fs=%.6g，%d 样本）\n', fc, Fs, numel(x));
else
    %% ---------- 采集 ----------
    fprintf('[live] RTL-SDR 采集：fc=%.4g MHz  增益 %g dB  时长 %g s  校正 %g ppm\n', ...
        fc/1e6, gainDb, durS, ppm);
    rx = comm.SDRRTLReceiver( ...
        'CenterFrequency',     fc, ...
        'SampleRate',          Fs, ...
        'EnableTunerAGC',      false, ...
        'TunerGain',           gainDb, ...
        'OutputDataType',      'double', ...
        'SamplesPerFrame',     frameLen, ...
        'FrequencyCorrection', ppm);
    nFr = ceil(durS * Fs / frameLen);
    x = complex(zeros(nFr * frameLen, 1));
    for k = 1:nFr
        x((k-1)*frameLen + (1:frameLen)) = rx();
        if mod(k, 20) == 0
            fprintf('  已采 %d/%d 帧（包络峰值 %.3f，>0.95 考虑降增益）\n', ...
                k, nFr, max(abs(x((k-1)*frameLen+(1:frameLen)))));
        end
    end
    release(rx);
    stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>
    saveFile = fullfile(pwd, sprintf('qpsk_live_%.4gMHz_%s.mat', fc/1e6, stamp));
    tsr = timeseries(x, (0:numel(x)-1).'/Fs);
    save(saveFile, 'tsr', 'fc', 'gainDb', 'ppm', '-v7');
    fprintf('[live] 原始 IQ 已存 %s\n', saveFile);
end

%% ---------- 处理（与离线同一链路） ----------
P = struct();
R = qpsk_rx_process(x, Fs, P);

%% ---------- 考试答案速报 ----------
sp = R.spec;
fprintf('\n========== 现场考核答案速报 ==========\n');
fprintf('中心频率：%.6g MHz %+.2f kHz（调谐频率 + 谱中心偏移）\n', fc/1e6, sp.center/1e3);
fprintf('占用带宽 ≈ %.0f kHz → Rsym ≈ %.0f kBaud（3dB 带宽法交叉验证）\n', ...
    sp.occBW/1e3, sp.occBW/1.5e3);
if ~isempty(R.frames)
    fb = R.frames(R.bestFrameIdx);
    fprintf('最佳帧 BER = %.4g（报文体 %.4g），首行：');
    fprintf('%s', strrep(reshape(fb.text(1:12),1,[]), newline, '\n'));
    fprintf('\n解码全文见返回值 R.frames(%d).text\n', R.bestFrameIdx);
end
fprintf('======================================\n');
end
