function [rx, frNew] = qpsk_rt_runblk(rx, x, doSync)
%QPSK_RT_RUNBLK 一个采样块的流式处理（捕获期缓存过链与运行期逐块处理共用）
%
%   [rx, frNew] = qpsk_rt_runblk(rx, x, doSync)
%
% 链路：多相 RRC 匹配滤波（只算 N 样本/符号处的输出）→ 去直流 + 慢变增益归一 + 粗频偏补偿
%      （都在抽取后做，省 d 倍算力；标量增益/频移与线性滤波可交换）
%      → qpsk_rt_timing（O&M 前馈定时 + 三次插值）→ qpsk_rt_carrier（判决引导相位轨迹）
%      → 符号入缓冲；doSync 为真时再调 qpsk_rt_sync 做帧同步与解码。
% 多相分解：y(M·d) = Σ_p Σ_j h(p+1+d·j)·x_p(M−j)，x_p(m) = x(m·d−p)。相位 p 的子流首元素
% 对应虚拟样本 x(−p)=0（p≥1 首块前补一个 0），各子滤波器输出序号即网格序号 M，直接相加。
frNew = [];
n = numel(x);
d = rx.d;  a0 = rx.nFull;                         % x(1) 的绝对采样序号

% ---- 多相匹配滤波 → N 样本/符号（d==1 时直通 filter 省拷贝）----
if d == 1
    [yNew, rx.zp{1}] = filter(rx.hp{1}, 1, x, rx.zp{1});
    rx.firstBlk = false;
    rx.nFull = a0 + n;
    M = numel(yNew);
    if M < 1, return; end
else
    yp = cell(1, d);  cnt = zeros(1, d);
    for p = 0:d-1
        first = a0 + mod(-p - a0, d);                 % 本块内第一个 ≡ −p (mod d) 的绝对序号
        if first <= a0 + n - 1
            xp = x(first - a0 + 1 : d : n);
        else
            xp = zeros(0, 1);
        end
        if rx.firstBlk && p >= 1, xp = [0; xp]; end   % 虚拟样本 x(−p) = 0
        [yo, rx.zp{p+1}] = filter(rx.hp{p+1}, 1, xp, rx.zp{p+1});
        yp{p+1} = [rx.yTail{p+1}; yo];
        cnt(p+1) = numel(yp{p+1});
    end
    rx.firstBlk = false;
    rx.nFull = a0 + n;
    M = min(cnt);
    if M < 1, return; end
    Y = zeros(M, d);
    for p = 1:d
        Y(:, p) = yp{p}(1:M);
        rx.yTail{p} = yp{p}(M+1:end);
    end
    yNew = sum(Y, 2);
end
Mprev = rx.mAbs + numel(rx.yPre);                 % yNew(1) 的绝对 N 样本序号

% ---- 电平 / 信号有无（匹配滤波后功率，相对捕获时功率 −13 dB）----
p = (mean(real(yNew).^2) + mean(imag(yNew).^2));   % 匹配滤波后平均功率
if isempty(rx.emaP), rx.emaP = p; else, rx.emaP = rx.emaP + 0.2*(p - rx.emaP); end
if ~isfinite(rx.emaP) || rx.emaP <= 0, rx.emaP = eps; end
if isempty(rx.thrSig)                           % 捕获期阈值未定：视为有信号
    rx.sigOn = true;  rx.sigPrev = true;
else
    rx.sigPrev = rx.sigOn;
    rx.sigOn = p > rx.thrSig;
end

