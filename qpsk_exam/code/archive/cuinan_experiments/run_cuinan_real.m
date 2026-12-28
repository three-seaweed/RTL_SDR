% run_cuinan_real.m —— 自写接收机解调真实录制的崔楠考核信号（考试主入口）
% 用法：
%   run_cuinan_real('qpsk450_g20_20261217_125537.mat')          % 全 60 s
%   run_cuinan_real('qpsk450_g20_20261217_125537.mat', 12)      % 前 12 s 快验
%   run_cuinan_real('...', 12, '当天口令')                       % 换报文头
% 产出（./figs_real/<mat 名>/ 目录）：
%   fig1 频谱（第一问答案标注）fig4/5/6 三节点星座 fig7 眼图 fig8 帧同步相关峰
%   decoded.txt（解码全文+逐帧 BER 表）summary.txt（关键指标）
%   命令窗口打印"考核答案表"
% 数据格式：采集脚本存的 x16（complex int16）/32767 + fc/FsADC/gainDb/ppm/frameLen
function R = run_cuinan_real(matFile, secLimit, msgHead)
if nargin < 2, secLimit = []; end
if nargin < 3, msgHead = 'WSXRFVYHN'; end     % 实测口令（9 字符）；考试当天按实改

S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16) / 32767;  x = x(:);
if ~isempty(secLimit)
    x = x(1:min(end, round(secLimit*Fs)));
end
fprintf('=== 真实信号解调：%s ===\n', matFile);
fprintf('数据 %d 样本（%.2f s），Fs=%.4g Hz，fc=%.4g MHz，增益 %d dB，ppm 校正=%d\n', ...
    numel(x), numel(x)/Fs, Fs, S.fc/1e6, S.gainDb, S.ppm);

%% ---------- 接收处理 ----------
P = struct('Rsym', 0.3e6, 'Message', msgHead, 'NMsg', 30);
R = qpsk_rx_process(x, Fs, P);

%% ---------- 参数估计（考核第一问答案） ----------
sp = R.spec;
p3 = prctile(sp.pdbS2(sp.iL:sp.iR), 90) - 3;            % 90 分位当平台顶（max 会被短数据起伏抬高）
jL = find(sp.pdbS2(sp.iL:sp.imax) >= p3, 1, 'first') + sp.iL - 1;   % 从带缘向内找 ±3dB 交点
if isempty(jL), jL = sp.iL; end
jR = find(sp.pdbS2(sp.iR:-1:sp.imax) >= p3, 1, 'first'); jR = sp.iR - jR + 1;
if isempty(jR), jR = sp.iR; end
bw3 = sp.f(jR) - sp.f(jL);

fprintf('\n══════════ 考核答案表（第一问）══════════\n');
fprintf('中心频率： %.4g MHz %+.2f kHz（调谐频率 + 谱中心偏移）\n', S.fc/1e6, sp.center/1e3);
fprintf('带宽：占用 %.0f kHz；3dB %.0f kHz\n', sp.occBW/1e3, bw3/1e3);
fprintf('符号速率：占用/1.5 ≈ %.0f kBaud → 判定 %.0f kBaud\n', sp.occBW/1.5e3, P.Rsym/1e3);
fprintf('脉冲成型：升余弦 RC β=0.5（发端）；收端 RRC 匹配\n');
if ~isempty(R.frames)
    fprintf('帧结构：每帧 %d 符号 = 26 bit 头 + %d 条报文 × %d 字符 × 7 bit\n', ...
        R.frameSize, R.NMsg, length(msgHead)+5);
    bers = [R.frames.berMask];
    fprintf('解码：%d 帧，真锁 %d 帧，最佳 BER=%.4g\n', ...
        numel(R.frames), sum(bers < 0.1), R.berBest);
end
fprintf('══════════════════════════════════════════\n');

if isempty(R.frames)
    fprintf('未解出帧！粗频偏估计 %.2f kHz\n', R.cOffEst/1e3);
    disp('=== run_cuinan_real done（失败）===');
    return;
end

%% ---------- 输出目录 ----------
[~, baseName] = fileparts(matFile);
outDir = fullfile('figs_real', baseName);
if ~exist(outDir, 'dir'), mkdir(outDir); end

