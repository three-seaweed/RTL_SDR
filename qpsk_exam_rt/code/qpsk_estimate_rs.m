function [Rsym, sps, RsEst, RsLine, lineDb] = qpsk_estimate_rs(x, Fs, beta, occBW)
%QPSK_ESTIMATE_RS 符号率推定（唯一实现）：谱宽粗估 → 包络谱线精测 → 最近偶数 sps
%（实时版副本：仅把 pwelch 换成向量化的 qpsk_rt_psd，其余与静态版逐字相同）
%
%   [Rsym, sps, RsEst, RsLine, lineDb] = qpsk_estimate_rs(x, Fs, beta, occBW)
%
% 步骤：粗估 RsEst = occBW/(1+beta)（实录偏宽 0~7%，sps 大时可能舍入到错档）
%       → |x|² 谱线法精测 RsLine（RRC/RC 成形在 f=Rsym 处都有离散谱线；
%          显著度 < 6 dB 视为不可信 → 退回粗估）
%       → sps 取最近偶数（收端 RRC 匹配滤波要求 sps→sps/2 解抽），Rsym = Fs/sps
% 断言：sps 在 2~64、Fs/Rsym 整数且偶数——不满足说明采集采样率与信号不匹配。
if nargin < 3 || isempty(beta), beta = 0.5; end
RsEst = occBW / (1 + beta);
[RsLine, lineDb] = localSymRateLine(x, Fs, RsEst);
sps   = 2*round(Fs / (2*RsLine));
assert(sps >= 2 && sps <= 64, ...
    'qpsk_estimate_rs: 自动推定异常——占用 %.1f kHz @Fs=%.4g，算得 sps=%d', ...
    occBW/1e3, Fs, sps);
Rsym = Fs / sps;
assert(abs(Fs/Rsym - round(Fs/Rsym)) < 1e-9, 'Fs/Rsym 必须为整数');
assert(mod(sps, 2) == 0, 'Fs/Rsym 须为偶数（RRC 匹配滤波 sps→sps/2 解抽），当前 sps=%d', sps);
end

function [Rs, lineDb] = localSymRateLine(x, Fs, RsEst)
% 符号率谱线法：|x|² 去均值后的功率谱在 f=Rsym 处有离散谱线——线性调制信号的包络平方
% 按符号周期起伏（excess bandwidth 越大谱线越强；实录 RC 信号高出 70 dB，合成 RRC 46 dB）。
% 在粗估值 ±25% 内找最高谱线；返回谱线频率与"峰高出本段中位数"的 dB 数（< 6 dB 视为不可信 → 退回粗估）。
p = abs(x).^2;  p = p - mean(p);
nfft = 2^min(20, max(14, round(log2(numel(p)/8))));   % 段长 ≈ 总长/8，Welch 多段平均压连续谱
[pxx, f] = qpsk_rt_psd(p, hann(nfft), nfft/2, nfft, Fs, 'onesided');   % 实时版：向量化 Welch
sel = f > 0.75*RsEst & f < 1.25*RsEst;
ps = pxx(sel);  fs = f(sel);
[pm, im] = max(ps);
lineDb = 10*log10(pm / median(ps));
Rs = fs(im);
if lineDb < 6, Rs = RsEst; end
end
