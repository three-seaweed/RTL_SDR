% plot_figures_custom.m —— 手动调参画图脚本（眼图/相关峰/星座/频谱）
% 用法：改好下面参数区 → MATLAB 里直接 F5 运行
% 产出：figs_custom/ 目录（每个图单独一个 png）

%% ═══════════ 参数区（手动调这里）═══════════
% --- 信号与处理 ---
matFile  = 'data\exam_live_420MHz_g20_20261224_100935.mat';   % 信号文件(相对本文件夹)
secLimit = 12;        % 处理时长（秒）；全时长设 []
msgHead  = '';   % 报文头口令; ''=自动推断

% --- 星座图 ---
nScatter = 200000;    % 每张星座画的符号数（少=清爽，多=浓密）

% --- 眼图 ---
eyeSPS    = 8;        % 眼图过采样率（原始数据 8 样本/符号；匹配滤波不抽降）
eyeSpan   = 2;        % 每条轨迹跨几个符号（2=标准双眼）
eyeTraces = 300;      % 叠加轨迹条数（50=稀疏看清每条；500=浓密看轮廓）
eyeAlpha  = 0.10;     % 轨迹透明度 0~1（小=淡，大=实）

% --- 相关峰 ---
corrSpanFrames  = 3.5;    % 显示几个帧周期
corrThreshFrac  = 0.35;   % 峰门限（占最大值比例；调低会多检出候选峰）
corrFloorFrac   = 0.55;   % 低于最大值此比例的背景画灰色细线（消毛刺海）

% --- 输出 ---
outDir = 'figs_custom';
%% ═══════════════════════════════════════════

if ~exist(outDir, 'dir'), mkdir(outDir); end

%% 处理（复用接收链）
S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16(1:min(end, round(secLimit*Fs)))) / 32767;  x = x(:);
P = struct('Rsym', [], 'Message', msgHead, 'NMsg', [], 'Verbose', false);   % 全自动: Rsym/条数由信号推定
R = qpsk_rx_process(x, Fs, P);
fprintf('处理完成：帧长 %d 符号，%d 帧，最佳 BER=%.4g\n', ...
    R.frameSize, numel(R.frames), R.berBest);
framePeriod = R.frameSize;

%% ═══════ 图 7：眼图（8 sps 匹配滤波不抽降，平滑轨迹）═════════
% 原理：匹配滤波后只留 2 样本/符号，画眼图太粗；这里对原始 8 样本/符号
% 数据单独跑一个不抽降的 RRC（8→8），轨迹每符号 8 个点，眼睛张开清晰可见。
xF = x(1:min(end, eyeTraces*eyeSpan*eyeSPS + 200 + eyeSPS + 8*2e4));
rrcEye = comm.RaisedCosineReceiveFilter('RolloffFactor', 0.5, ...
    'FilterSpanInSymbols', 10, 'InputSamplesPerSymbol', eyeSPS, ...
    'DecimationFactor', 1);                       % 不抽降，保持 8 sps
yEye = rrcEye(xF);
yEye = yEye / max(abs(yEye));                     % 归一化幅度
delay = round(10/2 * eyeSPS);                     % 滤波器群延迟（span/2 符号）

% 眼图起点用帧同步结果对齐：帧头符号 m0（1sps 定时恢复域）→ 8sps 域
% 比例换算 ×eyeSPS/2（yRrc 为 2sps、xRaw 为 8sps，比值 4）再减群延迟，
% 最后在 ±eyeSPS 内细扫一个样本级相位（张口/过零比值最大）
startSym = R.frames(R.bestFrameIdx).start;
base = round(startSym * eyeSPS/2) - delay;
bestP = 0;  bestOpen = -inf;
for p = max(0,base-eyeSPS) : min(base+eyeSPS, numel(yEye)-2000)
    nT = floor((numel(yEye)-p) / (eyeSpan*eyeSPS));
    if nT < 20, continue; end
    trP = real(yEye(p+1 : p+nT*eyeSpan*eyeSPS));
    trP = reshape(trP, eyeSpan*eyeSPS, nT);
    cRow = round(eyeSPS/2) + 1;                   % t=0（采样时刻）所在行
    zRows = [1, eyeSpan*eyeSPS];                  % t=±0.5（过零交叉）所在行
    openness = mean(abs(trP(cRow,:))) / ...
               max(1e-9, max(mean(abs(trP(zRows(1),:))), mean(abs(trP(zRows(2),:)))));
    if openness > bestOpen, bestOpen = openness; bestP = p; end
end
fprintf('眼图起点：符号 %d → 8sps 基准 %d，细扫选中 %d（张口/过零比 %.2f）\n', ...
    startSym, base, bestP, bestOpen);
nT = floor((numel(yEye)-bestP) / (eyeSpan*eyeSPS));
tr = real(yEye(bestP+1 : bestP+nT*eyeSpan*eyeSPS));
tr = reshape(tr, eyeSpan*eyeSPS, nT);             % 每列一条轨迹
tSym = (0:eyeSpan*eyeSPS-1)/eyeSPS - 0.5;         % 符号为单位的横轴，0=最佳采样时刻

