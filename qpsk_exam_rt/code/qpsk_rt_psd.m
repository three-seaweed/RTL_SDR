function [pxx, f] = qpsk_rt_psd(x, win, noverlap, nfft, Fs, sides)
%QPSK_RT_PSD 向量化 Welch 功率谱（替代解释执行的 pwelch，分段/加窗/平均口径一致）
%
%   [pxx, f] = qpsk_rt_psd(x, hann(nfft), nfft/2, nfft, Fs, 'centered')   % 与 pwelch 同签名
%
% pwelch 对每个分段逐个解释执行 FFT（实测 1 s 数据一次 0.5 s），实时版每块都要出谱；
% 这里把全部分段一次 reshape 后批量 FFT（50% 重叠的分段用偶/奇两次 reshape 交织，不做
% 逐元素索引），功率用实部²+虚部² 计算（abs(·).² 慢 18 倍）。结果与 pwelch 相同
% （功率密度归一 Fs·Σw²，单边谱除直流/Nyquist 外 ×2），dB 口径相对可比。
if nargin < 6, sides = 'centered'; end
x = x(:);  N = numel(x);
hop = nfft - noverlap;
if N < nfft
    x = [x; zeros(nfft - N, 1)];  N = nfft;        % 不足一段：补零（pwelch 同）
end
if hop == nfft/2                                   % 50% 重叠：偶/奇分段各一次 reshape
    nEven = floor((N - nfft)/(2*hop)) + 1;         % 起点 0, nfft, 2nfft, …
    nOdd = floor((N - nfft - hop)/(2*hop)) + 1;    % 起点 nfft/2, 3nfft/2, …
    nOdd = max(nOdd, 0);
    X = zeros(nfft, nEven + nOdd);
    X(:, 1:2:end) = reshape(x(1 : nfft*nEven), nfft, nEven);
    if nOdd > 0
        X(:, 2:2:end) = reshape(x(hop + 1 : hop + nfft*nOdd), nfft, nOdd);
    end
else
    nSeg = floor((N - nfft)/hop) + 1;
    X = x((1:nfft).' + (0:nSeg-1)*hop);
end
X = X .* win(:);
F = fft(X, nfft, 1);
P = (real(F).^2 + imag(F).^2) / (Fs * sum(win.^2));
pxx = mean(P, 2);
if strcmpi(sides, 'centered')
    pxx = fftshift(pxx);
    f = (-nfft/2 : nfft/2-1).' * Fs / nfft;
else
    half = nfft/2;
    pxx = pxx(1:half+1);
    pxx(2:end-1) = 2*pxx(2:end-1);
    f = (0:half).' * Fs / nfft;
end
end
