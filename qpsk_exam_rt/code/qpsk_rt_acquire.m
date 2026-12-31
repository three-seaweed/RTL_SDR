function rx = qpsk_rt_acquire(rx)
%QPSK_RT_ACQUIRE 捕获：对缓存段估符号率 / 粗频偏 / 谱参数 → 建流式链 → 缓存过链 → 首次定标
%
%   rx = qpsk_rt_acquire(rx)      （由 qpsk_rt_step 在 ACQ 状态自动调用）
% 用到的公共实现与静态版相同：qpsk_spec_measure（谱中心/占用带宽/3dB/6dB/成形判别）、
% qpsk_estimate_rs（谱宽粗估 → 包络谱线精测 → 最近偶数 sps）。
% 估计结果存 rx.acqInfo（供答案表与显示窗口引用）。
Fs = rx.Fs;  P = rx.P;  xa = rx.acq(1:round(P.Tacq*Fs));

% ---- 谱测量：无信号直接报错 → 进 NOSIG 等待 ----
try
    S1 = qpsk_spec_measure(xa, Fs);
catch err
    if strcmp(err.identifier, 'qpsk_spec_measure:noSignal')
        rx = localRetry(rx, 'no signal: waiting (occupied BW < 20 kHz)...');
        return
    end
    rethrow(err)
end

% ---- 符号率：自动推定或沿用入参；sps 须为偶数且 ≥ 4 ----
if isempty(P.Rsym)
    try
        [Rsym, sps, RsEst, RsLine, lineDb] = qpsk_estimate_rs(xa, Fs, P.Beta, S1.occBW);
    catch err
        rx = localRetry(rx, sprintf('symbol-rate estimate failed: %s', err.message));
        return
    end
else
    Rsym = P.Rsym;  sps = round(Fs/P.Rsym);
    RsEst = NaN;  RsLine = NaN;  lineDb = NaN;
end
if abs(Fs/Rsym - sps) > 1e-9 || mod(sps, 2) ~= 0 || sps < 4
    rx = localRetry(rx, sprintf('Fs/Rsym = %.4f must be an even integer >= 4 - change fs', Fs/Rsym));
    return
end

% ---- 先构造 RRC 匹配滤波器，并对捕获段做带限匹配滤波（滤除带外干扰）----
h = rcosdesign(P.Beta, P.Span, sps, 'sqrt');    % 单位能量 RRC
xaMf = filter(h, 1, xa);
if numel(xaMf) > numel(h), xaMf = xaMf(numel(h):end); end

% ---- 粗频偏：带限后以 0 Hz 为中心宽窗 Welch x⁴ 搜索（不被多径倾斜拉偏的 S1.center 误导）----
[cOff4, snr4] = qpsk_rt_cfo4(xaMf, Fs, 0, min(50e3, 0.2*Rsym), Rsym);
if snr4 < 4 && abs(S1.center) > 20e3
    [cOff4b, snr4b] = qpsk_rt_cfo4(xaMf, Fs, S1.center, 15e3, Rsym);
    if snr4b > snr4, cOff4 = cOff4b;  snr4 = snr4b; end
end
if snr4 >= 4, cfo = cOff4; else, cfo = S1.center; end

% ---- 完整谱参数（第一问素材）----
S2 = qpsk_spec_measure(xa, Fs, Rsym, P.Beta);
rx.spec = S2;
rx.acqInfo = struct('center', S1.center, 'cfo4', cOff4, 'cfo4Db', snr4, 'occBW', S1.occBW, ...
    'bw3', S2.bw3, 'bw6', S2.bw6, 'bw3Ratio', S2.bw3Ratio, 'bw6Ratio', S2.bw6Ratio, ...
    'pulse', S2.pulse, 'pulseTag', S2.pulseTag, 'rolloffDb', S2.rolloffDb, ...
    'Rsym', Rsym, 'sps', sps, 'RsEstBw', RsEst, 'RsLine', RsLine, 'RsLineDb', lineDb, ...
    'acqS', numel(xa)/Fs);

