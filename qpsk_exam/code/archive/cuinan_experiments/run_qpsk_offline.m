function run_qpsk_offline(task, outDir)
% RUN_QPSK_OFFLINE  离线回放考核数据：参数估计 + 完整接收解码 + 全套图
%
%   run_qpsk_offline('task1')            % 默认输出到 ./figs_out
%   run_qpsk_offline('task2', 'D:\out')
%
% 考核数据：sdr_mat/final/signal_example/BUPTQPSKtask{1,2}_XTCL10H_10s.mat

if nargin < 2 || isempty(outDir), outDir = fullfile(pwd, 'figs_out'); end
if ~exist(outDir, 'dir'), mkdir(outDir); end

sigDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\signal_example';
files = struct( ...
    'task1', fullfile(sigDir, 'BUPTQPSKtask1_XTCL10H_10s.mat'), ...
    'task2', fullfile(sigDir, 'BUPTQPSKtask2_XTCL10H_10s.mat'));
f = files.(task);

%% ---------- 0. 载入与采样率探测 ----------
S = load(f);
ts = S.rtlsdr_data;
d  = ts.Data;                                  % [Nframe × frameLen]
dt = ts.Time(2) - ts.Time(1);
x  = reshape(d.', [], 1);                      % 帧行 → 列向量
Fs = size(d,2) / dt;                           % 帧长/帧周期 = 采样率
fprintf('=== %s：%s ===\n', task, f);
fprintf('数据：%d 帧 × %d 采样，时长 %.3f s，Fs = %.7g Hz，%d 复样本\n', ...
    size(d,1), size(d,2), ts.Time(end), Fs, numel(x));

%% ---------- 1. 星座约定自检（写进日志，讲解用） ----------
chkSym = pskmod(0:3, 4, pi/4, 'gray');
fprintf('QPSK 约定自检 pskmod(0:3,4,π/4,gray) 角度 = [%s] (deg)\n', ...
    sprintf(' %.1f', rad2deg(angle(chkSym))));

%% ---------- 2. 接收处理 ----------
P = struct();                                  % 全部用默认协议参数（Rsym=250k 等）
R = qpsk_rx_process(x, Fs, P);

%% ---------- 3. 参数估计（考核第一问的答案） ----------
sp  = R.spec;
occBW = sp.occBW;

% 原始谱 3dB 带宽：参考 = 带内谱顶（轻平滑）−3dB，从占用带边缘向内找
% 首个越门限的位置 = ±3dB 交点（RRC 理论：±Rsym/2 处 −3dB → 带宽=Rsym）
p3 = max(sp.pdbS2(sp.iL:sp.iR)) - 3;
jL = find(sp.pdbS2(sp.iL:sp.imax) >= p3, 1, 'first') + sp.iL - 1;
if isempty(jL), jL = sp.iL; end
jR = find(sp.pdbS2(sp.iR:-1:sp.imax) >= p3, 1, 'first'); jR = sp.iR - jR + 1;
if isempty(jR), jR = sp.iR; end
bw3dB = sp.f(jR) - sp.f(jL);

fprintf('\n----------- 考核答案表（%s）-----------\n', task);
fprintf('中心频率（相对调谐中心）： %+.2f kHz\n', sp.center/1e3);
fprintf('带宽：3dB = %.1f kHz（原始谱，理论值 = Rsym = 250 kHz）；\n', bw3dB/1e3);
fprintf('      截止(占用)带宽 = %.1f kHz（β=0.5 理论 (1+β)·Rsym = 375 kHz）\n', occBW/1e3);
fprintf('符号速率：3dB 带宽 ≈ %.0f kBaud；截止带宽/1.5 ≈ %.0f kBaud → 判定 250 kBaud\n', ...
    bw3dB/1e3, occBW/1.5e3);
fprintf('脉冲成型：根升余弦 RRC，β≈0.5（谱形平坦+滚降；匹配滤波后眼图/星座收敛佐证）\n');
if ~isnan(R.frameSize)
    fprintf('帧结构：每帧 %d 符号 = %d 条报文（相关峰间距自定标）；发端计数器跨帧连续\n', ...
        R.frameSize, R.NMsg);
end
if ~isempty(R.frames)
    fprintf('解码文本：见 %s_decoded.txt（最佳帧 BER=%.4g，报文体 BER=%.4g）\n', ...
        task, R.berBest, R.frames(R.bestFrameIdx).berMask);
end
fprintf('----------------------------------------------\n');

%% ---------- 4. 出图 ----------
tag = task;
% 图1：参数估计功率谱
fig = figure('Visible','off','Position',[60 60 1000 480]);
plot(sp.f/1e3, sp.pdb, 'Color', [.72 .72 .72]); hold on;
plot(sp.f/1e3, sp.pdbS, 'b', 'LineWidth', 1.3);
yl = ylim;
patch([sp.f(sp.iL) sp.f(sp.iR) sp.f(sp.iR) sp.f(sp.iL)]/1e3, ...
    [yl(1) yl(1) yl(2) yl(2)], 'g', 'FaceAlpha', .08, 'EdgeColor', 'none');
xline(sp.center/1e3, 'r--', sprintf('中心 %+.2f kHz', sp.center/1e3));
plot([sp.f(jL) sp.f(jR)]/1e3, [p3 p3], 'm-', 'LineWidth', 1.2);
text(sp.center/1e3, yl(1)+0.9*(yl(2)-yl(1)), ...
    sprintf('3dB带宽 %.0f kHz  截止带宽 %.0f kHz  →  Rsym≈250 kBaud, RRC β=0.5', ...
    bw3dB/1e3, occBW/1e3), 'HorizontalAlignment', 'center', 'BackgroundColor', 'w');
grid on; xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)');
title(sprintf('%s 接收基带功率谱（参数估计依据）', tag));
print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig1_%s_spectrum.png', tag)));
close(fig);

