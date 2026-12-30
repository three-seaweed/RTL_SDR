function R = exam_live(fc, varargin)
%EXAM_LIVE 【实发实收一条龙】RTL 采集 → 存盘 → 静态分析 → 解调 → 答案表 → 全套产出
%
%   R = exam_live(fc, 'Name', Value, ...)
%
% fc 为信号中心频率 [Hz]（必填，不写死任何频点）；其余参数见 qpsk_opts：
%   'gain' 增益 dB | 'ppm' 频偏校正 | 'dur' 采集时长 s | 'fs' 采样率 Hz
%   'msg'  口令（'' = 自动推断）| 'beta' 滚降 | 'span' RRC 跨度 | 'out' 产出目录
% 采样率要求：fs 为符号率偶数倍（如 200 kBaud→2.4M(12sps)、300 kBaud→2.4M(8sps)、
%   500 kBaud→2.0M(4sps)）；符号率本身由带宽标定自动推定，无需预先告知。
% 产出：data\ 原始录制 + figs_real\exam_live_<fc>MHz_g<gain>_<时间戳>\ 全套图
%   + decoded.txt / summary.txt；命令窗口打印考核答案表。
opt = qpsk_opts(struct(), varargin{:});

%% ---------- 1. 采集 + 存盘 ----------
[x, lvl, matFile] = qpsk_acquire(fc, opt.gain, opt.ppm, opt.dur, opt.fs);

%% ---------- 2. 解调（带宽标定/符号率/口令/帧长全部自动） ----------
fprintf('[live] 静态分析 + 解调（约 1~4 分钟，取决于时长）...\n');
P = struct('Rsym', [], 'Message', opt.msg, 'NMsg', [], ...
    'Beta', opt.beta, 'Span', opt.span);
R = qpsk_rx_process(x, opt.fs, P);
clear x

%% ---------- 3. 答案表 ----------
printAnswer(R, fc, opt, lvl, matFile);
if isempty(R.frames)
    fprintf('未解出帧！粗频偏估计 %.2f kHz——检查频率/ppm/增益后重试\n', R.cOffEst/1e3);
    disp('=== exam_live done（失败）===');
    return;
end

%% ---------- 4. 产出图与文本 ----------
if isempty(opt.out)
    [~, baseName] = fileparts(matFile);
    opt.out = fullfile('figs_real', baseName);
end
if ~exist(opt.out, 'dir'), mkdir(opt.out); end
qpsk_figures(R, 'out', opt.out);
writeTexts(R, opt.out, matFile, fc, opt, lvl);
disp('=== exam_live done ===');
end

% ---------- 答案表 ----------
function printAnswer(R, fc, opt, lvl, matFile)
sp = R.spec;
fprintf('\n══════════ 考核答案表（实收）══════════\n');
fprintf('录制文件： %s\n', matFile);
fprintf('中心频率： %.4g MHz %+.2f kHz\n', fc/1e6, sp.center/1e3);
fprintf('带宽：占用 %.0f kHz；3dB %.0f kHz；6dB %.0f kHz\n', ...
    sp.occBW/1e3, R.bw3/1e3, R.bw6/1e3);
if R.RsLineDb >= 6
    fprintf('符号速率：谱宽粗估 %.0f kBaud → 包络谱线 %.3f kHz（高出 %.0f dB）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.RsLine/1e3, R.RsLineDb, R.Rsym/1e3, R.sps);
else
    fprintf('符号速率：谱宽粗估 %.0f kBaud（无包络谱线）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.Rsym/1e3, R.sps);
end
fprintf('脉冲成形：%s β=%g（滚降沿 %.2f·Rsym 处 %.1f dB；判据 RRC≈−7 dB，RC≈−14 dB，阈值 −10）\n', ...
    R.pulse, R.Beta, (1-R.Beta)/2 + 0.7*R.Beta, R.rolloffDb);
if isempty(R.frames)
    fprintf('帧结构：未解出（谱中心轨迹极差 %.0f Hz）\n', R.cfoDrift);
    fprintf('════════════════════════════════════════\n');
    return;
end
fprintf('帧结构：每帧 %d 符号 = 26 bit 头 + %d 条报文（口令 %s）\n', ...
    R.frameSize, R.NMsg, R.detectedMsg);
bers = [R.frames.berMask];
fprintf('解码：%d 帧，真锁 %d 帧，最佳 BER=%.4g\n', ...
    numel(R.frames), sum(bers < 0.1), R.berBest);
fprintf('════════════════════════════════════════\n');
end

% ---------- decoded.txt / summary.txt ----------
function writeTexts(R, outDir, matFile, fc, opt, lvl)
fb = R.frames(R.bestFrameIdx);
fid = fopen(fullfile(outDir, 'decoded.txt'), 'w');
fprintf(fid, '%% 实收解调（%s，口令 %s，帧长 %d 符号）\n', ...
    matFile, R.detectedMsg, R.frameSize);
fprintf(fid, '%% 最佳帧：起始编号 %03d，BER=%.4g，报文体 BER=%.4g\n', ...
    fb.cnt, fb.ber, fb.berMask);
for k = 1:numel(R.frames)
    fprintf(fid, '%% 帧%3d 起始%8d BER=%.4g BERmask=%.4g\n', ...
        k, R.frames(k).start, R.frames(k).ber, R.frames(k).berMask);
end
fprintf(fid, '\n%s', fb.text);
fclose(fid);

sp = R.spec;
fid = fopen(fullfile(outDir, 'summary.txt'), 'w');
fprintf(fid, '文件=%s\nfc=%.6g MHz\nppm=%d\n增益=%d dB\n峰值=%.3f\nRMS=%.4f\n', ...
    matFile, fc/1e6, opt.ppm, lvl.gainDb, lvl.peak, lvl.rms);
fprintf(fid, '占用带宽=%.1f kHz\n3dB带宽=%.1f kHz\n6dB带宽=%.1f kHz\n符号速率=%g kBaud（包络谱线 %.3f kHz）\n脉冲成形=%s β=%g（滚降沿 %.1f dB）\n', ...
    sp.occBW/1e3, R.bw3/1e3, R.bw6/1e3, R.Rsym/1e3, R.RsLine/1e3, R.pulse, R.Beta, R.rolloffDb);
fprintf(fid, '帧符号数=%d\n口令=%s\n每帧报文=%d\n', R.frameSize, R.detectedMsg, R.NMsg);
bers = [R.frames.berMask];
fprintf(fid, '解码帧数=%d\n真锁帧数=%d\n最佳BER=%.6g\n', numel(R.frames), sum(bers < 0.1), R.berBest);
fclose(fid);

fprintf('\n----- 最佳帧解码文本（起始编号 %03d）-----\n%s', fb.cnt, fb.text);
fprintf('------------------------------------------------------\n');
fprintf('全部产出已存 %s\n', outDir);
end
