function outs = qpsk_figures(R, varargin)
%QPSK_FIGURES 出图总入口——全部图件一份实现，参数化选择图种与样式
%
%   outs = qpsk_figures(R, 'out', 'figs_custom', 'which', {'eye','ber'})
%   outs = qpsk_figures('data\xxx.mat', 'sec', 12)     % 直接给录制：先跑接收链再出图
%
% 图种（'which'，缺省全出）：
%   spectrum  fig1 频谱 + 占用/3dB 带宽标注（第一问参数估计依据）
%   const     fig4/5/6 三节点星座（匹配滤波后 / 定时恢复后 / 载波恢复后最佳帧）
%   eye       fig7 眼图（原始样本/符号不抽降 RRC + x⁴ 局部 CFO + 帧头对齐折叠）
%   corr      fig8 帧同步相关峰（归一化分层：全窗口概览 + 单帧周期放大）
%   ber       fig9 每帧报文体 BER（'berstart' 给起帧号则只画示意段）
%   cfo       分段谱中心轨迹（频率扰动证据图）
% 样式参数：'out' 输出目录（缺省 figs_custom）；'traces'/'eyespan'/'alpha' 眼图；
%   'nscat' 星座点数；'berstart'/'bershow' BER 窗口。
% 返回 outs.<图种> = png 路径；缺数据的图种自动跳过（返回空）。
if ischar(R) || isstring(R)
    opt = qpsk_opts(struct(), varargin{:});
    S = load(R);
    x = double(S.x16) / 32767;  x = x(:);
    if ~isempty(opt.sec), x = x(1:min(end, round(opt.sec*S.FsADC))); end
    P = struct('Rsym', [], 'Message', opt.msg, 'NMsg', [], ...
        'Beta', opt.beta, 'Span', opt.span, 'Verbose', false);
    R = qpsk_rx_process(x, S.FsADC, P);
end
opt = qpsk_opts(struct(), varargin{:});
if ischar(opt.which), opt.which = {opt.which}; end
if ~isfolder(opt.out), mkdir(opt.out); end             % 图种单独调用时也保证目录在
outs = struct();
for w = opt.which
    switch lower(w{1})
        case 'spectrum', outs.spectrum = figSpectrum(R, opt);
        case 'const',    outs.const    = figConst(R, opt);
        case 'eye',      outs.eye      = figEye(R, opt);
        case 'corr',     outs.corr     = figCorr(R, opt);
        case 'ber',      outs.ber      = figBer(R, opt);
        case 'cfo',      outs.cfo      = figCfo(R, opt);
        otherwise
            error('qpsk_figures: 未知图种 ''%s''（可用 spectrum/const/eye/corr/ber/cfo）', w{1});
    end
end
end

% ---------- fig1 频谱 ----------
function f = figSpectrum(R, opt)
req = {'spec', 'bw3', 'bw3Idx', 'bw3Ref'};
if ~hasfields(R, req), f = ''; return; end
sp = R.spec;
fig = figure('Visible','off','Position',[60 60 1000 480]);
plot(sp.f/1e3, sp.pdb, 'Color', [0.65 0.85 0.65]); hold on;   % 原始谱：淡绿
plot(sp.f/1e3, sp.pdbS, 'Color', [0.85 0.1 0.1], 'LineWidth', 1.3);  % 平滑谱：红
yl = ylim;
patch([sp.f(sp.iL) sp.f(sp.iR) sp.f(sp.iR) sp.f(sp.iL)]/1e3, ...
    [yl(1) yl(1) yl(2) yl(2)], 'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(sp.center/1e3, 'r--');
plot(sp.f(R.bw3Idx)/1e3, [R.bw3Ref R.bw3Ref], 'm-', 'LineWidth', 1.2);
grid on; xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)');
title('接收基带功率谱');
% 测量结果统一放右上角（不遮挡谱形）
beta = 0.5;  if isfield(R, 'Beta'), beta = R.Beta; end
txt = sprintf('中心偏移 %+.2f kHz\n占用带宽 %.0f kHz\n3dB 带宽 %.0f kHz\nRsym \\approx %g kBaud\n%s \\beta=%g', ...
    sp.center/1e3, sp.occBW/1e3, R.bw3/1e3, R.Rsym/1e3, R.pulseTag, beta);
