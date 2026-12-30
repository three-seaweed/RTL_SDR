function [s, rx] = qpsk_rt_timing(rx, yNew)
%QPSK_RT_TIMING 前馈符号定时（Oerder-Meyr 谱线法）+ 三次插值，输出 1 样本/符号
%
%   [s, rx] = qpsk_rt_timing(rx, yNew)     yNew：匹配滤波后 N 样本/符号的新样本
%
% 原理：线性调制信号的 |y(t)|² 以符号周期 T 为周期循环平稳，其谱在 f=1/T 处有离散谱线，
% 谱线相位 = −2π·τ/T（τ 为定时相位）。每个子块（Ls 符号，约 10 ms）测一次谱线相位 τ̂，
% 对当前定时模型 φ(k) = phi0 + eps·k（eps = 收发钟差，符号/符号）的残差做线性拟合，
% 同时修正定时相位与钟差；再按模型位置对 N 样本/符号数据做 Catmull-Rom 三次插值。
% 全前馈：无环路、无收敛暂态，块内钟差漂移也能跟住（50 ppm @200 kBaud 每块漂 1 符号）。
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
yS = yAll(i0 + (1:nS*LsN));  p = real(yS).*real(yS) + imag(yS).*imag(yS);   % |y|²（实部²+虚部²）
P = reshape(p, N, Ls*nS);
tone = exp(-2j*pi*(0:N-1).'/N);
S = sum(reshape(tone.' * P, Ls, nS), 1);           % 1×nS：各子块的符号率谱线（矩阵乘一次完成）
tau = -angle(S)/(2*pi);                            % 定时相位（符号单位，(−0.5,0.5]）
ks = ((sLo:sHi) + 0.5).*Ls;                        % 子块中心的网格符号序号

% ---- 残差线性拟合（先剔除离群子块）----
r = tau - (T.phi0 + T.eps*ks);  r = r - round(r);  % 折到 (−0.5,0.5]
med = median(r);  keep = abs(r - med) < 0.15;
nKeep = sum(keep);
kref = 0;  c = [0; 0];
if nKeep >= 2
    kr = ks(keep);  kref = kr(1);
    A = [ones(nKeep, 1), (kr - kref).'];
    c = A \ r(keep).';                             % c(1)：kref 处相位修正；c(2)：钟差修正
elseif nKeep == 1
    kref = ks(keep);  c = [r(keep); 0];
end
kappa = nKeep/(nKeep + 3);                         % 子块少时钟差修正放小步
epsNew = T.eps + kappa*c(2);
epsNew = max(min(epsNew, 2e-4), -2e-4);            % 钟差限幅 ±200 ppm
phiNew = T.phi0 + c(1) + (T.eps - epsNew)*kref;    % 模型在 kref 处的值 = 旧模型 + c(1)
rx.tim.phi0 = phiNew;  rx.tim.eps = epsNew;

% ---- 按模型位置发射符号 k = kNext..kEnd（三次插值需左右各 2 个样本）----
kE = floor((numel(yAll) - 3 + m0)/N/(1 + epsNew) - phiNew/(1 + epsNew));
if kE < rx.kNext
    rx.yPre = yAll;  return
end
k = (rx.kNext:kE).';
pos = N*(k + phiNew + epsNew*k) - m0 + 1;          % yAll 域 1 基位置
pos = min(max(pos, 2), numel(yAll) - 2);           % 钳位到插值窗内：模型块间跳变时宁可
                                                   % 个别符号取样点被钳（轻微失真），也不跳过
                                                   % 符号——跳号会打断符号流连续性（载波级断言）
i = floor(pos);  f = pos - i;
y0 = yAll(i-1);  y1 = yAll(i);  y2 = yAll(i+1);  y3 = yAll(i+2);
s = y1 + 0.5*f.*(y2 - y0 + f.*(2*y0 - 5*y1 + 4*y2 - y3 + f.*(3*(y1 - y2) + y3 - y0)));
rx.kOut = k(1);

% ---- 保留尾部：下一符号位置前 N+3 个样本起（余量须覆盖一个符号周期 + 定时模型
% 块间修正的跳变，只留 2 个样本时弱信号下首符号会落窗 外被跳过 → 符号流断号）----
posN = N*((kE+1) + phiNew + epsNew*(kE+1)) - m0 + 1;
iKeep = max(1, floor(posN) - (N + 3));
rx.yPre = yAll(iKeep:end);
rx.mAbs = m0 + iKeep - 1;
rx.kNext = kE + 1;
end