% ---- 建流式链 ----
P.Rsym = Rsym;  rx.P = P;
d = localDecim(sps);  N = sps/d;                 % N 样本/符号（匹配滤波抽取后）
rx.hFir = h(:);
rx.hp = cell(1, d);  rx.zp = cell(1, d);  rx.yTail = cell(1, d);   % 多相子滤波器及其状态
for p = 0:d-1
    rx.hp{p+1} = h(p+1:d:end);
    rx.zp{p+1} = zeros(numel(rx.hp{p+1})-1, 1);
    rx.yTail{p+1} = zeros(0, 1);
end
rx.firstBlk = true;
rx.N = N;  rx.d = d;  rx.nFull = 0;
rx.yPre = complex(zeros(0,1));  rx.mAbs = 0;  rx.kNext = 0;
rx.tim = struct('phi0', 0, 'eps', 0, 'Ls', max(50, round(0.001*Rsym)), 'ok', false);
rx.car = struct('w', 0, 'ok', false, 'hasLast', false, 'thLast', 0, ...
    'carry', complex(zeros(0,1)), 'sLeft', complex(zeros(0,1)), ...
    'kCar', 0, 'kOut', 0, 'Wcands', [17 65 257], 'bestW', 65, 'fRes', NaN);
w0 = zeros(7, 1);  w0(4) = 1;
rx.cma = struct('en', P.Cma, 'L', 7, 'B', 32, 'mu', 3e-3, 'w', w0, 'w0', w0, ...
    'tail', complex(zeros(0,1)));
rx.cfo = cfo;
rx.emaP = [];  rx.thrSig = [];                   % 过链首块后按匹配滤波输出功率定阈值
rx.sym = complex(zeros(0,1));  rx.symBase = 1;  rx.mDone = 0;  rx.pend = zeros(0, 3);
rx.locked = false;  rx.miss = 0;  rx.lastCnt = NaN;  rx.streak = 0;
rx.calTries = 0;
rx.state = 'CALIB';  rx.msg = 'ACQ: calibrating frame/pwd...';

% ---- 缓存段按定长块过链（不做帧同步），零头留到下一块 ----
xb = rx.acq;  rx.acq = complex(zeros(0,1));
nB = floor(numel(xb)/rx.blkLen);
for b = 1:nB
    rx = qpsk_rt_runblk(rx, xb((b-1)*rx.blkLen + (1:rx.blkLen)), false);
end
rx.pre = xb(nB*rx.blkLen + 1 : end);
if ~isempty(rx.emaP)
    rx.thrSig = 0.05*rx.emaP;  rx.sigOn = true;  rx.sigPrev = true;
end
if P.Verbose
    fprintf('[rt] 捕获：Rsym %g kBaud（sps=%d，N=%d），粗频偏 %+.2f Hz（x⁴ 显著度 %.0f dB），占用 %.1f kHz，%s\n', ...
        Rsym/1e3, sps, N, cfo, snr4, S1.occBW/1e3, S2.pulse);
end
rx.calNext = numel(rx.sym);
rx = qpsk_rt_lock(rx);
end

%% ---------- 工具 ----------
function d = localDecim(sps)
% 匹配滤波后每 d 个样本取 1，使 N = sps/d 落在 [4, 6]（O&M 定时 N≥3 即可，4 以上插值更准；
% 取满足条件的最大 d 最省算力）。N<4 说明 Fs/Rsym 太低。
d = 0;
for q = floor(sps/4) : -1 : 1
    if mod(sps, q) == 0 && sps/q >= 4 && sps/q <= 6, d = q;  break; end
end
assert(d > 0, 'qpsk_rt: Fs/Rsym = %d 太低，定时恢复需 ≥ 4 样本/符号——请提高采样率 fs', sps);
end

function rx = localRetry(rx, msgStr)
% 捕获失败：回到 ACQ，丢掉缓存重新攒
rx.state = 'ACQ';  rx.msg = msgStr;  rx.acq = complex(zeros(0,1));  rx.pre = complex(zeros(0,1));
if rx.P.Verbose, fprintf('[rt] %s\n', msgStr); end
end