text(0.985, 0.95, txt, 'Units', 'normalized', 'HorizontalAlignment', 'right', ...
    'VerticalAlignment', 'top', 'FontSize', 9, 'BackgroundColor', 'w', ...
    'EdgeColor', [0.6 0.6 0.6], 'Margin', 3);
f = savepng(fig, fullfile(opt.out, 'fig1_spectrum.png'));
end

% ---------- fig4/5/6 三节点星座 ----------
function f = figConst(R, opt)
if ~hasfields(R, {'yRrc', 'ySym'}), f = ''; return; end
f = {};
f{end+1} = mkSc(R.yRrc(1:min(end,opt.nscat)), opt.out, 'fig4_const_afterRRC', '匹配滤波后');
f{end+1} = mkSc(R.ySym(1:min(end,opt.nscat)), opt.out, 'fig5_const_afterTiming', '定时恢复后');
if hasfields(R, {'yCarr','frames','frameSize','bestFrameIdx'}) && ~isempty(R.frames) ...
        && ~any(isnan([R.frameSize R.bestFrameIdx]))
    m0 = R.frames(R.bestFrameIdx).start;
    f{end+1} = mkSc(R.yCarr(m0:min(m0+R.frameSize-1,end)), opt.out, 'fig6_const_afterCarrier', ...
        sprintf('载波恢复后，帧 %d 符号', R.frameSize));
end
end

% ---------- fig7 眼图（原始 sps 不抽降 + x⁴ 局部 CFO + 帧头对齐折叠） ----------
function f = figEye(R, opt)
need = {'xRaw', 'Fs', 'Rsym', 'frames'};
if ~hasfields(R, need) || isempty(R.frames), f = ''; return; end
eyeSPS = round(R.Fs / R.Rsym);
if eyeSPS < 4, f = ''; return; end                     % 过采样太低画不出眼
eyeSpan = opt.eyespan;  eyeAlpha = opt.alpha;  eyeTraces = opt.traces;
spanSym = 10;                                          % 眼图用 RRC 跨度（与主链一致）
delay = round(spanSym/2 * eyeSPS);                     % 滤波器群延迟（span/2 符号）
% 折叠基准取「最早的通过校验帧」：窗口跟着帧走（最佳帧可能在数据后段，
% 取数据开头做窗口会越界——500 MHz 信号实测踩坑）
refSym = R.frames(1).start;                            % 最早帧起始（2sps 域）
baseRaw = round(refSym * eyeSPS/2);                    % 换算到原始采样域
w0 = max(1, baseRaw - delay - eyeSPS);                 % 窗口起点（含滤波器延迟余量）
nWin = eyeTraces*eyeSpan*eyeSPS + eyeSpan*eyeSPS*20 + 200;
if w0 + nWin > numel(R.xRaw)                           % 数据不够长就截短
    nWin = numel(R.xRaw) - w0;
end
if nWin < eyeSpan*eyeSPS*100, f = ''; return; end
xF = R.xRaw(w0 : w0 + nWin - 1);
% 局部高精度 CFO（x⁴ 谱峰法）：静态 cOffEst 是全段平均，差几百 Hz 就会让
% 窗口内相位转一整圈把眼搅散；窗口内单独估一次（精度 ~2 Hz）。
zC = xF.^4;
nfftC = 2^nextpow2(numel(zC));
ZC = fftshift(fft(zC, nfftC));
[~, imC] = max(abs(ZC));
cOffLoc = (imC - nfftC/2 - 1) * R.Fs / nfftC / 4;
nF = (0:numel(xF)-1).';
xF = xF .* exp(-1j*2*pi*cOffLoc/R.Fs*nF);
rrcEye = comm.RaisedCosineReceiveFilter('RolloffFactor', 0.5, ...
    'FilterSpanInSymbols', spanSym, 'InputSamplesPerSymbol', eyeSPS, ...
    'DecimationFactor', 1);                            % 不抽降，保持 eyeSPS 样本/符号
