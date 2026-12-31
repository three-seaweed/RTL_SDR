function [cfo, snrDb] = qpsk_rt_cfo4(x, Fs, fGuess, span, Rsym)
%QPSK_RT_CFO4 QPSK 单位幅值四次方短窗 Welch 粗频偏估计
%   [cfo, snrDb] = qpsk_rt_cfo4(x, Fs, fGuess, span, Rsym)
%
% u = x/|x| 消去幅值起伏（深衰落/尖峰干扰），−u⁴ 消去 QPSK 调制（(e^{jπ/4})⁴ = −1），
% 剩 4·CFO 单音；采用 ~4 ms 短窗 Welch 匹配强相位噪声线宽（避免长相干 FFT 能量摊薄），
% 4× 零填充 + 对数三点抛物线细化峰频。禁止无滤波过抽取：抽样后保证
% Fs_dec ≥ max(2·Rsym, 10·span + 4·|fGuess|)。
% snrDb = 峰高 / 窗内中位数 [dB]（平均 ~250 段后 ≥ 4 dB 即可信）。
if nargin < 5, Rsym = []; end
x = x(:);
x = x(1:min(numel(x), round(2*Fs)));
x = x - mean(x);
minFs = 10*span + 4*abs(fGuess);
if ~isempty(Rsym), minFs = max(minFs, 2*Rsym); end
if minFs > 0 && Fs > 2*minFs
    dec = floor(Fs / minFs);
    if dec >= 2
        x = x(1:dec:end);  Fs = Fs / dec;
    end
end
u = x ./ max(abs(x), eps);
z = -(u.^4);
nseg = 2^round(log2(max(256, min(numel(z), 0.004*Fs))));
if nseg > numel(z), nseg = 2^floor(log2(max(64, numel(z)))); end
nfft = max(nseg, 4*nseg);                        % 4× 零填充提升插值精度
hop = nseg / 2;
N = numel(z);
if N < nseg, z = [z; zeros(nseg - N, 1)];  N = nseg; end
nEven = floor((N - nseg)/(2*hop)) + 1;
nOdd = max(0, floor((N - nseg - hop)/(2*hop)) + 1);
X = zeros(nseg, nEven + nOdd);
X(:, 1:2:end) = reshape(z(1 : nseg*nEven), nseg, nEven);
if nOdd > 0
    X(:, 2:2:end) = reshape(z(hop + 1 : hop + nseg*nOdd), nseg, nOdd);
end
win = hann(nseg);
X = X .* win;
F = fft(X, nfft, 1);
P = fftshift(mean(real(F).^2 + imag(F).^2, 2));
fz = (-nfft/2 : nfft/2-1).' * Fs / nfft;
sel = abs(fz - 4*fGuess) <= 4*span;
if ~any(sel), cfo = fGuess;  snrDb = -inf;  return; end
Ps = P(sel);  fs = fz(sel);
[pm, im] = max(Ps);
% 三点对数抛物线细化峰频
delta = 0;
if im > 1 && im < numel(Ps)
    y1 = log(Ps(im-1) + eps);  y2 = log(Ps(im) + eps);  y3 = log(Ps(im+1) + eps);
    den = y1 - 2*y2 + y3;
    if den < 0, delta = max(min(0.5*(y1 - y3)/den, 0.5), -0.5); end
end
cfo = (fs(im) + delta*(fz(2) - fz(1))) / 4;
snrDb = 10*log10(pm / max(median(Ps), eps));
end
