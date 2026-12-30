function fig7_eye_8sps(matFile, outPng, secLimit, eyeTraces, eyeSpan)
% fig7_eye_8sps —— 高过采样眼图（匹配滤波不抽降 + 帧头对齐折叠）
% 用法：fig7_eye_8sps('exam_live_420MHz_g20_20261224_100935.mat', 'fig7_eye.png', 12, 300, 2)
% 要点：用原始 sps 画眼图（420 MHz 数据 2.4 MS/s ÷ 300 kBaud = 8 样本/符号）：
%       对原始数据跑"不抽降 RRC（8→8）"，每条轨迹每符号 8 个点，眼睛张开清晰；
%       2 样本/符号的抽降画法点太稀、眼睛糊成一片（原 fig7 的问题）。
%       折叠起点用最佳帧起始符号换算，并在 ±sps 内细扫（盲扫相位可能选错）。
if nargin < 3 || isempty(secLimit),  secLimit  = 12;  end
if nargin < 4 || isempty(eyeTraces), eyeTraces = 300; end
if nargin < 5 || isempty(eyeSpan),   eyeSpan   = 2;   end

S  = load(matFile);
Fs = S.FsADC;
x  = double(S.x16(1:min(end, round(secLimit*Fs)))) / 32767;  x = x(:);
P  = struct('Rsym', [], 'Message', '', 'NMsg', [], 'Verbose', true);   % 全自动
R  = qpsk_rx_process(x, Fs, P);
sps = round(Fs / R.Rsym);
fprintf('[eye] sps=%d，帧长 %d，最佳帧起始符号 %d\n', ...
    sps, R.frameSize, R.frames(R.bestFrameIdx).start);

xF = x(1:min(end, eyeTraces*eyeSpan*sps + 200 + sps + 8*2e4));
% 局部高精度 CFO（x^4 谱峰法）：QPSK 四次方后调制相位消去、剩 4×CFO 单音，
% 峰值频率/4 即 CFO，精度约 2 Hz。静态 cOffEst 是全段平均（差几百 Hz 就够让
% 600 符号的窗口内相位转一整圈把眼搅散），所以必须用窗口内局部估计。
zC   = xF.^4;
nfftC = 2^nextpow2(numel(zC));
ZC   = fftshift(fft(zC, nfftC));
[~, imC] = max(abs(ZC));
f4   = (imC - nfftC/2 - 1) * Fs / nfftC;
cOffLoc = f4 / 4;
fprintf('[eye] 局部 CFO（x^4 法）%+.1f Hz（cOffEst %+.1f Hz）\n', cOffLoc, R.cOffEst);
nF = (0:numel(xF)-1).';
xF = xF .* exp(-1j*2*pi*cOffLoc/Fs*nF);   % 精补偿后窗口内相位近似恒定，眼图才张开
rrcEye = comm.RaisedCosineReceiveFilter('RolloffFactor', 0.5, ...
    'FilterSpanInSymbols', 10, 'InputSamplesPerSymbol', sps, ...
    'DecimationFactor', 1);                       % 不抽降，保持 sps 样本/符号
yEye = rrcEye(xF);
yEye = yEye / max(abs(yEye));                     % 归一化幅度
delay = round(10/2 * sps);                        % 滤波器群延迟（span/2 符号）

startSym = R.frames(R.bestFrameIdx).start;
base = round(startSym * sps/2) - delay;           % 2sp→sps 域换算（R.yRrc 为 2 sps）
bestP = max(1, base);  bestOpen = -inf;
for p = max(1, base-sps) : min(base+sps, numel(yEye) - eyeSpan*sps*20)
    nT = floor((numel(yEye)-p) / (eyeSpan*sps));
    if nT < 20, continue; end
    trP = real(yEye(p+1 : p+nT*eyeSpan*sps));
    trP = reshape(trP, eyeSpan*sps, nT);
    cRow = round(sps/2) + 1;                      % 最佳采样时刻所在行
    zRows = [1, eyeSpan*sps];                     % 过零交叉行
    openness = mean(abs(trP(cRow,:))) / max(1e-9, ...
        max(mean(abs(trP(zRows(1),:))), mean(abs(trP(zRows(2),:)))));
    if openness > bestOpen, bestOpen = openness; bestP = p; end
end
fprintf('[eye] 基准 %d → 细扫选中 %d（张口/过零比 %.2f）\n', base, bestP, bestOpen);

nT = floor((numel(yEye)-bestP) / (eyeSpan*sps));
tr = real(yEye(bestP+1 : bestP+nT*eyeSpan*sps));
tr = reshape(tr, eyeSpan*sps, nT);                % 每列一条轨迹
tSym = (0:eyeSpan*sps-1)/sps - 0.5;               % 横轴：符号为单位，0=采样时刻

fig = figure('Visible','off','Position',[60 60 900 520]);
hold on;
for k = 1:min(eyeTraces, nT)
    plot(tSym, tr(:,k), 'Color', [0 0.35 0.8 0.10], 'LineWidth', 0.8);
end
xline(0, 'r--', 'LineWidth', 1.2);
xline(1, 'r--', 'LineWidth', 1.2);
grid on; box on;
xlabel('符号内时间（符号）'); ylabel('归一化 I 路幅度');
title(sprintf('匹配滤波后 I 路眼图：%d 轨迹 × %d 样本/符号', min(eyeTraces,nT), sps));
xlim([tSym(1) tSym(end)]);
print(fig, '-dpng', '-r110', outPng);
close(fig);
fprintf('[eye] 已存 %s\n', outPng);
end