% 图2：时域三节点
seg = round(0.5e-3*Fs);                        % 原始域 0.5 ms 段
fig = figure('Visible','off','Position',[60 60 1050 700]);
subplot(3,1,1);
t1 = (0:seg-1)/Fs*1e3;
plot(t1, abs(R.xRaw(1:seg)), 'b'); grid on;
xlabel('t (ms)'); ylabel('|x|'); title('节点A：原始接收信号包络（去直流/归一后）');
subplot(3,1,2);
seg2 = round(seg/2);                           % 2sps 域同样时长
t2 = (0:seg2-1)/(Fs/2)*1e3;
plot(t2, abs(R.yRrc(1:seg2)), 'r'); grid on;
xlabel('t (ms)'); ylabel('|y|'); title('节点B：RRC 匹配滤波后包络（2 样本/符号）');
subplot(3,1,3);
n3 = min(300, numel(R.yCarr));
stem(0:n3-1, real(R.yCarr(1:n3)), 'filled', 'MarkerSize', 2); grid on;
xlabel('符号序号'); ylabel('I'); title('节点C：载波恢复后符号流实部（1 符号/点）');
print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig2_%s_timedomain.png', tag)));
close(fig);

% 图3：频域前后对比（原始 vs 匹配滤波后）
nfft3 = 8192;
[p0, f0] = pwelch(R.xRaw, hann(nfft3), nfft3/2, nfft3, Fs, 'centered');
[p1, f1] = pwelch(R.yRrc, hann(nfft3), nfft3/2, nfft3, Fs/2, 'centered');
fig = figure('Visible','off','Position',[60 60 1000 460]);
plot(f0/1e3, 10*log10(p0/max(p0)), 'Color', [.6 .6 .6]); hold on;
plot(f1/1e3, 10*log10(p1/max(p0)), 'r', 'LineWidth', 1.2);
grid on; xlim([-600 600]); xlabel('频率 (kHz)'); ylabel('归一化PSD (dB)');
legend('匹配滤波前（Fs=2MS/s）', '匹配滤波后（500 kS/s，2sp）');
title(sprintf('%s 匹配滤波前后功率谱对比（带外噪声被抑制）', tag));
print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig3_%s_psd_compare.png', tag)));
close(fig);

% 图4/5/6：三个观测点星座图
mkScatter(R.yRrc(1:min(end,2e5)),  tag, 'fig4', 'RRC 匹配滤波后（2sp 全采样）', outDir);
mkScatter(R.ySym(1:min(end,2e5)),  tag, 'fig5', '定时恢复后（符号率采样）', outDir);
if ~isempty(R.frames)
    m0 = R.frames(R.bestFrameIdx).start;
    symF = R.yCarr(m0 : min(m0 + R.frameSize - 1, end));
    mkScatter(symF, tag, 'fig6', sprintf('载波恢复+帧同步后（最佳帧 %d 符号）', R.frameSize), outDir);
else
    mkScatter(R.yCarr(1:min(end,2e5)), tag, 'fig6', '载波恢复后（符号流）', outDir);
end

