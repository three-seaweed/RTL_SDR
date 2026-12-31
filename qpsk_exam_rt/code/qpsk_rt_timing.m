function [s, rx] = qpsk_rt_timing(rx, yNew)
%QPSK_RT_TIMING 前馈符号定时（1 ms 子块 O&M 谱线法 + 复数 lag-1 无卷绕钟差估计）
%
%   [s, rx] = qpsk_rt_timing(rx, yNew)     yNew：匹配滤波后 N 样本/符号的新样本
%
% 原理：|y(t)|² 在符号率 f=1/T 处有离散谱线，谱线相位 = −2π·τ/T。将子块缩至约 1 ms
% （500 kBaud 下 Ls=500，±200 ppm 钟差每子块仅漂 0.1 符号，绝不卷绕），用相邻子块
% 复数共轭乘积 S(i+1)·conj(S(i)) 直接无卷绕估计钟差初值与跳变，再做加权线性拟合；
% 最后按模型位置做 Catmull-Rom 三次插值到 1 样本/符号。
N = rx.N;  T = rx.tim;  Ls = T.Ls;
s = complex(zeros(0,1));
yAll = [rx.yPre; yNew(:)];
m0 = rx.mAbs;  m1 = m0 + numel(yAll);
LsN = N*Ls;
sLo = ceil(m0/LsN);  sHi = floor(m1/LsN) - 1;     % 完整落在 [m0,m1) 内的子块
nS = sHi - sLo + 1;
if nS < 1
    rx.yPre = yAll;  return                        % 不足一个子块：全部留到下块
end
i0 = sLo*LsN - m0;                                 % 首子块起点（yAll 的 0 基偏移）
yS = yAll(i0 + (1:nS*LsN));  p = real(yS).*real(yS) + imag(yS).*imag(yS);
P = reshape(p, N, Ls*nS);
tone = exp(-2j*pi*(0:N-1).'/N);
S = sum(reshape(tone.' * P, Ls, nS), 1);           % 1×nS：各子块符号率谱线
ks = ((sLo:sHi) + 0.5).*Ls;                        % 子块中心的网格符号序号

% ---- 复数 lag-1 无卷绕钟差估计 + 加权稳健线性拟合 ----
if nS >= 2
    if ~isfield(T, 'ok') || ~T.ok
        dS = S(2:end) .* conj(S(1:end-1));
        eps0 = max(min(-angle(sum(dS)) / (2*pi*Ls), 2e-4), -2e-4);
        S0 = S .* exp(2j*pi*eps0*ks);
        phi0_0 = -angle(sum(S0)) / (2*pi);
        r = -angle(S0 .* exp(2j*pi*phi0_0)) / (2*pi);
        w = abs(S);
        med = median(r);  keep = abs(r - med) < 0.2;  nKeep = sum(keep);
        if nKeep >= 3
            kr = ks(keep);  kref = kr(1);  wk = w(keep).';
            if sum(wk) <= 0, wk = ones(nKeep, 1); end
            A = [ones(nKeep, 1), (kr - kref).'] .* wk;
            c = A \ (r(keep).' .* wk);
            epsNew = max(min(eps0 + c(2), 2e-4), -2e-4);
            phiNew = phi0_0 + c(1) + (eps0 - epsNew)*kref;
        else
            epsNew = eps0;  phiNew = phi0_0;
        end
        rx.tim.ok = true;
    else
        % 网格坐标映射回符号坐标，使模型 phi0 + eps*kSym 与插值 pos = N*(k + phi0 + eps*k) 一致
        kSym = (ks - T.phi0) / (1 + T.eps);
        Sd = S .* exp(2j*pi*(T.phi0 + T.eps*kSym));
        dEps0 = -angle(sum(Sd(2:end) .* conj(Sd(1:end-1)))) / (2*pi*Ls);
        if abs(dEps0) * (ks(end) - ks(1)) > 0.2
            epsBase = max(min(T.eps + dEps0, 2e-4), -2e-4);
            kref0 = kSym(ceil(numel(kSym)/2));
            phiBase = T.phi0 + (T.eps - epsBase)*kref0;
            Sd = S .* exp(2j*pi*(phiBase + epsBase*kSym));
        else
            epsBase = T.eps;  phiBase = T.phi0;
        end
        phMean = -angle(sum(Sd)) / (2*pi);
        r = phMean - angle(Sd .* exp(2j*pi*phMean)) / (2*pi);
        w = abs(S);
        keep = abs(r - phMean) < 0.2;  nKeep = sum(keep);
        if nKeep >= 3
            kr = kSym(keep);  kref = kr(1);  wk = w(keep).';
            if sum(wk) <= 0, wk = ones(nKeep, 1); end
            A = [ones(nKeep, 1), (kr - kref).'] .* wk;
            c = A \ (r(keep).' .* wk);
            kappa = nKeep / (nKeep + 10);
            epsNew = max(min(epsBase + kappa*c(2), 2e-4), -2e-4);
            phiNew = phiBase + c(1) + (epsBase - epsNew)*kref;
        else
            epsNew = epsBase;  phiNew = phiBase;
        end
    end
else
    tau = -angle(S) / (2*pi);
    r = tau - (T.phi0 + T.eps*ks);  r = r - round(r);
    epsNew = T.eps;
    phiNew = T.phi0 + r;
end
rx.tim.phi0 = phiNew;  rx.tim.eps = epsNew;

% ---- 按模型位置发射符号 k = kNext..kEnd（三次插值需左右各 2 个样本）----
kE = floor((numel(yAll) - 3 + m0)/N/(1 + epsNew) - phiNew/(1 + epsNew));
if kE < rx.kNext
    rx.yPre = yAll;  return
end
k = (rx.kNext:kE).';
pos = N*(k + phiNew + epsNew*k) - m0 + 1;          % yAll 域 1 基位置
pos = min(max(pos, 2), numel(yAll) - 2);           % 钳位防跳号打断符号流连续性
i = floor(pos);  f = pos - i;
y0 = yAll(i-1);  y1 = yAll(i);  y2 = yAll(i+1);  y3 = yAll(i+2);
s = y1 + 0.5*f.*(y2 - y0 + f.*(2*y0 - 5*y1 + 4*y2 - y3 + f.*(3*(y1 - y2) + y3 - y0)));
rx.kOut = k(1);

% ---- 保留尾部：下一符号位置前 N+3 个样本起 ----
posN = N*((kE+1) + phiNew + epsNew*(kE+1)) - m0 + 1;
iKeep = max(1, floor(posN) - (N + 3));
rx.yPre = yAll(iKeep:end);
rx.mAbs = m0 + iKeep - 1;
rx.kNext = kE + 1;
end