%% ---------- 图 1：频谱（第一问依据） ----------
fig = figure('Visible','off','Position',[60 60 1000 480]);
plot(sp.f/1e3, sp.pdb, 'Color', [.72 .72 .72]); hold on;
plot(sp.f/1e3, sp.pdbS, 'b', 'LineWidth', 1.3);
yl = ylim;
patch([sp.f(sp.iL) sp.f(sp.iR) sp.f(sp.iR) sp.f(sp.iL)]/1e3, ...
    [yl(1) yl(1) yl(2) yl(2)], 'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(sp.center/1e3, 'r--', sprintf('中心 %+.2f kHz', sp.center/1e3));
plot([sp.f(jL) sp.f(jR)]/1e3, [p3 p3], 'm-', 'LineWidth', 1.2);
text(sp.center/1e3, yl(1)+0.9*(yl(2)-yl(1)), ...
    sprintf('占用 %.0f kHz / 3dB %.0f kHz → Rsym≈%.0f kBaud, RC β=0.5', ...
    sp.occBW/1e3, bw3/1e3, P.Rsym/1e3), 'HorizontalAlignment', 'center', ...
    'BackgroundColor', 'w');
grid on; xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)');
title('接收基带功率谱（参数估计依据）');
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig1_spectrum.png'));
close(fig);

%% ---------- 图 4/5/6：三节点星座 ----------
mkScatter(R.yRrc(1:min(end,2e5)), outDir, 'fig4_constellation_afterRRC', ...
    'RRC 匹配滤波后（2 样本/符号）');
mkScatter(R.ySym(1:min(end,2e5)), outDir, 'fig5_constellation_afterTiming', ...
    '定时恢复后（符号率采样）');
m0 = R.frames(R.bestFrameIdx).start;
symF = R.yCarr(m0 : min(m0 + R.frameSize - 1, end));
mkScatter(symF, outDir, 'fig6_constellation_afterCarrier', ...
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

%% ---------- decoded.txt：解码全文 + 逐帧 BER 表 ----------
fb = R.frames(R.bestFrameIdx);
fid = fopen(fullfile(outDir, 'decoded.txt'), 'w');
fprintf(fid, '%% %s 解调结果（报文头 %s，帧长 %d 符号，%d 条/帧）\n', ...
    matFile, msgHead, R.frameSize, R.NMsg);
fprintf(fid, '%% 最佳帧：起始符号 %d，起始编号 %03d，头部误码 %d，BER=%.4g，报文体 BER=%.4g\n', ...
    fb.start, fb.cnt, fb.hdrErr, fb.ber, fb.berMask);
fprintf(fid, '%% 逐帧 BER（berMask=报文体口径）：\n');
for k = 1:numel(R.frames)
    fprintf(fid, '%% 帧%3d 起始%8d hdrErr=%d BER=%.4g BERmask=%.4g\n', ...
        k, R.frames(k).start, R.frames(k).hdrErr, R.frames(k).ber, R.frames(k).berMask);
end
fprintf(fid, '\n%s', fb.text);
fclose(fid);

%% ---------- summary.txt ----------
fid = fopen(fullfile(outDir, 'summary.txt'), 'w');
fprintf(fid, '文件=%s\nfc=%.6g MHz\nppm=%d\n增益=%d dB\n', matFile, S.fc/1e6, S.ppm, S.gainDb);
fprintf(fid, '中心偏移=%+.2f Hz\n占用带宽=%.1f kHz\n3dB带宽=%.1f kHz\n', ...
    sp.center, sp.occBW/1e3, bw3/1e3);
fprintf(fid, '符号速率=%.0f kBaud\n帧符号数=%d\n每帧报文=%d 条\n', P.Rsym/1e3, R.frameSize, R.NMsg);
fprintf(fid, '解码帧数=%d\n最佳BER=%.6g\n', numel(R.frames), R.berBest);
fclose(fid);

%% ---------- 打印解码文本 ----------
fprintf('\n----- 最佳帧解码文本（起始编号 %03d）-----\n%s', fb.cnt, fb.text);
fprintf('------------------------------------------------------\n');
fprintf('全部产出已存 %s\n', outDir);
disp('=== run_cuinan_real done ===');
end

function mkScatter(y, outDir, name, ttl)
fig = figure('Visible','off','Position',[60 60 560 520]);
plot(real(y), imag(y), '.', 'MarkerSize', 3); grid on; axis square;
hold on; plot(sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', ...
    'LineWidth', 1.6, 'MarkerSize', 12);
xlabel('I'); ylabel('Q'); title(ttl);
xlim([-2.2 2.2]); ylim([-2.2 2.2]);
print(fig, '-dpng', '-r110', fullfile(outDir, [name '.png']));
close(fig);
end
