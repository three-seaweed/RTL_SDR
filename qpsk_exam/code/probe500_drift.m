% probe500_drift.m —— 500 MHz 提高难度信号诊断(频率扰动 + 帧间距直方图)
% A) 分段谱中心轨迹:量化频率扰动的幅度与周期
% B) 主链前段(去直流→RRC→定时→载波→帧同步)dump 相关峰/头校验/峰间距直方图
% 用法:probe500_drift('exam_live_500MHz_g20_20261224_103031.mat')
function probe500_drift(matFile)
if nargin < 1, matFile = 'data\exam_live_500MHz_g20_20261224_103031.mat'; end % 默认=data\ 下的提升信号录制
S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16) / 32767;  x = x(:);
fprintf('=== probe500_drift：%s  %d 样本 (%.1f s) Fs=%.4g ===\n', ...
    matFile, numel(x), numel(x)/Fs, Fs);

%% ---------- A. 分段谱中心轨迹 ----------
nSeg = 30;                            % 每段 2 s
Lseg  = floor(numel(x)/nSeg);
cTrk  = nan(nSeg,1);  bwTrk = nan(nSeg,1);
nfftS = 8192;
for k = 1:nSeg
    seg = x((k-1)*Lseg + (1:Lseg));
    seg = seg - mean(seg);
    [pxx, f] = pwelch(seg, hann(nfftS), nfftS/2, nfftS, Fs, 'centered');
    pdb = 10*log10(pxx + eps);
    pdbS = movmean(pdb, max(9, round(30e3/(Fs/nfftS))));
    edgeN = round(numel(f)/6);
    fl = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
    inB = pdbS > fl + 6;
    [~, im] = max(pdbS);
    iL = im; while iL > 1              && inB(iL-1), iL = iL - 1; end
    iR = im; while iR < numel(inB)     && inB(iR+1), iR = iR + 1; end
    cTrk(k)  = (f(iL) + f(iR)) / 2;
    bwTrk(k) = f(iR) - f(iL);
end
tSeg = ((1:nSeg) - 0.5) * Lseg / Fs;
fprintf('\n[A] 分段谱中心轨迹（每段 %.1f s）：\n', Lseg/Fs);
for k = 1:nSeg
    fprintf('  t=%5.1f s  中心 %+8.1f Hz  占用 %6.1f kHz\n', ...
        tSeg(k), cTrk(k), bwTrk(k)/1e3);
end
fprintf('[A] 中心：均值 %+.1f Hz，极差 %.1f Hz（min %.1f / max %.1f），std %.1f Hz\n', ...
    mean(cTrk), range(cTrk), min(cTrk), max(cTrk), std(cTrk));

%% ---------- B. 主链前段 + 帧同步 dump ----------
Rsym = 0.5e6;  spIn = round(Fs/Rsym);  Beta = 0.5;
y = x - mean(x);  y = y / sqrt(mean(abs(y).^2));
% 全局谱中心（静态粗补偿）
nfft = 16384;
[pxx, f] = pwelch(y, hann(nfft), nfft/2, nfft, Fs, 'centered');
pdb = 10*log10(pxx + eps);
pdbS = movmean(pdb, max(9, round(30e3/(Fs/nfft))));
edgeN = round(numel(f)/6);
fl = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
inB = pdbS > fl + 6;
[~, im] = max(pdbS);
iL = im; while iL > 1          && inB(iL-1), iL = iL - 1; end
iR = im; while iR < numel(inB) && inB(iR+1), iR = iR + 1; end
cOff = (f(iL)+f(iR))/2;
fprintf('\n[B] 全局谱中心 %+.1f Hz，占用 %.1f kHz → Rsym 推定 %g kBaud（sps=%d）\n', ...
    cOff, f(iR)-f(iL), Fs/spIn/1e3, spIn);

rrcObj = comm.RaisedCosineReceiveFilter('RolloffFactor', Beta, ...
    'FilterSpanInSymbols', 10, 'InputSamplesPerSymbol', spIn, ...
    'DecimationFactor', spIn/2);
yRrc = rrcObj(y);  yRrc = yRrc / sqrt(mean(abs(yRrc).^2));
n1 = (0:numel(yRrc)-1).';
yRrc = yRrc .* exp(-1j*2*pi*cOff/(Fs/2)*n1);
symSync = comm.SymbolSynchronizer('SamplesPerSymbol', 2, ...
    'DampingFactor', 1, 'NormalizedLoopBandwidth', 0.01);
