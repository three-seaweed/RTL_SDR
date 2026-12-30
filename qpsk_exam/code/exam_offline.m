% exam_offline.m —— 【方向 B：录制信号离线解调】考试实战入口
% 用法：
%   R = exam_offline('信号.mat')              % 全时长，口令自动推断
%   R = exam_offline('信号.mat', 12)          % 前 12 s 快验
%   R = exam_offline('信号.mat', [], '口令')  % 已知口令时直接指定
% 依赖：qpsk_rx_process.m（同目录）
% 产出：figs_real/<信号名>/ 下 fig1 频谱 / fig4-6 三节点星座 / fig7 眼图 /
%       fig8 帧同步相关峰 / decoded.txt / summary.txt；命令窗口打印考核答案表
% 数据格式：capture 脚本存的 x16（complex int16）/32767 + fc/FsADC/gainDb/ppm 变量
function R = exam_offline(matFile, secLimit, msgHead)
if nargin < 2 || isempty(secLimit), secLimit = []; end
if nargin < 3, msgHead = ''; end                  % '' = 自动推断口令

S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16) / 32767;  x = x(:);
if ~isempty(secLimit)
    x = x(1:min(end, round(secLimit*Fs)));
end
fprintf('=== 离线解调：%s ===\n', matFile);
fprintf('数据 %d 样本（%.2f s），Fs=%.4g Hz，fc=%.4g MHz，增益 %d dB，ppm 校正=%d\n', ...
    numel(x), numel(x)/Fs, Fs, S.fc/1e6, S.gainDb, S.ppm);

%% ---------- 接收处理（符号率/口令全自动推断内置） ----------
P = struct('Rsym', [], 'Message', msgHead, 'NMsg', []);   % Rsym 留空=占用带宽自动推定
R = qpsk_rx_process(x, Fs, P);

%% ---------- 考核答案表（第一问） ----------
sp = R.spec;  bw3 = R.bw3;  bw6 = R.bw6;      % 带宽与成形判别在 qpsk_rx_process 2.7 节

