function [v, rx] = qpsk_rt_carrier(rx, s)
%QPSK_RT_CARRIER 自适应短窗单位幅值四次方前馈载波恢复（无环路、跨块严格连续）
%
%   [v, rx] = qpsk_rt_carrier(rx, s)     s：定时恢复后的符号（1 样本/符号）
%
% 原理：u = s/|s| 消去深衰落幅值波动，−u⁴ 消去 QPSK 调制（(e^{jπ/4})⁴ = −1）。
%   ① 用 lag-L 共轭乘积估计块内平均频率斜率 wBlk 并预去偏（应对 FM 摆动/大残余 CFO）；
%   ② 留一交叉验证（LOOCV）在候选窗宽 [17 65 257] 中自动选取最优窗：
%      强维纳相位噪声（483 MHz）自动选短窗 17 符号紧跟游走，纯 AWGN（snr10dB）自动选
%      长窗 257 符号压噪；
%   ③ 左侧保留 pad=128 符号上下文、右侧留出 pad 符号等待下块，保证每个发射符号均使用
%      完整居中对称窗；
%   ④ 跨块边界仅按 π/2 整数倍对齐（不累积自由相位漂移），随后做 2 ms 快 RMS 归一。
car = rx.car;
v = complex(zeros(0,1));
if isempty(s), return, end
if any(~isfinite(s)), s(~isfinite(s)) = 0; end
if ~isempty(car.carry) && rx.kOut ~= car.kCar + numel(car.carry)
    warning('qpsk_rt: 载波级输入不连续（期望 %d 得到 %d），重置缓存', ...
        car.kCar + numel(car.carry), rx.kOut);
    car.carry = complex(zeros(0,1));  car.sLeft = complex(zeros(0,1));
    car.ok = false;  car.hasLast = false;
end
if isempty(car.carry)
    car.kCar = rx.kOut;
end
pad = floor(max(car.Wcands) / 2);
sPend = [car.carry; s(:)];
if numel(sPend) <= pad + 10
    car.carry = sPend;  rx.car = car;  return
end
nEmit = numel(sPend) - pad;
nL = numel(car.sLeft);
sAll = [car.sLeft; sPend];
nAll = numel(sAll);

% ---- 单位幅值四次方 + 块内 lag-L 频率斜率预去偏 ----
u = sAll ./ max(sqrt(real(sAll).^2 + imag(sAll).^2), eps);
u2 = u .* u;
z4raw = -(u2 .* u2);
L = max(1, min(4, floor(rx.P.Rsym / 50e3)));
stepS = max(1, floor((nAll - L) / 4000));
idxS = 1 : stepS : (nAll - L);
wBlk = angle(sum(z4raw(idxS + L) .* conj(z4raw(idxS)))) / (4*L);
kRel = (1:nAll).' - (nL + 1);
if abs(wBlk) > 1e-4
    z4 = z4raw .* exp((-4j * wBlk) * kRel);
else
    wBlk = 0;  z4 = z4raw;
end

% ---- LOOCV 自适应选取最优平滑窗宽（cumsum 滑窗 + 最多 2000 个抽样点打分）----
iLo = max(nL + 1, pad + 1);  iHi = nL + nEmit;
if iLo > iHi, iLo = nL + 1; end
nEval = iHi - iLo + 1;
stepE = max(1, floor(nEval / 2000));
idxC = (iLo : stepE : iHi).';
z4e = z4(idxC);
cs = [0; cumsum(z4)];
bestJ = -inf;  bestW = car.Wcands(1);
for W = car.Wcands
    hW = floor(W / 2);
    a = max(1, idxC - hW);  b = min(nAll, idxC + hW);
    zloo = (cs(b + 1) - cs(a)) - z4e;
    J = mean(real(z4e .* conj(zloo ./ max(sqrt(real(zloo).^2 + imag(zloo).^2), eps))));
    if J > bestJ, bestJ = J;  bestW = W; end
end
hW = floor(bestW / 2);
ivAll = (nL+1 : nL+nEmit).';
aAll = max(1, ivAll - hW);  bAll = min(nAll, ivAll + hW);
bestZsm = cs(bAll + 1) - cs(aAll);

% ---- 相位解卷绕 + 跨块严格 π/2 整数倍对齐 ----
tr = unwrap(angle(bestZsm)) / 4 + wBlk * kRel(nL+1 : nL+nEmit);
if car.hasLast
    kRot = round((car.thLast + wBlk - tr(1)) / (pi/2));
    tr = tr + kRot * (pi/2);
end
car.thLast = tr(end);  car.hasLast = true;
v = sAll(nL+1 : nL+nEmit) .* exp(-1j * tr);

% ---- 2 ms 分段快 RMS 归一（无滑窗 cumsum/sqrt 全量开销，稳住深衰落期间 Barker 峰高）----
wAgc = max(64, round(0.002 * rx.P.Rsym));
nAgc = floor(numel(v) / wAgc);
if nAgc >= 2
    nU = nAgc * wAgc;
    pv = reshape(real(v(1:nU)).^2 + imag(v(1:nU)).^2, wAgc, nAgc);
    gAgc = max(sqrt(mean(pv, 1) + eps), 1e-6);
    v(1:nU) = reshape(reshape(v(1:nU), wAgc, nAgc) ./ gAgc, nU, 1);
    if nU < numel(v), v(nU+1:end) = v(nU+1:end) / gAgc(end); end
else
    v = v / max(sqrt(mean(real(v).^2 + imag(v).^2) + eps), 1e-6);
end

% ---- 更新状态与残余频偏读数 ----
car.kOut = car.kCar;  car.kCar = car.kCar + nEmit;
car.carry = sPend(nEmit+1 : end);
car.sLeft = sAll(max(1, nL + nEmit - pad + 1) : nL + nEmit);
car.bestW = bestW;  car.ok = true;
nF = min(nEmit, max(2, round(0.02 * rx.P.Rsym)));
tt = tr(end-nF+1:end);  c = [ones(nF, 1), (0:nF-1).'] \ tt;
car.w = c(2);  car.fRes = rx.cfo + car.w * rx.P.Rsym / (2*pi);
rx.car = car;
end
