function R = exam_offline(matFile, varargin)
%EXAM_OFFLINE 【录制信号离线解调】读 mat → 解调 → 答案表 → 全套产出
%
%   R = exam_offline(matFile, 'Name', Value, ...)
%
% matFile 为录制文件（qpsk_acquire 存的 x16/fc/FsADC/gainDb/ppm 格式，也可用
% 'latest' 由顶层接口解析）；参数见 qpsk_opts：
%   'sec' 只取前多少 s（[] = 全时长）| 'msg' 口令（'' = 自动推断）
%   'beta' 滚降 | 'span' RRC 跨度 | 'out' 产出目录（缺省 figs_real\<mat名>）
%   及 qpsk_figures 的全部图样式参数（'which'/'traces'/'berstart' 等）。
% 产出：figs_real\<mat名>\ 全套图 + decoded.txt / summary.txt；答案表打印在命令行。
opt = qpsk_opts(struct(), varargin{:});

S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16) / 32767;  x = x(:);
if ~isempty(opt.sec)
    x = x(1:min(end, round(opt.sec*Fs)));
end
fprintf('=== 离线解调：%s ===\n', matFile);
fprintf('数据 %d 样本（%.2f s），Fs=%.4g Hz，fc=%.4g MHz，增益 %d dB，ppm 校正=%d\n', ...
    numel(x), numel(x)/Fs, Fs, S.fc/1e6, S.gainDb, S.ppm);

%% ---------- 接收处理 ----------
P = struct('Rsym', [], 'Message', opt.msg, 'NMsg', [], ...
    'Beta', opt.beta, 'Span', opt.span);
R = qpsk_rx_process(x, Fs, P);
clear x

%% ---------- 答案表 ----------
printAnswer(R, matFile, S, opt);
if isempty(R.frames)
    fprintf('未解出帧！粗频偏估计 %.2f kHz\n', R.cOffEst/1e3);
    disp('=== exam_offline done（失败）===');
    return;
end

%% ---------- 产出图与文本 ----------
if isempty(opt.out)
    [~, baseName] = fileparts(matFile);
    opt.out = fullfile('figs_real', baseName);
end
if ~exist(opt.out, 'dir'), mkdir(opt.out); end
qpsk_figures(R, 'out', opt.out);
writeTexts(R, opt.out, matFile, S, opt);
disp('=== exam_offline done ===');
end

% ---------- 答案表 ----------
function printAnswer(R, matFile, S, opt) %#ok<INUSD>
sp = R.spec;
fprintf('\n══════════ 考核答案表（第一问）══════════\n');
fprintf('中心频率： %.4g MHz %+.2f kHz（调谐频率 + 谱中心偏移）\n', S.fc/1e6, sp.center/1e3);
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
function writeTexts(R, outDir, matFile, S, opt) %#ok<INUSD>
fb = R.frames(R.bestFrameIdx);
fid = fopen(fullfile(outDir, 'decoded.txt'), 'w');
fprintf(fid, '%% %s 解调结果（口令 %s，帧长 %d 符号，%d 条/帧）\n', ...
    matFile, R.detectedMsg, R.frameSize, R.NMsg);
fprintf(fid, '%% 最佳帧：起始符号 %d，起始编号 %03d，BER=%.4g，报文体 BER=%.4g\n', ...
    fb.start, fb.cnt, fb.ber, fb.berMask);
for k = 1:numel(R.frames)
    fprintf(fid, '%% 帧%3d 起始%8d BER=%.4g BERmask=%.4g\n', ...
        k, R.frames(k).start, R.frames(k).ber, R.frames(k).berMask);
end
fprintf(fid, '\n%s', fb.text);
fclose(fid);

sp = R.spec;
fid = fopen(fullfile(outDir, 'summary.txt'), 'w');
fprintf(fid, '文件=%s\nfc=%.6g MHz\nppm=%d\n增益=%d dB\n', matFile, S.fc/1e6, S.ppm, S.gainDb);
fprintf(fid, '中心偏移=%+.2f Hz\n占用带宽=%.1f kHz\n3dB带宽=%.1f kHz\n6dB带宽=%.1f kHz\n', ...
    sp.center, sp.occBW/1e3, R.bw3/1e3, R.bw6/1e3);
fprintf(fid, '符号速率=%g kBaud（包络谱线 %.3f kHz）\n脉冲成形=%s β=%g（滚降沿 %.1f dB；3dB/符号率 %.2f，6dB/符号率 %.2f）\n帧符号数=%d\n口令=%s\n每帧报文=%d 条\n', ...
    R.Rsym/1e3, R.RsLine/1e3, R.pulse, R.Beta, R.rolloffDb, R.bw3Ratio, R.bw6Ratio, ...
    R.frameSize, R.detectedMsg, R.NMsg);
fprintf(fid, '解码帧数=%d\n最佳BER=%.6g\n', numel(R.frames), R.berBest);
fclose(fid);

fprintf('\n----- 最佳帧解码文本（起始编号 %03d）-----\n%s', fb.cnt, fb.text);
fprintf('------------------------------------------------------\n');
fprintf('全部产出已存 %s\n', outDir);
end