% ---- 去直流 + 增益归一 + 粗频偏补偿（相位由绝对采样序号决定，天然跨块连续）----
yNew = yNew - mean(yNew);
yNew = yNew / sqrt(rx.emaP);
if rx.cfo ~= 0
    yNew = yNew .* exp(-1j*2*pi*rx.cfo*rx.d/rx.Fs*(Mprev + (0:M-1)).');
end

% ---- 信号回归沿：对残余频偏重估（yNew 已减过 rx.cfo），载波/定时/均衡状态复位 ----
if rx.sigOn && ~rx.sigPrev
    [dc4, db4] = qpsk_rt_cfo4(yNew, rx.Fs/rx.d, 0, min(15e3, 0.1*rx.P.Rsym), rx.P.Rsym);
    if db4 >= 4
        rx.cfo = rx.cfo + dc4;
        yNew = yNew .* exp(-1j*2*pi*dc4*rx.d/rx.Fs*(Mprev + (0:M-1)).');
    end
    rx.car.ok = false;  rx.car.hasLast = false;  rx.car.sLeft = complex(zeros(0,1));
    rx.car.carry = complex(zeros(0,1));
    rx.tim.ok = false;
    rx.cma.w = rx.cma.w0;  rx.cma.tail = complex(zeros(0,1));
    rx.locked = false;  rx.pend = zeros(0, 3);  rx.miss = 0;
    rx.msg = 'signal back: relocking...';
end

if ~rx.sigOn                                    % 无信号：不发射符号，只推进状态
    keep = min(M, 4*rx.N);
    rx.mAbs = Mprev + M - keep;
    rx.yPre = yNew(end-keep+1:end);
    rx.kNext = ceil(rx.mAbs/rx.N + 0.5);
    rx.locked = false;  rx.pend = zeros(0, 3);  rx.miss = 0;  rx.streak = 0;
    rx.car.carry = complex(zeros(0,1));  rx.car.ok = false;   % 符号流在此断开：载波级缓存作废
    rx.car.sLeft = complex(zeros(0,1));  rx.car.hasLast = false;
    rx.cma.w = rx.cma.w0;  rx.cma.tail = complex(zeros(0,1));
    rx.sym = complex(zeros(0,1));  rx.symBase = 1;  rx.mDone = 0;   % 符号缓冲同样作废（残帧不再等）
    rx.msg = 'no signal: waiting...';
    return
end

% ---- 定时（O&M 前馈 + 三次插值）----
[s, rx] = qpsk_rt_timing(rx, yNew);

% ---- 显示缓存：定时后符号（窗口星座用）----
rx.disp.sTim = [rx.disp.sTim; s];
rx.disp.sTim = rx.disp.sTim(max(1, end-2999):end);

% ---- 可选：7 抽头块更新盲 CMA 均衡（对抗多径频选衰落 ISI）----
if rx.cma.en && ~isempty(s)
    [s, rx] = localCma(rx, s);
end

% ---- 载波（LOOCV 自适应短窗单位四次方前馈）----
[v, rx] = qpsk_rt_carrier(rx, s);
if ~isempty(v)
    if isempty(rx.sym) || rx.car.kOut ~= rx.symBase + numel(rx.sym)
        rx.symBase = rx.car.kOut;                  % 空缓冲或断号：从新位置重建（pend 帧作废）
        if ~isempty(rx.sym)
            warning('qpsk_rt: 符号流不连续，重置符号缓冲');
            rx.sym = complex(zeros(0,1));  rx.pend = zeros(0, 3);  rx.locked = false;  rx.miss = 0;
        end
    end
    rx.sym = [rx.sym; v]; %#ok<AGROW>
    rx.disp.v = rx.sym(max(1, end-2999):end);
end

% ---- 帧同步 / 解码 ----
if doSync
    [rx, frNew] = qpsk_rt_sync(rx);
end
end

%% ---------- 轻量 7 抽头块更新盲 CMA 均衡 ----------
function [yOut, rx] = localCma(rx, s)
cma = rx.cma;  L = cma.L;  B = cma.B;  mu = cma.mu;  w = cma.w;
s = s(:);
wAgc = min(numel(s), max(64, round(0.002 * rx.P.Rsym)));
s = s ./ max(sqrt(movmean(real(s).^2 + imag(s).^2, wAgc) + eps), 1e-6);
pad = L - 1;
if numel(cma.tail) < pad
    sPad = [zeros(pad - numel(cma.tail), 1); cma.tail; s];
else
    sPad = [cma.tail(end-pad+1:end); s];
end
n = numel(s);
yOut = complex(zeros(n, 1));
for i = 1:B:n
    m = min(B, n - i + 1);
    idx = (i : i+m-1).' + (L-1:-1:0);
    U = sPad(idx);                                % m × L Hankel 矩阵
    y = U * conj(w);
    yOut(i : i+m-1) = y;
    err = (real(y).^2 + imag(y).^2 - 1) .* y;
    w = w - mu * (U.' * conj(err)) / m;
    nw = norm(w);
    if ~isfinite(nw) || nw > 2.5 || nw < 0.3
        w = cma.w0;
    end
end
cma.w = w;
cma.tail = sPad(end-pad+1:end);
rx.cma = cma;
end
