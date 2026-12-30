function [x, truth] = qpsk_tx_sim(Rsym, Fs, NMsg, msg, ic, shape, durS, esn0Db)
%QPSK_TX_SIM 按考核协议合成 QPSK 复基带信号（无信号时回归/诊断用）
% 用法：
%   [x, truth] = qpsk_tx_sim(200e3, 2.4e6, 40, 'Merry Christmas!', [0 0 0 0], 'Square root', 6, 20)
%   Rsym 符号率 [Hz]；Fs 采样率（须为 Rsym 偶数倍）；NMsg 每帧报文条数；msg 口令；
%   ic 解扰初相（4 bit）；shape 成形：'Square root'(RRC) / 'Normal'(RC)；
%   durS 时长 s；esn0Db Es/N0 [dB]（inf = 无噪声）
% 协议（与 qpsk_rx_process 一致）：帧 = Barker13×2 帧头（26 bit=13 符号，符号=chip·e^{-j3π/4}）
%   + NMsg 条 "口令 %03d\n"（7bit ASCII，MSB 在前，编号跨帧连续递增）逐帧复位加扰 [1 1 1 0 1]
%   → QPSK Gray 映射（角度 = π/4 + idx·π/2，idx = 2b1 + (b1 xor b2)）→ RRC/RC 成形(β=0.5, span 10)
% 信道：随机相位 0.7 rad、CFO −800 Hz、分数延迟 0.37 符号、AWGN、直流偏置、峰值归一到 0.3
% 输出 x 为列向量（durS 秒）；truth 含 frameSize/NMsg/msg/sps。
sps     = round(Fs / Rsym);
barker  = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
Lb      = numel(barker);
hdrBits = repelem(barker > 0, 2);                   % +1→11, −1→00（符号 = chip·e^{-j3π/4}）
mL         = numel(msg) + 5;                        % 口令 + 空格 + 3 位编号 + \n
bitsPerMsg = mL * 7;
assert(mod(NMsg*bitsPerMsg, 2) == 0, '载荷 bit 数须为偶数（符号对齐）');
truth = struct('frameSize', Lb + NMsg*bitsPerMsg/2, 'NMsg', NMsg, 'msg', msg, 'sps', sps);
nFr = ceil((durS + 1.5) * Rsym / truth.frameSize) + 2;   % 多生成 1.5 s，供掐头与 0.5 s 起始偏移
rng(7);
scr = comm.Scrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], 'InitialConditions', ic);
bitsAll = zeros(nFr * truth.frameSize * 2, 1);
for k = 1:nFr
    nums  = mod((k-1)*NMsg + (0:NMsg-1), 1000);
    lines = arrayfun(@(cn) sprintf('%s %03d\n', msg, cn), nums, 'UniformOutput', false);
    txt   = [lines{:}];
    b     = de2bi(double(txt(:)), 7, 'left-msb')';                         % 每字符 7 bit，MSB 在前
    pb    = scr(b(:));  reset(scr);                                          % 逐帧复位加扰
    bitsAll((k-1)*truth.frameSize*2 + (1:2*truth.frameSize)) = [hdrBits(:); pb(:)];
end
truth.bitsAll = bitsAll;  truth.nFr = nFr;   % 诊断用：发端 bit 流（每列一帧需自行 reshape）
% QPSK Gray 映射（与接收链 gBits 判决表一致）：idx = 2·b1 + (b1 xor b2)，角度 = π/4 + idx·π/2
%   即 00→π/4，01→3π/4，11→5π/4(=e^{-j3π/4})，10→7π/4
b1  = bitsAll(1:2:end);  b2 = bitsAll(2:2:end);
idx  = 2*b1 + bitxor(b1, b2);
syms = exp(1j*(pi/4 + idx*pi/2));
txF  = comm.RaisedCosineTransmitFilter('Shape', shape, 'RolloffFactor', 0.5, ...
    'FilterSpanInSymbols', 10, 'OutputSamplesPerSymbol', sps);   % 内部按 sps 插值
x = txF(syms(:));
x = x(20*sps+1:end);                               % 掐掉滤波暂态（20 符号）
x = x * exp(1j*0.7);
x = x(1 : 2*floor(numel(x)/2));  N = numel(x);  n = (0:N-1).';
x = x .* exp(1j*2*pi*(-800)/Fs*n);                  % CFO −800 Hz
k = n;  k(k > N/2) = k(k > N/2) - N;                % fft 频率序：后半段是负频率
x = ifft(fft(x) .* exp(-1j*2*pi*k*(0.37*sps)/N));   % 分数延迟 0.37 符号
if isfinite(esn0Db)
    Es = mean(abs(x).^2) * sps;  N0 = Es / 10^(esn0Db/10);
    x = x + sqrt(N0/2)*(randn(N,1) + 1j*randn(N,1));
end
x = 0.3 * x / max(abs(x)) + 0.02*(1+0.5j);         % RTL 风格：峰值 ~0.3、带直流
x = x(round(0.5*Fs)+1 : min(end, round((0.5+durS)*Fs)));   % 取 durS 段（起点落在帧中间）
end