fig = figure('Visible','off','Position',[60 60 900 520]);
hold on;
for k = 1:min(eyeTraces, nT)
    plot(tSym, tr(:,k), 'Color', [0 0.35 0.8 eyeAlpha], 'LineWidth', 0.8);
end
xline(0, 'r--', 'LineWidth', 1.2);                % 最佳采样时刻
xline(1, 'r--', 'LineWidth', 1.2);
grid on; box on;
xlabel('符号内时间（符号）'); ylabel('归一化 I 路幅度');
title(sprintf('眼图：%d 轨迹 × %d 样本/符号（匹配滤波 8 sps）', ...
    min(eyeTraces,nT), eyeSPS));
xlim([tSym(1) tSym(end)]);
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig7_eye.png'));
close(fig);
fprintf('fig7 眼图完成\n');

%% ═══════ 图 8：相关峰（归一化分层 + 双子图）═════════
ca  = R.corrAbs / max(R.corrAbs);                 % 归一化 0~1
thr = corrThreshFrac * max(ca);
n8  = min(numel(ca), round(corrSpanFrames*framePeriod) + 40);
fig = figure('Visible','off','Position',[60 60 1150 480]);

% 左：全窗口概览（灰背景+蓝真峰+红三角）
subplot(1,2,1);
t8 = 0:n8-1;
bg = ca(1:n8);  bg(bg > corrFloorFrac) = NaN;     % 背景层（低于门限带）
fg = ca(1:n8);  fg(fg <= corrFloorFrac | fg < thr) = NaN;  % 前景层（真峰）
plot(t8, bg, 'Color', [0.6 0.6 0.6], 'LineWidth', 0.4); hold on;
plot(t8, fg, 'b-', 'LineWidth', 1.0);
pk = R.peaks(R.peaks <= n8);
plot(pk-12, ca(pk), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 7);
yline(thr, 'k:', sprintf('门限 %.2f', thr));
grid on; xlabel('符号序号'); ylabel('归一化 |相关|');
title(sprintf('全窗口概览（%d 帧，红三角=通过头校验）', numel(pk)));
legend('背景', '真峰', '通过校验峰', 'Location', 'northeast');

% 右：单帧周期放大（第一个真峰附近，帧周期用定标值标注）
subplot(1,2,2);
p1 = R.peaks(1);   % 第一个通过校验的峰
span2 = round(1.2 * framePeriod);
seg = ca(max(1,p1-200) : min(end, p1-200+span2));
t2 = (0:numel(seg)-1) + max(1,p1-200);
bg2 = seg;  bg2(bg2 > corrFloorFrac) = NaN;
fg2 = seg;  fg2(fg2 <= corrFloorFrac | fg2 < thr) = NaN;
plot(t2, bg2, 'Color', [0.6 0.6 0.6], 'LineWidth', 0.5); hold on;
plot(t2, fg2, 'Color', [0 0.15 0.75], 'LineWidth', 1.3);
p2 = p1 + framePeriod;                            % 帧周期用定标值（不依赖相邻峰）
if p2 <= numel(ca)
    plot(p2, ca(p2), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 8);
end
plot([p1 p2], [ca(p1)+0.04 ca(p1)+0.04], 'k-', 'LineWidth', 1);
text((p1+p2)/2, ca(p1)+0.06, sprintf('帧周期 = %d 符号', framePeriod), ...
    'HorizontalAlignment', 'center', 'FontWeight', 'bold');
plot(p1, ca(p1), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 8);
yline(thr, 'k:');
grid on; xlabel('符号序号'); ylabel('归一化 |相关|');
title('单帧周期放大');
print(fig, '-dpng', '-r110', fullfile(outDir, 'fig8_preamble_corr.png'));
close(fig);
fprintf('fig8 相关峰完成\n');

%% ═══════ 星座与频谱（顺带重出，点数可调）═════════
mkSc(R.yRrc(1:min(end,nScatter)), outDir, 'fig4_const_afterRRC', '匹配滤波后');
mkSc(R.ySym(1:min(end,nScatter)), outDir, 'fig5_const_afterTiming', '定时恢复后');
if ~isempty(R.frames)
    m0 = R.frames(R.bestFrameIdx).start;
    mkSc(R.yCarr(m0:min(m0+R.frameSize-1,end)), outDir, ...
        'fig6_const_afterCarrier', sprintf('载波恢复后（帧 %d 符号）', R.frameSize));
end
fprintf('全部完成，产出在 %s\n', outDir);

function mkSc(y, outDir, name, ttl)
fig = figure('Visible','off','Position',[60 60 560 520]);
plot(real(y), imag(y), '.', 'MarkerSize', 3); grid on; axis square;
hold on; plot(sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', ...
    'LineWidth', 1.6, 'MarkerSize', 12);
xlabel('I'); ylabel('Q'); title(ttl); xlim([-2.2 2.2]); ylim([-2.2 2.2]);
print(fig, '-dpng', '-r110', fullfile(outDir, [name '.png']));
close(fig);
end
