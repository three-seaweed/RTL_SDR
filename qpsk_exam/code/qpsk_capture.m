function out = qpsk_capture(fc, varargin)
%QPSK_CAPTURE 只采集 + 静态分析（不解调，约 1 分钟；用于找信号/定采样率）
%
%   out = qpsk_capture(fc, 'Name', Value, ...)
%
% fc 中心频率 [Hz]；参数同 qpsk_opts（'gain'/'ppm'/'dur'/'fs'/'beta'）。
% 流程：qpsk_acquire 采集并存 data\ → qpsk_spec_measure 测中心偏移/占用带宽/
%   3dB/6dB 带宽/成形判别 → 符号率建议（qpsk_estimate_rs 的偶数 sps 校验）。
% 产出：logs\capture_<fc>MHz_<时间戳>.txt + 控制台报告。
% 解调走 qpsk_exam('live', fc) 或 exam_live。
opt = qpsk_opts(struct(), varargin{:});

[x, lvl, matFile] = qpsk_acquire(fc, opt.gain, opt.ppm, opt.dur, opt.fs);
fprintf('[capture] 静态分析...\n');

% 谱测量（基础档）→ 符号率推定（谱线法，失败退粗估）→ 完整档（带宽/成形）
S1 = qpsk_spec_measure(x, opt.fs);
try
    [Rsym, sps, RsEst, RsLine, lineDb] = qpsk_estimate_rs(x, opt.fs, opt.beta, S1.occBW);
catch err   % 采样率与符号率不匹配：给出建议而不是中断
    fprintf('[capture] 符号率推定受阻：%s\n', err.message);
    RsEst = S1.occBW / (1 + opt.beta);
    Rsym = NaN;  sps = round(opt.fs / max(RsEst, 1));
    RsLine = NaN;  lineDb = NaN;
end
if ~isnan(Rsym)
    S = qpsk_spec_measure(x, opt.fs, Rsym, opt.beta);
else
    S = S1;
end

fprintf('\n---------- 静态分析（第一问素材）----------\n');
fprintf('录制文件：%s\n', matFile);
fprintf('信号中心： %.4g MHz %+.2f kHz（真实中心 %.6f MHz）\n', ...
    fc/1e6, S.center/1e3, (fc + S.center)/1e6);
fprintf('带宽：占用 %.1f kHz；3dB %.1f kHz；6dB %.1f kHz\n', ...
    S.occBW/1e3, S.bw3/1e3, S.bw6/1e3);
if isnan(Rsym)
    fprintf('符号率：粗估 %.1f kBaud（%d 样本/符号非偶数整数倍——按 Rs≈%.0f kBaud 另选 fs，如 %.2f MS/s）\n', ...
        RsEst/1e3, sps, RsEst/1e3, round(8*RsEst/1e5)*1e5/1e6);
elseif lineDb >= 6
    fprintf('符号率：谱宽粗估 %.1f kBaud → 谱线 %.3f kHz（高出 %.0f dB）→ %g kBaud（sps=%d）\n', ...
        RsEst/1e3, RsLine/1e3, lineDb, Rsym/1e3, sps);
else
    fprintf('符号率：谱宽粗估 %.1f kBaud（无谱线）→ %g kBaud（sps=%d）\n', ...
        RsEst/1e3, Rsym/1e3, sps);
end
fprintf('脉冲成形：%s（滚降沿 %.1f dB；判据 RRC≈−7，RC≈−14）\n', S.pulse, S.rolloffDb);
fprintf('电平：峰值 %.3f，RMS %.4f\n', lvl.peak, lvl.rms);
fprintf('下一步解调：qpsk_exam(''offline'', ''%s'')\n', matFile);
fprintf('------------------------------------------\n');

% 指标存 txt
if ~exist('logs', 'dir'), mkdir('logs'); end
[~, matName] = fileparts(matFile);
txtFile = fullfile('logs', ['capture_' matName '.txt']);
fid = fopen(txtFile, 'w');
fprintf(fid, '文件=%s\nfc=%.6g Hz\nFs=%.6g Hz\n增益=%d dB\nppm校正=%d\n', ...
    matFile, fc, opt.fs, opt.gain, opt.ppm);
fprintf(fid, '时长=%.2f s\n样本数=%d\n全程峰值=%.4f\nRMS=%.5f\n', ...
    numel(x)/opt.fs, numel(x), lvl.peak, lvl.rms);
fprintf(fid, '中心偏移=%+.2f Hz\n占用带宽=%.1f Hz\n3dB带宽=%.1f Hz\n6dB带宽=%.1f Hz\n', ...
    S.center, S.occBW, S.bw3, S.bw6);
fprintf(fid, '符号率=%g Baud（谱线 %.3f Hz，显著度 %.1f dB）\n', Rsym, RsLine, lineDb);
fprintf(fid, '脉冲成形=%s（滚降沿 %.1f dB）\n', S.pulse, S.rolloffDb);
fclose(fid);
fprintf('[capture] 指标已存 %s\n', txtFile);

out = struct('matFile', matFile, 'spec', S, 'Rsym', Rsym, 'sps', sps, ...
    'RsEst', RsEst, 'RsLine', RsLine, 'lineDb', lineDb, 'level', lvl);
disp('=== qpsk_capture done ===');
end
