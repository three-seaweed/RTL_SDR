function V = qpsk_rt_view(V, rx, fr, xRaw, opt)
%QPSK_RT_VIEW 实时显示窗口：解码文本滚动 + 三级星座 + 帧质量条 + 频谱 + 状态栏 + 停止按钮
%
%   V = qpsk_rt_view(V, rx, fr, xRaw, opt)
%
% 首次调用传 V = [] 创建窗口；之后每块调用一次增量刷新。fr 为本块新解出的帧（可为空），
% xRaw 为本块原始样本（画频谱用，可空）。窗口内全部 ASCII 英文（部分系统的 MATLAB
% 图形窗口显示不了中文）。
% 布局：左 = 解码文本列表（最新在底部）；右上三个星座图（After timing = 定时恢复后
% 1 样本/符号、After carrier = 载波相位轨迹校正后、Latest frame = 最新一帧经前导相位
% 校正）+ 帧质量条；右下 = 接收功率谱。
% opt 字段：.lines 保留行数（缺省 600）| .specEvery 频谱隔几块刷一次（缺省 3）
% | .visible（缺省 true；批处理模式自动关闭）。
% V.stop 由 Stop 按钮或关窗置真，主循环据此退出。
if nargin < 4, xRaw = []; end
if nargin < 5, opt = struct(); end
if ~isfield(opt, 'lines'), opt.lines = 600; end
if ~isfield(opt, 'specEvery'), opt.specEvery = 3; end
if ~isfield(opt, 'visible'), opt.visible = usejava('desktop'); end
if isempty(V)
    V = struct();
    V.fig = figure('Name', 'QPSK RT Demod Monitor', 'NumberTitle', 'off', ...
        'Position', [40 40 1330 780], 'Color', 'w', 'Visible', tern(opt.visible, 'on', 'off'), ...
        'CloseRequestFcn', @(~, ~) setappdata(groot, 'qpsk_rt_stop', true));
    V.hStop = uicontrol(V.fig, 'Style', 'pushbutton', 'String', 'Stop', ...
        'Position', [15 735 90 32], 'FontSize', 11, 'Callback', @(~, ~) setappdata(groot, 'qpsk_rt_stop', true));
    V.hStat = uicontrol(V.fig, 'Style', 'text', 'Position', [115 700 1200 67], ...
        'FontSize', 10, 'FontName', 'Consolas', 'HorizontalAlignment', 'left', ...
        'BackgroundColor', [0.95 0.97 1.0]);
    V.hList = uicontrol(V.fig, 'Style', 'listbox', 'Position', [15 15 700 675], ...
        'FontSize', 11, 'FontName', 'Consolas', 'Max', 2, 'Min', 0, 'Value', 1);
    V.hQ = uicontrol(V.fig, 'Style', 'text', 'Position', [740 700 575 67], ...
        'FontSize', 9, 'FontName', 'Consolas', 'HorizontalAlignment', 'left', ...
        'BackgroundColor', [0.95 0.97 1.0]);

    % ---- 右上：三个星座图（定时后 / 载波后 / 最新帧）----
    [V.axT, V.lT] = mkConstAx(V.fig, [0.575 0.615 0.135 0.28], 'After timing (1 sps)');
    [V.axC, V.lC] = mkConstAx(V.fig, [0.725 0.615 0.135 0.28], 'After carrier');
    [V.axF0, V.lF0] = mkConstAx(V.fig, [0.875 0.615 0.115 0.28], 'Latest frame');
    % ---- 右中：帧质量条 ----
    V.axF = axes('Parent', V.fig, 'Position', [0.575 0.36 0.415 0.20]); hold(V.axF, 'on');
    V.lF = plot(V.axF, NaN, NaN, 'g.', 'MarkerSize', 7);
    ylim(V.axF, [-0.5 3.5]); xlim(V.axF, [0 300]);
    set(V.axF, 'YTick', [0 1 2 3], 'YTickLabel', {'clean', 'errs', 'dropped', 'missed'}, 'FontSize', 8);
    xlabel(V.axF, 'frame #', 'FontSize', 8); title(V.axF, 'Frame quality (last 300)', 'FontSize', 9);
    % ---- 右下：功率谱 ----
    V.axS = axes('Parent', V.fig, 'Position', [0.575 0.07 0.415 0.24]); hold(V.axS, 'on');
    V.lS = plot(V.axS, NaN, NaN, 'b', 'LineWidth', 1.0);
    grid(V.axS, 'on'); xlabel(V.axS, 'freq offset (kHz)'); ylabel(V.axS, 'PSD (dB)');
    title(V.axS, 'RX spectrum (latest block)', 'FontSize', 9);
    V.lines = {};  V.nBlk = 0;  V.qHist = [];  V.stop = false;  V.nMiss = 0;
    V.fspec = [];  V.pspec = [];
end
if ~ishandle(V.fig) || getappdata(groot, 'qpsk_rt_stop')
    V.stop = true;  return
end
V.nBlk = V.nBlk + 1;
set(V.hStop, 'String', sprintf('Stop (%.1fs)', rx.t));

