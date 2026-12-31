function [x, truth] = qpsk_rt_tx_sim(Rsym, Fs, NMsg, msg, ic, shape, durS, esn0Db, extra)
%QPSK_RT_TX_SIM 实时版测试信号合成器 = qpsk_tx_sim（考核协议）+ 实时链压力损伤
%
%   [x, truth] = qpsk_rt_tx_sim(Rsym, Fs, NMsg, msg, ic, shape, durS, esn0Db, extra)
%
% 前 8 个参数与 qpsk_tx_sim 完全相同（帧结构/映射/成形/静态 CFO −800 Hz/分数延迟/AWGN）。
% extra（可缺省）为实时链要对抗的额外损伤：
%   .ppm      发收钟差 [ppm]（发端符号钟相对收端采样钟，如 20 → 每秒漂 20 ppm×Rsym 个符号）
%   .driftA   残余频偏摆动幅度 [Hz]，.driftF 摆动频率 [Hz]（可给两元素做双频摆动）
%   .gap      [t1 t2] 信号中断区间 [s]（发端按住不发，计数器在底下继续走 → 恢复后编号跳变）
%   .cfo      覆盖基础 CFO [Hz]（缺省沿用 qpsk_tx_sim 的 −800）
%   .pnStd    维纳相位噪声步进标准差 [rad/符号]（缺省 0）
% truth 额外带 .gap / .ppm / .pnStd 字段，供测试断言使用。
if nargin < 9 || isempty(extra), extra = struct(); end
if ~isfield(extra, 'ppm'), extra.ppm = 0; end
if ~isfield(extra, 'driftA'), extra.driftA = 0; end
if ~isfield(extra, 'driftF'), extra.driftF = 0.4; end
if ~isfield(extra, 'gap'), extra.gap = []; end
if ~isfield(extra, 'pnStd'), extra.pnStd = 0; end
pad = 0.2;                                            % 钟差重采样留边
[x, truth] = qpsk_tx_sim(Rsym, Fs, NMsg, msg, ic, shape, durS + pad, esn0Db);
N = numel(x);  t = (0:N-1).'/Fs;
if isfield(extra, 'cfo') && ~isempty(extra.cfo)
    x = x .* exp(1j*2*pi*(extra.cfo + 800)/Fs*(0:N-1).');   % 把 −800 改成指定值
end
if extra.ppm ~= 0
    p = (1 + extra.ppm*1e-6) * (0:N-1).';             % 发钟快 → 信号时间压缩
    x = interp1((0:N-1).', x, p, 'spline', 0);
end
if any(extra.driftA)
    a = extra.driftA(:);  f = extra.driftF(:);
    if numel(f) < numel(a), f = f(end)*ones(numel(a), 1); end
    ph = zeros(N, 1);
    for q = 1:numel(a)
        ph = ph + (a(q)/f(q)) * sin(2*pi*f(q)*t + 0.7*q);   % 瞬时频率幅度 a，摆动频率 f
    end
    x = x .* exp(1j*ph);
end
if extra.pnStd > 0
    sps = Fs / Rsym;
    x = x .* exp(1j * cumsum((extra.pnStd / sqrt(sps)) * randn(N, 1)));
end
if ~isempty(extra.gap)
    i1 = max(1, round(extra.gap(1)*Fs) + 1);  i2 = min(N, round(extra.gap(2)*Fs));
    if isfinite(esn0Db)                                   % 中断期只剩噪声（与信号同噪声底）
        sigP = mean(abs(x).^2);
        x(i1:i2) = sqrt(sigP/(1 + 10^(esn0Db/10))/2) * (randn(i2-i1+1, 1) + 1j*randn(i2-i1+1, 1));
    else
        x(i1:i2) = 0;
    end
end
x = x(1 : min(N, round(durS*Fs)));
truth.ppm = extra.ppm;  truth.driftA = extra.driftA;  truth.gap = extra.gap;  truth.pnStd = extra.pnStd;
truth.durS = durS;
end