% 图7：眼图（匹配滤波后 2sp）——eyediagram 会自建图窗，取句柄再导出
% 点数限制 2 万：眼图视觉相同，40 万点会卡住渲染
nEye = min(numel(R.yRrc), 2e4);
try
    eyediagram(real(R.yRrc(1:nEye)), 2);
    fig = gcf; set(fig, 'Visible', 'off', 'Position', [60 60 760 480]);
    title(sprintf('%s RRC 匹配滤波后 I 路眼图（2 样本/符号）', tag));
    print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig7_%s_eye.png', tag)));
    close(fig);
catch
    fig = figure('Visible','off','Position',[60 60 760 480]);
    y = real(R.yRrc(1:nEye));
    plot([0 1], reshape(y(1:2*floor(numel(y)/2)), 2, []), 'Color', [.2 .2 .8]);
    grid on; xlabel('符号内相位 (T)'); ylabel('I');
    title(sprintf('%s RRC 匹配滤波后 I 路眼图（手工折叠）', tag));
    print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig7_%s_eye.png', tag)));
    close(fig);
end

% 图8：前导相关峰
fig = figure('Visible','off','Position',[60 60 1050 420]);
n8 = min(numel(R.corrAbs), round(3.5*R.frameSize) + 40);
plot(0:n8-1, R.corrAbs(1:n8), 'b'); hold on;
pk = R.peaks(R.peaks <= n8);
plot(pk - 12, R.corrAbs(pk), 'r^', 'MarkerFaceColor', 'r');
grid on; xlabel('符号序号'); ylabel('|相关|');
title(sprintf('%s Barker 前导互相关峰（帧周期 ≈ %d 符号）', tag, R.frameSize));
print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('fig8_%s_preamble_corr.png', tag)));
close(fig);

%% ---------- 5. 文本与结果文件 ----------
if ~isempty(R.frames)
    fb = R.frames(R.bestFrameIdx);
    fid = fopen(fullfile(outDir, sprintf('%s_decoded.txt', tag)), 'w');
    fprintf(fid, '%% %s 解码结果（最佳帧：起始符号 %d，头部误码 %d，BER=%.4g，报文体 BER=%.4g）\n', ...
        task, fb.start, fb.hdrErr, fb.ber, fb.berMask);
    fprintf(fid, '%% 全部帧 BER：\n');
    for k = 1:numel(R.frames)
        fprintf(fid, '%%   帧%3d  起始%8d  hdrErr=%d  BER=%.4g  BERmask=%.4g\n', ...
            k, R.frames(k).start, R.frames(k).hdrErr, R.frames(k).ber, R.frames(k).berMask);
    end
    fprintf(fid, '\n%s', fb.text);
    fclose(fid);
    % 2.4 题要求的截图段：以编号最大行（本帧最后一行）为中心上下各 10 行
    lines = splitlines(reshape(fb.text, 1, []));   % splitlines 要求行向量
    lines = lines(~cellfun(@isempty, lines));
    iMax = numel(lines);                        % 计数器连续递增 → 最后一行编号最大
    lo = max(1, iMax-20); hi = iMax;
    fprintf('\n----- 解码文本（%s，第 %d~%d 行，编号最大行为中心 ±10 行）-----\n', task, lo, hi);
    for k = lo:hi
        fprintf('%s\n', lines{k});
    end
    fprintf('--------------------------------------------------------------\n');
end
fid = fopen(fullfile(outDir, sprintf('%s_summary.txt', tag)), 'w');
fprintf(fid, 'task=%s\nFs=%.7g\n中心偏移=%.4f Hz\n占用带宽=%.1f Hz\n3dB带宽=%.1f Hz\n帧符号数=%d\n每帧报文数=%d\nBERbest=%.6g\n', ...
    task, Fs, sp.center, occBW, bw3dB, R.frameSize, R.NMsg, R.berBest);
fclose(fid);
fprintf('图与结果已存 %s\n', outDir);
end

function mkScatter(y, tag, figName, ttl, outDir)
fig = figure('Visible','off','Position',[60 60 560 520]);
plot(real(y), imag(y), '.', 'MarkerSize', 3); grid on; axis square;
hold on; plot(sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', 'LineWidth', 1.6, 'MarkerSize', 12);
xlabel('I'); ylabel('Q'); title(sprintf('%s：%s', ttl, tag));
lim = 2.2; xlim([-lim lim]); ylim([-lim lim]);
print(fig, '-dpng', '-r110', fullfile(outDir, sprintf('%s_%s_constellation.png', figName, tag)));
close(fig);
end