fprintf('\n══════════ 考核答案表（第一问）══════════\n');
fprintf('中心频率： %.4g MHz %+.2f kHz（调谐频率 + 谱中心偏移）\n', S.fc/1e6, sp.center/1e3);
fprintf('带宽：占用 %.0f kHz；3dB %.0f kHz；6dB %.0f kHz\n', sp.occBW/1e3, bw3/1e3, bw6/1e3);
if R.RsLineDb >= 6
    fprintf('符号速率：谱宽粗估 %.0f kBaud → 包络谱线 %.3f kHz（高出 %.0f dB）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.RsLine/1e3, R.RsLineDb, R.Rsym/1e3, R.sps);
else
    fprintf('符号速率：谱宽粗估 %.0f kBaud（无包络谱线：RC 成形）→ 判定 %g kBaud（%d 样本/符号）\n', ...
        R.RsEstBw/1e3, R.Rsym/1e3, R.sps);
end
fprintf('脉冲成形：%s β=0.5（滚降沿 0.6·Rsym 处 %.1f dB；判据 RRC≈−7 dB，RC≈−14 dB，阈值 −10）\n', ...
    R.pulse, R.rolloffDb);
if isempty(R.frames)
    fprintf('未解出帧！粗频偏估计 %.2f kHz\n', R.cOffEst/1e3);
    disp('=== exam_offline done（失败）===');
    return;
end
fprintf('帧结构：每帧 %d 符号 = 26 bit 头 + %d 条报文（口令 %s）\n', ...
    R.frameSize, R.NMsg, R.detectedMsg);
bers = [R.frames.berMask];
fprintf('解码：%d 帧，真锁 %d 帧，最佳 BER=%.4g\n', ...
    numel(R.frames), sum(bers < 0.1), R.berBest);
fprintf('══════════════════════════════════════════\n');

%% ---------- 输出目录 ----------
[~, baseName] = fileparts(matFile);
outDir = fullfile('figs_real', baseName);
if ~exist(outDir, 'dir'), mkdir(outDir); end

%% ---------- 图 1：频谱 ----------
fig = figure('Visible','off','Position',[60 60 1000 480]);
plot(sp.f/1e3, sp.pdb, 'Color', [.72 .72 .72]); hold on;
plot(sp.f/1e3, sp.pdbS, 'b', 'LineWidth', 1.3);
yl = ylim;
patch([sp.f(sp.iL) sp.f(sp.iR) sp.f(sp.iR) sp.f(sp.iL)]/1e3, ...
    [yl(1) yl(1) yl(2) yl(2)], 'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(sp.center/1e3, 'r--', sprintf('中心 %+.2f kHz', sp.center/1e3));
jL = R.bw3Idx(1);  jR = R.bw3Idx(2);  p3 = R.bw3Ref;
plot([sp.f(jL) sp.f(jR)]/1e3, [p3 p3], 'm-', 'LineWidth', 1.2);
text(sp.center/1e3, yl(1)+0.9*(yl(2)-yl(1)), ...
    sprintf('占用 %.0f kHz / 3dB %.0f kHz → Rsym≈%g kBaud, %s β=0.5', ...
    sp.occBW/1e3, bw3/1e3, R.Rsym/1e3, R.pulseTag), 'HorizontalAlignment', 'center', ...
    'BackgroundColor', 'w');
grid on; xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)');
title('接收基带功率谱（参数估计依据）');
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig1_spectrum.png'));
close(fig);

%% ---------- 图 4/5/6：三节点星座 ----------
mkSc(R.yRrc(1:min(end,2e5)), outDir, 'fig4_const_afterRRC',   '匹配滤波后（2 样本/符号）');
mkSc(R.ySym(1:min(end,2e5)), outDir, 'fig5_const_afterTiming','定时恢复后（符号率采样）');
m0 = R.frames(R.bestFrameIdx).start;
mkSc(R.yCarr(m0:min(m0+R.frameSize-1,end)), outDir, 'fig6_const_afterCarrier', ...
    sprintf('载波恢复+帧同步后（最佳帧 %d 符号）', R.frameSize));

%% ---------- 图 7：眼图 ----------
try
    eyediagram(real(R.yRrc(1:min(end,2e4))), 2);
    fig = gcf; set(fig, 'Visible', 'off', 'Position', [60 60 760 480]);
    title('RRC 匹配滤波后 I 路眼图（2 样本/符号）');
    print(fig, '-dpng', '-r110', fullfile(outDir, 'fig7_eye.png'));
    close(fig);
catch
end

%% ---------- 图 8：帧同步相关峰 ----------
fig = figure('Visible','off','Position',[60 60 1050 420]);
n8 = min(numel(R.corrAbs), round(3.5*R.frameSize) + 40);
plot(0:n8-1, R.corrAbs(1:n8), 'b'); hold on;
pk = R.peaks(R.peaks <= n8);
plot(pk - 12, R.corrAbs(pk), 'r^', 'MarkerFaceColor', 'r');
grid on; xlabel('符号序号'); ylabel('|相关|');
title(sprintf('Barker 前导互相关峰（帧周期 %d 符号，红三角=通过头校验的帧）', R.frameSize));
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig8_preamble_corr.png'));
close(fig);

%% ---------- decoded.txt / summary.txt ----------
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

fid = fopen(fullfile(outDir, 'summary.txt'), 'w');
fprintf(fid, '文件=%s\nfc=%.6g MHz\nppm=%d\n增益=%d dB\n', matFile, S.fc/1e6, S.ppm, S.gainDb);
fprintf(fid, '中心偏移=%+.2f Hz\n占用带宽=%.1f kHz\n3dB带宽=%.1f kHz\n6dB带宽=%.1f kHz\n', ...
    sp.center, sp.occBW/1e3, bw3/1e3, bw6/1e3);
fprintf(fid, '符号速率=%g kBaud（包络谱线 %.3f kHz）\n脉冲成形=%s（滚降沿 %.1f dB；3dB/符号率 %.2f，6dB/符号率 %.2f）\n帧符号数=%d\n口令=%s\n每帧报文=%d 条\n', ...
    R.Rsym/1e3, R.RsLine/1e3, R.pulse, R.rolloffDb, R.bw3Ratio, R.bw6Ratio, R.frameSize, R.detectedMsg, R.NMsg);
fprintf(fid, '解码帧数=%d\n最佳BER=%.6g\n', numel(R.frames), R.berBest);
fclose(fid);

%% ---------- 打印解码文本 ----------
fprintf('\n----- 最佳帧解码文本（起始编号 %03d）-----\n%s', fb.cnt, fb.text);
fprintf('------------------------------------------------------\n');
fprintf('全部产出已存 %s\n', outDir);
disp('=== exam_offline done ===');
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