try symSync.Modulation = 'PSK'; catch, end
try symSync.DetectorGain = 2.7*2*1*(1/sqrt(2))^2*2; catch, end
ySym = symSync(yRrc);
carrSync = comm.CarrierSynchronizer('Modulation', 'QPSK', ...
    'DampingFactor', 1, 'NormalizedLoopBandwidth', 0.01, 'SamplesPerSymbol', 1);
yCarr = carrSync(ySym);
fprintf('[B] 链路跑完：符号 %d 个（%.1f s）\n', numel(yCarr), numel(yCarr)/Rsym);

% Barker 相关 + 头校验（两个旋转候选，与 qpsk_rx_process 相同）
barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];  Lb = 13;
rotTab = [0, pi];
for rc = 1:2
    theta = -3*pi/4 + rotTab(rc);
    ref = barker(:) .* exp(1j*theta);
    ca  = abs(conv(yCarr, conj(ref(end:-1:1))));
    thr = 0.45 * max(ca);
    locMax = ca > [0; ca(1:end-1)] & ca >= [ca(2:end); 0];
    cand = find(locMax & ca > thr);
    pkPos = [];
    for ii = 1:numel(cand)
        if isempty(pkPos) || cand(ii) - pkPos(end) >= 200
            pkPos(end+1) = cand(ii); %#ok<AGROW>
        end
    end
    passPk = [];
    for ip = 1:numel(pkPos)
        m0 = pkPos(ip) - Lb + 1;
        if m0 < 1, continue; end
        fr = yCarr(m0 : min(m0+Lb+6, end));
        if numel(fr) < Lb, continue; end
        phi = angle(sum(fr(1:Lb) .* conj(ref)));
        ch  = sign(real((fr(1:Lb).*exp(-1j*phi)) .* exp(-1j*theta)));
        if sum(ch ~= barker(:)) == 0
            passPk(end+1) = pkPos(ip); %#ok<AGROW>
        end
    end
    fprintf('[B] 旋转 %.2f rad：候选峰 %d，头校验通过 %d\n', ...
        rotTab(rc), numel(pkPos), numel(passPk));
    if rc == 1, passPk1 = passPk; pkPos1 = pkPos; end
end
dP = diff(passPk1);
fprintf('[B] 通过峰间距直方图（原始，未量化）：\n');
[uv, ~, ic] = unique(dP);
cnts = accumarray(ic, 1);
[~, od] = sort(cnts, 'descend');
for ii = 1:min(8, numel(od))
    fprintf('   间距 %5d 符号 × %d 次   （/13 头 → 载荷符号 %d；×7/2 → bit/字符估算 %d 条 13 字符）\n', ...
        uv(od(ii)), cnts(od(ii)), uv(od(ii))-13, round(2*(uv(od(ii))-13)/91));
end
% 若真帧长 1378（8 字符口令 30 条）：1378 = 13 + 30×45.5×? —— 30×91/2=1365+13=1378 ✓
n1378 = sum(abs(dP - 1378) <= 3);  n468 = sum(abs(dP - 468) <= 3);
fprintf('[B] 峰间距核对：|d−1378|≤3 出现 %d 次；|d−468|≤3 出现 %d 次；2×1378=2756±3 出现 %d 次\n', ...
    n1378, n468, sum(abs(dP - 2756) <= 3));

%% ---------- C. 谱中心轨迹图 ----------
fig = figure('Visible','off','Position',[60 60 900 420]);
subplot(2,1,1);
plot(tSeg, cTrk, 'o-', 'LineWidth', 1.3); grid on;
xlabel('时间 (s)'); ylabel('谱中心偏移 (Hz)');
title(sprintf('500 MHz 信号分段谱中心：均值 %+.0f Hz，极差 %.0f Hz，std %.1f Hz', ...
    mean(cTrk), range(cTrk), std(cTrk)));
subplot(2,1,2);
plot(tSeg, bwTrk/1e3, 's-', 'LineWidth', 1.3); grid on;
xlabel('时间 (s)'); ylabel('占用带宽 (kHz)');
title('分段占用带宽轨迹');
print(fig, '-dpng', '-r110', 'probe500_drift.png');
close(fig);
fprintf('[C] 轨迹图已存 probe500_drift.png\n');
disp('=== probe500_drift done ===');
end
