function gen_cuinan_test_signal(cleanMode, impMask)
% gen_cuinan_test_signal —— 按崔楠版协议生成仿真测试 IQ（模拟 RTL 实收）
% 协议：300 kBaud、β=0.5 RRC、Barker13×2 头 + 30 条 '20161217 %03d\n'（加扰）
%       8 样本/符号（2.4 MHz，对齐 RTL ADCRate）、帧长 11024 样本（1378 符号×8）
% 损伤：CFO +3 kHz、定时偏移 0.375 符号、AWGN（SNR≈20 dB）、直流偏置
% 用法：gen_cuinan_test_signal                  % 全损伤 → cuinan_test.mat
%       gen_cuinan_test_signal(true)            % 零损伤 → cuinan_clean.mat
%       gen_cuinan_test_signal(false,'cfo')     % 单项：'cfo'/'timing'/'dc'/'noise'
% 输出：rtlsdr_data timeseries [Nfr×11024] 存 mat（-v7）

if nargin < 1, cleanMode = false; end
if nargin < 2, impMask = 'all'; end
rng(20261217);

%% 协议参数（与 sdruqpskreceiver_init 一致）
msg    = '20161217';
NMsg   = 30;
barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
Lb     = numel(barker);
mL     = length(msg) + 5;                    % 13 字符/条
nPay   = NMsg * mL * 7;                      % 2730 bit
frameBits = 2*Lb + nPay;                     % 2756 bit
frameSym  = frameBits / 2;                   % 1378 符号
sps   = 8;                                   % RTL ADC 域样本/符号（=4×模型 2 sps）
Rs = 0.3e6; FsADC = Rs * sps;                % 2.4 MHz
beta = 0.5; spanS = 10;
nFr  = 5;                                    % 5 帧，~18 ms 数据
N    = nFr * frameSym * sps;

%% 发端：比特 → 加扰 → QPSK → RRC
hdrBits = repelem((barker > 0).', 2, 1);     % Barker 重复 2 遍 = 26 bit（与模型一致）
% 逐帧生成（每帧 30 条，计数器跨帧连续模 1000，与考核发端一致）
allSym = [];
for fr = 0:nFr-1
    msgSet = zeros(NMsg * mL, 1);
    for k = 0:NMsg-1
        msgSet(k*mL + (1:mL)) = sprintf('%s %03d\n', msg, mod(fr*NMsg + k, 1000));
    end
    txB = de2bi(msgSet, 7, 'left-msb')';  txB = txB(:);   % 2730 bit
    scram = comm.Scrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], ...
                           'InitialConditions', [0 0 0 0]);
    payS = scram(txB);
    bits = [hdrBits; payS];                  % 2756 bit
    % 两 bit 组装成 0..3 符号索引（MSB 先：b0*2+b1，与模型 Bit to Integer 一致）
    sIdx = bits(1:2:end)*2 + bits(2:2:end);
    sym  = pskmod(sIdx, 4, pi/4, 'gray');    % 1378 符号（45/135/225/315° Gray）
    allSym = [allSym; sym]; %#ok<AGROW>
end
% RRC 成形 8 sps
rrcTx = comm.RaisedCosineTransmitFilter('Shape','Square root', ...
    'RolloffFactor', beta, 'FilterSpanInSymbols', spanS, ...
    'OutputSamplesPerSymbol', sps);
x = rrcTx(allSym);
x = x(1:N);
% 补齐到 N
if numel(x) < N, x(end+1:N) = 0; end
x = x / sqrt(mean(abs(x).^2));

%% 损伤：定时偏移 + CFO + 直流 + 噪声（按 impMask 单项或全部；cleanMode 全跳过）
if cleanMode
    outFile = 'cuinan_clean.mat';
    fprintf('生成零损伤测试信号\n');
    cfo = 0; snr = Inf;
else
    doC = any(strcmp(impMask, {'all','cfo'}));
    doT = any(strcmp(impMask, {'all','timing'}));
    doD = any(strcmp(impMask, {'all','dc'}));
    doN = any(strcmp(impMask, {'all','noise'}));
    if doT
        x = [zeros(round(0.375*sps), 1); x]; % 定时偏移 0.375 符号（3 样本）
        x = x(1:N);  if numel(x) < N, x(end+1:N) = 0; end
        x = x / sqrt(mean(abs(x).^2));
    end
    cfo = 3e3;                               % 3 kHz 频偏（< 6 kHz 粗补偿范围）
    if doC
        n1 = (0:N-1).';
        x = x .* exp(1j*2*pi*cfo/FsADC*n1);
    end
    if doD
        x = x + 0.05 + 0.03*1j;              % 直流偏置（RTL 本振泄漏模拟）
    end
    snr = 20;
    if doN
        x  = awgn(x, snr, 'measured');
    end
    if strcmp(impMask, 'all')
        outFile = 'cuinan_test.mat';
    else
        outFile = sprintf('cuinan_imp_%s.mat', impMask);
    end
end

% 电平缩放到 RTL 典型值（RMS ≈ 0.05，8 bit 有效位量级）
x = 0.05 * x / sqrt(mean(abs(x).^2));

%% 装帧 timeseries
Nfr = floor(numel(x) / (frameSym*sps));
use = Nfr * frameSym * sps;
d   = reshape(x(1:use), frameSym*sps, Nfr).';  % [Nfr × 11024]
dt  = frameSym*sps / FsADC;                    % 帧周期 0.0045933 s
ts  = timeseries(complex(d), (0:Nfr-1).' * dt);
ts.Name = 'rtlsdr_data';
save(outFile, 'ts', '-v7');
fprintf('已生成 %s：%d 帧 × %d 采样，Fs=%.4g Hz，帧符号数=%d\n', ...
    outFile, Nfr, size(d,2), size(d,2)/dt, frameSym);
if cleanMode
    fprintf('协议：300 kBaud，报文 %s，%d 条/帧，无损伤\n', msg, NMsg);
else
    fprintf('协议：300 kBaud，报文 %s，%d 条/帧，CFO=%+g Hz，SNR=%d dB\n', msg, NMsg, cfo, snr);
end
