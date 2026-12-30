function [cfo, snrDb] = qpsk_rt_cfo4(x, Fs, fGuess, span)
%QPSK_RT_CFO4 QPSK 四次方谱线法粗频偏（与静态版 localCfo4 同口径，实时链唯一实现）
%   [cfo, snrDb] = qpsk_rt_cfo4(x, Fs, fGuess, span)
% x⁴ 消去调制（e^{j4θ} = −1），剩 4·CFO 单音；在 4·fGuess ± 4·span 内找峰，峰频/4 即 CFO。
% snrDb = 峰高 / 窗内中位数 的 dB 显著度（< 6 dB 视为不可信，调用方退回谱中心值）。
% 长于 0.6 s 的数据先做 4 倍抽取再算（分辨率由时间跨度决定，不变）。
x = x(1:min(numel(x), round(4*Fs)));
if numel(x) > 6e5                               % 长数据先 4 倍抽取（谱线仍在，FFT 省 4 倍）
    x = x(1:4:end);  Fs = Fs/4;
end
z = (x(:) - mean(x)).^4;
nfft = 2^nextpow2(numel(z));
Z = fftshift(fft(z, nfft));
fz = (-nfft/2 : nfft/2-1) * Fs / nfft;
sel = abs(fz - 4*fGuess) <= 4*span;
Zs = abs(Z(sel));  fs = fz(sel);
[zm, im] = max(Zs);
cfo = fs(im) / 4;
snrDb = 20*log10(zm / max(median(Zs), eps));
end