yEye = rrcEye(xF);
yEye = yEye / max(abs(yEye));
base = (baseRaw - w0 + 1) - delay;                     % yEye 域的帧起始（扣群延迟）
bestP = max(1, base);  bestOpen = -inf;
for p = max(1, base-eyeSPS) : min(base+eyeSPS, numel(yEye) - eyeSpan*eyeSPS*20)
    nT = floor((numel(yEye)-p) / (eyeSpan*eyeSPS));
    if nT < 20, continue; end
    trP = real(yEye(p+1 : p+nT*eyeSpan*eyeSPS));
    trP = reshape(trP, eyeSpan*eyeSPS, nT);
    cRow = round(eyeSPS/2) + 1;
    zRows = [1, eyeSpan*eyeSPS];
    openness = mean(abs(trP(cRow,:))) / max(1e-9, ...
        max(mean(abs(trP(zRows(1),:))), mean(abs(trP(zRows(2),:)))));
    if openness > bestOpen, bestOpen = openness; bestP = p; end
end
nT = floor((numel(yEye)-bestP) / (eyeSpan*eyeSPS));
if nT < 20, f = ''; return; end
tr = real(yEye(bestP+1 : bestP+nT*eyeSpan*eyeSPS));
tr = reshape(tr, eyeSpan*eyeSPS, nT);
tSym = (0:eyeSpan*eyeSPS-1)/eyeSPS - 0.5;
fig = figure('Visible','off','Position',[60 60 900 520]);
hold on;
for k = 1:min(eyeTraces, nT)
    plot(tSym, tr(:,k), 'Color', [0 0.35 0.8 eyeAlpha], 'LineWidth', 0.8);
end
xline(0, 'r--', 'LineWidth', 1.2);
xline(1, 'r--', 'LineWidth', 1.2);
grid on; box on;
xlabel('符号内时间（符号）'); ylabel('归一化 I 路幅度');
title(sprintf('匹配滤波后 I 路眼图：%d 轨迹 × %d 样本/符号', ...
    min(eyeTraces,nT), eyeSPS));
xlim([tSym(1) tSym(end)]);
f = savepng(fig, fullfile(opt.out, 'fig7_eye.png'));
end

% ---------- fig8 相关峰（归一化分层：概览 + 单帧放大） ----------
function f = figCorr(R, opt)
if ~hasfields(R, {'corrAbs','peaks','frameSize'}) || isempty(R.corrAbs) ...
        || any(isnan(R.frameSize)) || isempty(R.peaks), f = ''; return; end
ca = R.corrAbs / max(R.corrAbs);
thr = 0.35;  flr = 0.55;
fp = R.frameSize;
n8 = min(numel(ca), round(3.5*fp) + 40);
fig = figure('Visible','off','Position',[60 60 1150 480]);
subplot(1,2,1);
t8 = 0:n8-1;
bg = ca(1:n8);  bg(bg > flr) = NaN;
fg = ca(1:n8);  fg(fg <= flr | fg < thr) = NaN;
plot(t8, bg, 'Color', [0.6 0.6 0.6], 'LineWidth', 0.4); hold on;
plot(t8, fg, 'b-', 'LineWidth', 1.0);
pk = R.peaks(R.peaks <= n8);
plot(pk-12, ca(pk), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 7);
yline(thr, 'k:', sprintf('门限 %.2f', thr));
grid on; xlabel('符号序号'); ylabel('归一化 |相关|');
title('全窗口概览');
legend('背景', '真峰', '通过校验峰', 'Location', 'northeast');
subplot(1,2,2);
p1 = R.peaks(1);
span2 = round(1.2 * fp);
seg = ca(max(1,p1-200) : min(end, p1-200+span2));
t2 = (0:numel(seg)-1) + max(1,p1-200);
bg2 = seg;  bg2(bg2 > flr) = NaN;
fg2 = seg;  fg2(fg2 <= flr | fg2 < thr) = NaN;
plot(t2, bg2, 'Color', [0.6 0.6 0.6], 'LineWidth', 0.5); hold on;
plot(t2, fg2, 'Color', [0 0.15 0.75], 'LineWidth', 1.3);
p2 = p1 + fp;                                          % 帧周期用定标值（不依赖相邻峰）
if p2 <= numel(ca)
    plot(p2, ca(p2), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 8);
end
plot([p1 p2], [ca(p1)+0.04 ca(p1)+0.04], 'k-', 'LineWidth', 1);
text((p1+p2)/2, ca(p1)+0.06, sprintf('帧周期 = %d 符号', fp), ...
    'HorizontalAlignment', 'center', 'FontWeight', 'bold');