% ---- 文本列表（最新在底部）----
if ~isempty(fr)
    V.lines = [V.lines, qpsk_rt_lines(fr)];
    if numel(V.lines) > opt.lines, V.lines = V.lines(end-opt.lines+1:end); end
    set(V.hList, 'String', V.lines, 'Value', numel(V.lines));
    if any([fr.valid])
        F = fr(find([fr.valid], 1, 'last'));
        sy = F.syms(1:min(end, 4000));
        set(V.lF0, 'XData', real(sy), 'YData', imag(sy));
    end
    q = zeros(1, numel(fr));
    q([fr.valid] & [fr.nErr] > 0) = 1;  q(~[fr.valid]) = 2;
    V.qHist = [V.qHist, q];
end
nM = rx.stat.nMiss - V.nMiss;                        % 本块新增漏帧 → 质量条记 3
V.nMiss = rx.stat.nMiss;
if nM > 0, V.qHist = [V.qHist, 3*ones(1, nM)]; end
if ~isempty(V.qHist)
    V.qHist = V.qHist(max(1, end-299):end);
    set(V.lF, 'XData', 1:numel(V.qHist), 'YData', V.qHist, 'Color', [0.2 0.6 0.2]);
end

% ---- 星座：定时后 / 载波后（滚动缓存 rx.disp.sTim / rx.disp.v，各留最新 3000 符号）----
if ~isempty(rx.disp.sTim)
    set(V.lT, 'XData', real(rx.disp.sTim), 'YData', imag(rx.disp.sTim));
end
if ~isempty(rx.disp.v)
    set(V.lC, 'XData', real(rx.disp.v), 'YData', imag(rx.disp.v));
end

% ---- 频谱（每 specEvery 块刷新一次；2 倍抽取后 Welch）----
if ~isempty(xRaw) && (mod(V.nBlk, opt.specEvery) == 1 || isempty(V.fspec))
    xd = xRaw(1:2:end);
    nfft = 2048;
    if numel(xd) >= nfft
        [pxx, f] = qpsk_rt_psd(xd, hann(nfft), nfft/2, nfft, rx.Fs/2, 'centered');
        V.fspec = f;  V.pspec = 10*log10(pxx + eps);
    end
end
if ~isempty(V.pspec)
    set(V.lS, 'XData', V.fspec/1e3, 'YData', V.pspec);
    yl = [min(V.pspec) max(V.pspec)]; xlim(V.axS, [V.fspec(1) V.fspec(end)]/1e3);
    ylim(V.axS, [yl(1) - 2 yl(2) + 6]);
end

% ---- 状态栏 ----
st = rx.stat;  pt = rx.stat.procT;
if numel(pt) > 5, pt = pt(6:end); end
pTxt = sprintf('%.0f', 1e3*mean(pt));
blkMs = sprintf('%.0f', 1e3*rx.blkLen/rx.Fs);
s1 = sprintf('State: %s   t = %.2f s   frames %d   clean streak %d (max %d)', ...
    rx.msg, rx.t, rx.nFr, rx.streak, rx.maxStreak);
s2 = sprintf('clean %d | errs %d | dropped %d | missed %d | resync %d | freq off %+.1f Hz | clock %+.1f ppm | proc %s / block %s ms', ...
    st.nClean, st.nErr, st.nInvalid, st.nMiss, st.nResync, rx.car.fRes, -1e6*rx.tim.eps, pTxt, blkMs);
ai = rx.acqInfo;
if ~isempty(ai) && isfield(rx, 'prm') && ~isempty(rx.prm)
    if ai.RsLineDb >= 6
        rsTxt = sprintf('%g kBaud (line %.3f kHz)', ai.Rsym/1e3, ai.RsLine/1e3);
    else
        rsTxt = sprintf('%g kBaud', ai.Rsym/1e3);
    end
    s3 = sprintf('%s | %d sps | frame %d | %d msg/fr | pwd ''%s'' | ctr %+.2f kHz | occ %.0f kHz | 3dB %.0f kHz | %s', ...
        rsTxt, ai.sps, rx.prm.frameSize, rx.prm.nMsg, rx.prm.msg, ai.center/1e3, ai.occBW/1e3, ai.bw3/1e3, ai.pulseTag);
elseif ~isempty(ai)
    s3 = sprintf('%g kBaud | %d sps | ctr %+.2f kHz | occ %.0f kHz | %s', ...
        ai.Rsym/1e3, ai.sps, ai.center/1e3, ai.occBW/1e3, ai.pulseTag);
else
    s3 = sprintf('Fs = %.4g Hz   block = %d samples', rx.Fs, rx.blkLen);
end
set(V.hStat, 'String', {s1, s2, s3});
set(V.hQ, 'String', {'const: yellow = symbols, red + = ideal QPSK points', ...
    'frame quality: clean / errs / dropped / missed', ...
    'text: one header bar per frame (counter, BER, skips)'});
end

function [ax, l] = mkConstAx(fig, pos, ttl)
ax = axes('Parent', fig, 'Position', pos); hold(ax, 'on');
l = plot(ax, NaN, NaN, 'y.', 'MarkerSize', 4);
plot(ax, sqrt(2)/2*[1 -1 1 -1], sqrt(2)/2*[1 1 -1 -1], 'r+', 'LineWidth', 1.5, 'MarkerSize', 10);
axis(ax, 'square'); xlim(ax, [-2.2 2.2]); ylim(ax, [-2.2 2.2]); grid(ax, 'on');
xlabel(ax, 'I', 'FontSize', 8); ylabel(ax, 'Q', 'FontSize', 8);
title(ax, ttl, 'FontSize', 9);
end

function s = tern(c, a, b)
if c, s = a; else, s = b; end
end