plot(p1, ca(p1), 'r^', 'MarkerFaceColor', 'r', 'MarkerSize', 8);
yline(thr, 'k:');
grid on; xlabel('符号序号'); ylabel('归一化 |相关|');
title('单帧周期放大');
f = savepng(fig, fullfile(opt.out, 'fig8_preamble_corr.png'));
end

% ---------- fig9 每帧 BER（全量或示意窗口） ----------
function f = figBer(R, opt)
if ~hasfields(R, {'frames','berBest','frameSize','detectedMsg'}) || isempty(R.frames)
    f = ''; return; end
bers = [R.frames.berMask];
n = numel(bers);
if ~isempty(opt.berstart)
    idx = opt.berstart : min(opt.berstart+opt.bershow-1, n);
    fr = (1:n)';
    fr = fr(idx);
    bers = bers(idx);
    ttl = sprintf(['每帧报文体误码率示意：第 %d–%d 帧，共 %d 帧，全量 <1%% 有 %d 帧，' ...
        '<10%% 有 %d 帧，最佳 BER=%.4g，口令 %s'], ...
        fr(1), fr(end), n, sum([R.frames.berMask] < 0.01), ...
        sum([R.frames.berMask] < 0.1), R.berBest, R.detectedMsg);
else
    fr = 1:n;
    ttl = sprintf(['每帧报文体误码率：共 %d 帧，真锁 %d 帧，占比 %.1f%%，' ...
        '最佳 BER=%.4g，帧长 %d 符号，口令 %s'], n, sum(bers < 0.01), ...
        100*sum(bers < 0.01)/max(1,n), R.berBest, R.frameSize, R.detectedMsg);
end
fig = figure('Visible','off','Position',[60 60 1000 460]);
stem(fr, max(bers, 1e-4), 'filled', 'Color', [.2 .4 .8]); hold on;
yline(1e-2, 'r--', 'BER 10^{-2}', 'LabelHorizontalAlignment','left');
yline(0.5, 'm:', 'BER 0.5（假锁/旁瓣）');
set(gca, 'YScale', 'log'); ylim([1e-4 1]);
grid on; xlabel('帧序号'); ylabel('报文体 BER');
title(ttl);
f = savepng(fig, fullfile(opt.out, 'fig9_ber_per_frame.png'));
end

% ---------- 分段谱中心轨迹（频率扰动证据图） ----------
function f = figCfo(R, opt)
if ~hasfields(R, {'cfoTrack','xRaw','Fs'}) || all(isnan(R.cfoTrack)), f = ''; return; end
nSeg = numel(R.cfoTrack);
segDur = numel(R.xRaw) / (nSeg * R.Fs);
t = ((1:nSeg) - 0.5) * segDur;
fig = figure('Visible','off','Position',[60 60 1000 440]);
plot(t, R.cfoTrack/1e3, 'b.-', 'MarkerSize', 12); hold on;
yline(mean(R.cfoTrack,'omitnan')/1e3, 'k--', '均值');
grid on; xlabel('时间 (s)'); ylabel('谱中心偏移 (kHz)');
title(sprintf('分段谱中心轨迹：均值 %+.0f Hz，极差 %.0f Hz', ...
    mean(R.cfoTrack,'omitnan'), max(R.cfoTrack)-min(R.cfoTrack)));
f = savepng(fig, fullfile(opt.out, 'fig_cfo_track.png'));
end

% ---------- 工具 ----------
function ok = hasfields(R, fl)
ok = true;
for k = 1:numel(fl)
    ok = ok && isfield(R, fl{k});
end
end

function path = savepng(fig, path)
print(fig, '-dpng', '-r110', path);
close(fig);
fprintf('[figs] %s\n', path);
end

function path = mkSc(y, outDir, name, ttl)
% 红十字 = 理想 QPSK 判决点 (±√2/2, ±√2/2)：接收链把平均功率归一到 1、
% 相位模糊用 Barker 帧头校正后，同步良好的符号簇应恰好落在四个十字上。
fig = figure('Visible','off','Position',[60 60 560 520]);
plot(real(y), imag(y), 'y.', 'MarkerSize', 4); grid on; axis square;
hold on; plot(sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', ...
    'LineWidth', 1.6, 'MarkerSize', 12);
xlabel('I'); ylabel('Q'); title(ttl); xlim([-2.2 2.2]); ylim([-2.2 2.2]);
path = savepng(fig, fullfile(outDir, [name '.png']));
end
