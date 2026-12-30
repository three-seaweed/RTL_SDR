function R = qpsk_rx_process(x, Fs, P)
% QPSK_RX_PROCESS  QPSK 接收机核心处理函数（考核版协议）
%
%   R = qpsk_rx_process(x, Fs, P)
%
% 输入：
%   x  —— 复基带列向量（RTL-SDR 采集或回放数据，任意总长）
%   Fs —— 采样率 [Hz]（需满足 Fs/Rsym 为整数，如 2.4e6/200e3=12、2.4e6/300e3=8、2.0e6/500e3=4）
%   P  —— 参数结构体（缺省字段自动补全；P.Rsym 留空 = 由占用带宽自动推定；
%         P.NMsg 留空 = 由相关峰间距自动定标帧长）
%
% 输出 R：
%   .cOffEst 频谱法粗测信号中心偏移 Hz（粗载波频偏）
%   .RsEstBw/.RsLine/.RsLineDb  符号率：谱宽粗估 / 包络谱线精测 / 谱线显著度 dB
%   .bw3/.bw6/.bw3Ratio/.bw6Ratio/.rolloffDb  3dB/6dB 带宽、与符号率之比、滚降沿电平 dB
%   .pulse/.pulseTag  发端成形判别（RC / RRC）；.bw3Idx/.bw3Ref  3dB 交点索引与电平（画图用）
%   .spec    功率谱（.f .pdb .pdbS(30k平滑) .pdbS2(5k平滑) .floorDb .iL .iR .imax .occBW .center）
%   .xRaw/.yRrc/.ySym/.yCarr  各节点信号
%   .corrAbs/.peaks   前导相关峰
%   .frameSize/.NMsg   帧符号数（自动定标结果）/ 每帧报文数
%   .frames  每帧结果（.start .hdrErr .cnt .text .ber .berMask）
%   .berBest/.bestFrameIdx
%
% 接收链（与官方 sdruqpskrx_R2017b 模型一致）：
%   去直流 → 功率归一 → RRC 匹配滤波(8sp→2sp) → 粗频偏补偿(频谱法)
%   → 定时恢复 → 载波恢复 → Barker 前导相关帧同步
%   → 相位模糊校正 → QPSK 硬判决 → 解扰 → ASCII 解码 → BER
%
% 协议要点（实测校准）：
%   帧头 = Barker13 重复 2 遍共 26 bit（13 个 QPSK 符号，符号=chip×e^{-j3π/4}）
%   载荷 = NMsg 条 "msg %0*d\n"（7bit ASCII、编号位数自动推断、逐帧复位加扰 [1 1 1 0 1]）
%   发端报文计数器跨帧连续递增（模 1000），帧长由相关峰间距自校准

%% ---------- 参数默认值 ----------
if ~isfield(P, 'Rsym'),    P.Rsym = [];          end   % [] = 由占用带宽自动推定
if ~isfield(P, 'Beta'),    P.Beta = 0.5;         end
if ~isfield(P, 'Span'),    P.Span = 10;          end
if ~isfield(P, 'Message'), P.Message = '';      end   % '' = 自动推断口令
if ~isfield(P, 'NMsg'),    P.NMsg = [];          end   % [] = 自动定标
if ~isfield(P, 'Bn'),      P.Bn = 0.01;         end
if ~isfield(P, 'DriftThr'), P.DriftThr = 500;   end   % 频率扰动检测阈值 [Hz]
if ~isfield(P, 'Verbose'), P.Verbose = true;     end

barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
Lb     = numel(barker);                       % 13（26 bit 头 = 13 符号）
% 报文头口令可留空（自动推断模式）：从解码文本反推口令/行长/条数

if P.Verbose
    if isempty(P.Rsym), rsStr = 'auto'; else, rsStr = sprintf('%g', P.Rsym); end
    fprintf('[process] Fs=%.4g Hz  Rsym=%s Baud  输入 %d 样本\n', Fs, rsStr, numel(x));
end

%% ---------- 1. 预处理：去直流 + 功率归一 ----------
x = x(:) - mean(x);
x = x / sqrt(mean(abs(x).^2));

%% ---------- 2. 粗频偏估计 ----------
nfft = min(16384, 2^nextpow2(numel(x)));
[pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
pdb  = 10*log10(pxx + eps);
pdbS  = movmean(pdb, max(9,  round(30e3/(Fs/nfft))));   % 30 kHz 平滑（带宽/中心）
pdbS2 = movmean(pdb, max(5,  round(5e3 /(Fs/nfft))));   % 5 kHz 平滑（3dB 带宽）
edgeN  = round(numel(f)/6);
floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
inBand  = pdbS > floorDb + 6;
[~, imax] = max(pdbS);
iL = imax; while iL > 1             && inBand(iL-1), iL = iL - 1; end
iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
cOffEst = (f(iL) + f(iR)) / 2;
R.cOffEst = cOffEst;
R.spec = struct('f', f, 'pdb', pdb, 'pdbS', pdbS, 'pdbS2', pdbS2, ...
    'floorDb', floorDb, 'iL', iL, 'iR', iR, 'imax', imax, ...
    'occBW', f(iR)-f(iL), 'center', cOffEst);
if P.Verbose
    fprintf('[process] 粗频偏(谱中心) ≈ %+.2f kHz   占用带宽 ≈ %.1f kHz\n', ...
        cOffEst/1e3, (f(iR)-f(iL))/1e3);
end

%% ---------- 2.5 符号率推定（谱宽粗估 → 包络谱线精测 → 最近偶数 sps） ----------
if isempty(P.Rsym)
    RsEst = R.spec.occBW / (1 + P.Beta);              % 谱宽法粗估（实录偏宽 0~7%，sps 大时可能舍入到错档）
    [RsLine, lineDb] = localSymRateLine(x, Fs, RsEst); % |x|² 谱线法精测（RRC 成形有谱线；RC 无 → 退回粗估）
    sps   = 2*round(Fs / (2*RsLine));                 % 收端 RRC 解抽要求偶数 sps
    assert(sps >= 2 && sps <= 64, ...
        'qpsk_rx_process: 自动推定异常——占用 %.1f kHz @Fs=%.4g', R.spec.occBW/1e3, Fs);
    P.Rsym = Fs / sps;
    R.RsEstBw = RsEst;  R.RsLine = RsLine;  R.RsLineDb = lineDb;
    if P.Verbose
        if lineDb >= 6
            fprintf('[process] 符号率推定：谱宽粗估 %.1f kBaud → 包络谱线 %.3f kHz（高出 %.0f dB）→ 判定 %g kBaud（sps=%d）\n', ...
                RsEst/1e3, RsLine/1e3, lineDb, P.Rsym/1e3, sps);
        else
            fprintf('[process] 符号率推定：谱宽粗估 %.1f kBaud，无显著包络谱线（RC 成形）→ 判定 %g kBaud（sps=%d）\n', ...
                RsEst/1e3, P.Rsym/1e3, sps);
        end
    end
end
spIn = round(Fs / P.Rsym);
assert(abs(Fs/P.Rsym - spIn) < 1e-9, 'Fs/Rsym 必须为整数');
assert(mod(spIn, 2) == 0, 'Fs/Rsym 须为偶数（RRC 匹配滤波 sps→sps/2 解抽），当前 sps=%d', spIn);
R.Rsym = P.Rsym;  R.sps = spIn;

%% ---------- 2.7 频谱形状 → 带宽测量 + 发端成形判别 ----------
% 发端 RC 成形：功率谱 ∝ RC²(f)，B3dB≈0.86·Rsym、B6dB≈1.0·Rsym、|f|=0.6·Rsym 处 ≈ −14 dB；
% 发端 RRC 成形：功率谱 ∝ RC(f)， B3dB≈1.0·Rsym、 B6dB≈1.17·Rsym、|f|=0.6·Rsym 处 ≈ −7 dB（β=0.5）。
% 带宽比对两种成形区分度小（实录信道展宽后 RC 的 B6dB 也会到 1.08），主判据用滚降沿电平rolloffDb。
% 参考电平取平顶区（|f|<0.2·Rsym）的中位数；过零点从占用带边缘向内搜（避开去直流留下的中心凹陷）
sp    = R.spec;
flat  = abs(sp.f - sp.center) < 0.2*P.Rsym;
refDb = median(sp.pdbS2(flat));
[fL3, fR3] = localCrossWidth(sp.f, sp.pdbS2, sp.iL, sp.iR, refDb - 3);
[fL6, fR6] = localCrossWidth(sp.f, sp.pdbS2, sp.iL, sp.iR, refDb - 6);
R.bw3 = fR3 - fL3;   R.bw6 = fR6 - fL6;
R.bw3Ratio = R.bw3 / P.Rsym;   R.bw6Ratio = R.bw6 / P.Rsym;
R.bw3Ref = refDb - 3;   R.bw3Idx = [find(sp.f >= fL3, 1), find(sp.f >= fR3, 1) - 1];
roll = abs(abs(sp.f - sp.center) - 0.6*P.Rsym) < 0.05*P.Rsym;
R.rolloffDb = mean(sp.pdbS2(roll)) - refDb;
if R.rolloffDb > -10
    R.pulse = '根升余弦 RRC';  R.pulseTag = 'RRC';
else
    R.pulse = '升余弦 RC';     R.pulseTag = 'RC';
end
if P.Verbose
    fprintf('[process] 3dB 带宽 %.1f kHz（÷符号率 %.2f），6dB 带宽 %.1f kHz（÷符号率 %.2f），滚降沿 0.6·Rsym 处 %.1f dB → 发端成形判为 %s（判据 RRC≈−7 dB，RC≈−14 dB，阈值 −10）\n', ...
        R.bw3/1e3, R.bw3Ratio, R.bw6/1e3, R.bw6Ratio, R.rolloffDb, R.pulse);
end

%% ---------- 2.6 频率扰动检测（分段谱中心轨迹） ----------
% 每段独立测谱中心得轨迹；极差超阈值 → 第 4 步改用分段补偿（对付频率扰动）。
% 稳定信号轨迹波动仅百 Hz 量级，不会误触发。
nSeg = 30;
Lseg = floor(numel(x)/nSeg);
if Lseg < round(1.9*Fs)                % 每段约 2 s：短段谱估计噪声大，会误报扰动
    nSeg = max(1, floor(numel(x)/round(2*Fs)));
    Lseg = floor(numel(x)/nSeg);
end
cTrk = nan(nSeg,1);
nfftS = min(8192, 2^nextpow2(Lseg));
for k = 1:nSeg
    seg = x((k-1)*Lseg + (1:Lseg));  seg = seg - mean(seg);
    [pxx2, f2] = pwelch(seg, hann(nfftS), nfftS/2, nfftS, Fs, 'centered');
    pdb2  = 10*log10(pxx2 + eps);
    pdb2S = movmean(pdb2, max(9, round(30e3/(Fs/nfftS))));
    edgeN2 = round(numel(f2)/6);
    fl2  = median([pdb2S(1:edgeN2); pdb2S(end-edgeN2+1:end)]);
    inB2 = pdb2S > fl2 + 6;
    [~, im2] = max(pdb2S);
    iL2 = im2; while iL2 > 1           && inB2(iL2-1), iL2 = iL2 - 1; end
    iR2 = im2; while iR2 < numel(inB2) && inB2(iR2+1), iR2 = iR2 + 1; end
    cTrk(k) = (f2(iL2) + f2(iR2)) / 2;
end
R.cfoTrack = cTrk;
R.cfoDrift = max(cTrk) - min(cTrk);
useSegCfo = R.cfoDrift > P.DriftThr;
if P.Verbose
    if useSegCfo, cfoMode = '分段补偿'; else, cfoMode = '静态补偿'; end
    fprintf('[process] 分段谱中心：均值 %+.0f Hz，极差 %.0f Hz（扰动阈值 %g Hz → %s）\n', ...
        mean(cTrk,'omitnan'), R.cfoDrift, P.DriftThr, cfoMode);
end

%% ---------- 3. RRC 匹配滤波（spIn 样本/符号 → 2 样本/符号） ----------
rrcObj = comm.RaisedCosineReceiveFilter( ...
    'RolloffFactor', P.Beta, 'FilterSpanInSymbols', P.Span, ...
    'InputSamplesPerSymbol', spIn, 'DecimationFactor', spIn/2);
yRrc = rrcObj(x);
yRrc = yRrc / sqrt(mean(abs(yRrc).^2));

%% ---------- 4. 粗频偏补偿（x⁴ 谱线精化 → 静态单值 / 频率扰动时分段相位连续补偿） ----------
% 谱中心法只准到几百 Hz，载波环（Bn=0.01）要花 1~2 s 才牵引住；QPSK 的 x⁴ 消去调制、剩 4·CFO
% 单音，谱峰/4 即 CFO（精度 < 1 Hz），显著度不够（< 6 dB）时退回谱中心值。
if useSegCfo
    % 分段补偿：每段按各自谱中心旋转，相位跨段连续（消频偏不重置相位），
    % 段边界无相位跳变，载波环平滑过渡。相位累加器保持不取模（double 精度足够）。
    smp = unique(round((0:nSeg) * Lseg * 2 / spIn));
    smp(smp < 1) = [];
    smp(end) = min(max(smp(end),1), numel(yRrc)+1);
    phAcc = 0;
    Fs2   = Fs/2;
    for k = 1:numel(smp)-1
        idx = smp(k) : smp(k+1)-1;
        tk  = (0:numel(idx)-1).' / Fs2;            % 段内时间 [s]
        yRrc(idx) = yRrc(idx) .* exp(-1j*(phAcc + 2*pi*cTrk(min(k,numel(cTrk)))*tk));
        phAcc = phAcc + 2*pi*cTrk(min(k,numel(cTrk)))*(numel(idx)/Fs2);
    end
else
    [cOff4, snr4] = localCfo4(x, Fs, cOffEst, 10e3);
    R.cOff4 = cOff4;  R.cOff4Db = snr4;
    if snr4 >= 6, cUse = cOff4; else, cUse = cOffEst; end
    if P.Verbose
        fprintf('[process] 粗频偏精化（x⁴ 谱线）：%.4g → %.2f Hz（谱线显著度 %.0f dB）%s\n', ...
            cOffEst, cOff4, snr4, tern(snr4 >= 6, '', '，不可信，沿用谱中心值'));
    end
    n1 = (0:numel(yRrc)-1).';
    yRrc = yRrc .* exp(-1j*2*pi*cUse/(Fs/2)*n1);
end
R.xRaw = x;  R.yRrc = yRrc;

%% ---------- 5. 定时恢复（Gardner 符号同步） ----------
symSync = comm.SymbolSynchronizer('SamplesPerSymbol', 2, ...
    'DampingFactor', 1, 'NormalizedLoopBandwidth', P.Bn);
try symSync.Modulation = 'PSK'; catch, end
K = 1; A = 1/sqrt(2);
try symSync.DetectorGain = 2.7*2*K*A^2 + 2.7*2*K*A^2; catch, end
ySym = symSync(yRrc);
R.ySym = ySym;

%% ---------- 6. 载波恢复（QPSK 判决引导锁相环） ----------
% 锁到哪个 π/2 旋转是随机的，四相模糊由第 8 步前导相位估计消除
carrSync = comm.CarrierSynchronizer('Modulation', 'QPSK', ...
    'DampingFactor', 1, 'NormalizedLoopBandwidth', P.Bn, 'SamplesPerSymbol', 1);
yCarr = carrSync(ySym);
R.yCarr = yCarr;

%% ---------- 7. 帧同步：头校验优先 + 帧长定标 ----------
% 前导符号约定：chip × e^{-j3π/4}；π 模糊（双极性前导自辨不了）用两个候选旋转试解
% 定标思路：先对所有相关峰做 Barker 头校验，只用"校验通过"的峰算间距——
% 相关旁瓣虽然也按帧周期等间隔重复（会骗过周期投票），但旁瓣处 13 个符号
% 解不出完整 Barker 码，头校验天然把它们筛掉。
rotCand = [0, pi];
candR = struct('ok', false, 'nPass', 0);
for rc = 1:numel(rotCand)
    theta = -3*pi/4 + rotCand(rc);
    ref   = barker(:) .* exp(1j*theta);
    ca    = abs(conv(yCarr, conj(ref(end:-1:1))));   % 帧首 m 的峰在 m+Lb-1
    thr   = 0.45 * max(ca);
    locMax = ca > [0; ca(1:end-1)] & ca >= [ca(2:end); 0];
    cand = find(locMax & ca > thr);
    % 对每个候选峰做头校验（旋转到对角线后 13 符号应解出 Barker 码）
    passPk = [];  passCa = [];  hdrErrAll = nan(numel(cand),1);
    for ip = 1:numel(cand)
        m0 = cand(ip) - Lb + 1;
        if m0 < 1, hdrErrAll(ip) = inf; continue; end
        fr = yCarr(m0 : min(m0+Lb+6, end));
        if numel(fr) < Lb, hdrErrAll(ip) = inf; continue; end
        phiHat  = angle(sum(fr(1:Lb) .* conj(ref)));
        chipHat = sign(real( (fr(1:Lb).*exp(-1j*phiHat)) .* exp(-1j*theta) ));
        hdrErrAll(ip) = sum(chipHat ~= barker(:));
        if hdrErrAll(ip) == 0
            passPk(end+1) = cand(ip);  passCa(end+1) = ca(cand(ip)); %#ok<AGROW>
        end
    end
    % 200 符号半径内只留最强的峰（真帧峰 ≈ 13·|y|，假峰明显更低）。半径须小于帧长。
    % 不能"先进先留"：载荷假峰若排在真峰前 200 符号内会把真峰挤掉（合成信号实测真帧只剩 8%）。
    % 峰高过滤（去重前）：真帧峰同为 ≈13·|y|，载荷假峰明显更低；低于"强峰中位数"70% 的通过峰丢弃
    if ~isempty(passCa)
        hRef  = median(passCa(passCa >= median(passCa)));
        keepA = passCa >= 0.7*hRef;
        passPk = passPk(keepA);  passCa = passCa(keepA);
    end
    passPk = localNms(passPk, passCa, 200);
    if candR.nPass < numel(passPk)
        candR = struct('ok', true, 'nPass', numel(passPk), 'rot', rotCand(rc), ...
            'ca', ca, 'pkPos', cand, 'passPk', passPk, 'hdrErrAll', hdrErrAll);
    end
end
if ~candR.ok || isempty(candR.passPk)
    warning('qpsk_rx_process: 未找到通过 Barker 头校验的帧');
    R.frames = [];  R.berBest = NaN;  R.variant = '失败';
    R.frameSize = NaN; R.NMsg = NaN; R.peaks = []; R.corrAbs = [];
    return;
end
% ---- 帧长定标（明文无关）+ 口令/行结构自动推断 ----
% 打分不依赖口令：按候选帧长切片解码，"可打印字符比例 × 行结构一致性"最高者胜。
% 正确帧长 → 整帧等长行、\n 间隔恒定；错误帧长 → 前段对后段乱、间隔漂移。
% 选定帧长后从首行文本反推口令（空格前段）与行长（首个 \n 位置），再推条数。
gBits = [0 0; 0 1; 1 1; 1 0];                    % π/4-Gray QPSK 判决表
theta0 = -3*pi/4 + candR.rot;
ref0   = barker(:) .* exp(1j*theta0);
descramC = comm.Descrambler('CalculationBase', 2, ...
    'Polynomial', [1 1 1 0 1], 'InitialConditions', [0 0 0 0]);

if isempty(P.NMsg)
    dP = diff(candR.passPk);
    dP = dP(dP > 200);                               % 间距下限同步放宽（原 800 按旧帧长 1378 设，帧组数变小会误杀）
    dPr = round(dP/10)*10;
    [uc, ~, ic] = unique(dPr);
    cnts = accumarray(ic, 1);
    [~, od] = sort(cnts, 'descend');
    nC = min(6, numel(od));
    cands = uc(od(1:nC));                            % 前 6 常见间距（不依赖口令）
    candW = cnts(od(1:nC)).' / max(cnts);            % 频次权重：假间距（失锁段碎峰）自动被压
    bestScore = -inf;  bestQ = -inf;  bestL = NaN;
    candInfo = nan(0, 3);                           % 诊断：候选 L / 频次权重 / 质量分
    for ii = 1:nC
        L = cands(ii);
        nPayL = 2*(L - Lb);
        if nPayL < 200, continue; end             % 载荷至少 ~28 字符才够判结构
        sc = [];
        idxS = unique(round(linspace(1, numel(candR.passPk), 8)));  % 散布采样（避开链路收敛期）
        for ip = idxS(1:min(5, numel(idxS)))
            m0 = candR.passPk(ip) - Lb + 1;
            if m0 < 1 || m0 + L - 1 > numel(yCarr), continue; end
            txt = localDecodeFrame(yCarr, m0, L, Lb, ref0, gBits, descramC);
            printable = mean(isstrprop(txt, 'print'));
            nlP = find(txt == sprintf('\n'));
            if numel(nlP) >= 3
                gaps = diff(nlP);
                cv = std(gaps) / max(1, mean(gaps));
            else
                cv = 1;
            end
            sc(end+1) = printable * (1 - min(1, cv)); %#ok<AGROW>
        end
        if isempty(sc), continue; end
        q = max(sc);                                % 存在性判据：候选在任一锁定段能解出规整文本即可
        w = q * candW(ii);                           % 总分 = 质量存在性 × 频次权重（真伪由直方图频次裁决）
        candInfo(end+1, :) = [L, candW(ii), q]; %#ok<AGROW>
        if w > bestScore, bestScore = w; bestQ = q; bestL = L; end
    end
    if P.Verbose && ~isempty(candInfo)
        fprintf('[process] 帧长候选（L / 频次权重 / 文本规整度）：');
        fprintf('  %d(%.2f/%.2f)', candInfo.');
        fprintf('\n');
    end
    if isnan(bestL) || bestQ < 0.5
        error('qpsk_rx_process: 帧长定标失败（最高质量分 %.2f）——同步未建立或协议不同', ...
            bestQ);
    end
    frameSize = bestL;
    nPay = 2*(frameSize - Lb);

    % ---- 口令/行长/条数推断：多帧×多行投票 ----
    % 每帧首行（载荷前 4 bit）受解扰初相影响（自同步扰码仅前 4 bit 依赖初相），
    % 首行不可靠：口令从每帧第 2..N-1 行投票（末行可能被帧界截断，跳过）。
    lineC = {};  firstL = {};
    for ip = idxS(1:min(8, numel(idxS)))
        m0 = candR.passPk(ip) - Lb + 1;
        if m0 < 1 || m0 + frameSize - 1 > numel(yCarr), continue; end
        tx = localDecodeFrame(yCarr, m0, frameSize, Lb, ref0, gBits, descramC);
        nlP = find(tx == sprintf('\n'));
        if numel(nlP) < 3, continue; end
        firstL{end+1} = tx(1:nlP(1)-1);             % 首行留作初相试解
        for ll = 2:numel(nlP)-1
            lineC{end+1} = tx(nlP(ll-1)+1 : nlP(ll)-1); %#ok<AGROW>
        end
    end
    assert(~isempty(lineC), 'qpsk_rx_process: 解码文本无换行，行结构推断失败');
    msgV = cell(size(lineC));  dgV = zeros(size(lineC));
    for ii = 1:numel(lineC)
        lx = lineC{ii};
        se = find(lx == ' ', 1, 'last');            % 口令可含空格：按最后一个空格分离口令与编号
        if isempty(se) || se >= numel(lx), msgV{ii} = ''; continue; end
        msgV{ii} = lx(1:se-1);
        dgV(ii) = numel(lx) - se;
    end
    okV = find(~cellfun(@isempty, msgV) & cellfun(@numel, msgV) >= 3);
    assert(~isempty(okV), 'qpsk_rx_process: 解码行无空格分隔，行结构推断失败');
    [uqM, ~, icM] = unique(msgV(okV));
    cntM = accumarray(icM, 1);
    [~, imM] = max(cntM);
    detMsg = uqM{imM};                              % 口令 = 多帧多行投票众数
    % 行长/编号位数只从"获胜口令的行"取众数——假帧乱码行不会等于口令，天然被排除。
    % （原来用最后一个采样帧的 \n 间距众数，采样到假帧就会把 21 推成 42 字符/条）
    winL  = okV(icM == imM);
    digitW = mode(dgV(winL));                        % 编号位数（%03d→3 / %04d→4）
    mL     = 1 + mode(cellfun(@numel, lineC(winL))); % 每条字符数（含换行）
    assert(mL == numel(detMsg) + digitW + 2, ...
        'qpsk_rx_process: 行长推断异常（%d ≠ 口令 %d + 空格 + 编号 %d + 换行）', mL, numel(detMsg), digitW);
    bitsPerMsg = mL * 7;
    % 帧长细化：定标候选有间距量化偏差（±几符号），按"载荷整除条数"微扫锁定
    NMsg = round(nPay / bitsPerMsg);
    if abs(NMsg - nPay/bitsPerMsg) > 1e-9           % 载荷 bit 必须被每条 bit 精确整除（协议结构不变式）
        fixed = false;
        for dL = -10:10
            L2 = bestL + dL;
            if L2 <= Lb, continue; end
            nPay2 = 2*(L2 - Lb);
            NMsg2 = nPay2 / bitsPerMsg;
            if NMsg2 >= 1 && abs(NMsg2 - round(NMsg2)) < 1e-9   % 精确整除（宽松的 0.02 曾在 2953 真值旁错锁 2952）
                bestL = L2; frameSize = L2; nPay = nPay2; NMsg = round(NMsg2);
                fixed = true; break;
            end
        end
        assert(fixed, ...
            'qpsk_rx_process: 帧长细化失败（%d±10 符号内无整除解，载荷 %d bit ÷ 每条 %d bit）', ...
            bestL, nPay, bitsPerMsg);
    end
    R.detectedMsg = detMsg;
    R.detectedML  = mL;
    R.digitW      = digitW;
    % ---- 解扰初相搜索（自同步扰码仅载荷前 4 bit 受初相影响 = 首行第一字符）----
    % 16 种初相中选"首行第一字符 == 口令第一字符"票数最高者；初相全零时天然跳过
    icBest = [0 0 0 0];  bestAgree = -1;
    for icTry = 0:15
        icB = double(de2bi(icTry, 4, 'left-msb'));
        agree = 0;
        for ip = idxS(1:min(3, numel(idxS)))
            m0 = candR.passPk(ip) - Lb + 1;
            if m0 < 1 || m0 + frameSize - 1 > numel(yCarr), continue; end
            tx = localDecodeFrame(yCarr, m0, frameSize, Lb, ref0, gBits, descramC, icB);
            if ~isempty(tx) && tx(1) == detMsg(1)
                agree = agree + 1;
            end
        end
        if agree > bestAgree, bestAgree = agree; icBest = icB; end
    end
    R.icBest = icBest;
    if P.Verbose
        fprintf('[process] 解扰初相搜索：[%d %d %d %d]（首行首字符与口令一致 %d/3 帧）\n', ...
            icBest, bestAgree);
    end
    if isempty(P.Message)
        P.Message = detMsg;                        % 自动模式：采用推断口令
    elseif ~strcmp(P.Message, detMsg)
        fprintf('[process] 警告：给定口令 ''%s'' 与实发口令 ''%s'' 不符，按实发计算 BER\n', ...
            P.Message, detMsg);
        P.Message = detMsg;
    end
    if P.Verbose
        fprintf(['[process] 帧长定标（明文无关裁决）：%d 符号（得分 %.2f）；' ...
            '推断口令 ''%s''，%d 字符/条（编号 %d 位），%d 条/帧\n'], ...
            frameSize, bestScore, detMsg, mL, digitW, NMsg);
    end
else
    assert(~isempty(P.Message), '手动指定 NMsg 时必须给定口令 P.Message');
    mL = length(P.Message) + 5;
    bitsPerMsg = mL * 7;
    NMsg = P.NMsg;
    frameSize = Lb + NMsg * (bitsPerMsg/2);
    detMsg = P.Message;
    digitW = 3;                                     % 手动口令按 " %03d\n" 尾部约定
    icBest = [0 0 0 0];
    R.detectedMsg = detMsg;  R.detectedML = mL;  R.digitW = digitW;  R.icBest = icBest;
end
R.corrAbs = candR.ca;
R.peaks   = candR.passPk;                          % 只保留头校验通过的有效帧峰
R.frameSize = frameSize;
R.NMsg = NMsg;
nPay = NMsg * bitsPerMsg;                           % 载荷 bit 数
if P.Verbose
    fprintf('[process] 帧同步：%d 个候选峰，%d 个通过 Barker 头校验并去重；帧长 %d 符号（每帧 %d 条报文），旋转 %.2f rad\n', ...
        numel(candR.pkPos), candR.nPass, frameSize, NMsg, candR.rot);
end

%% ---------- 8. 全部帧解码 ----------
% BER 掩码：只统计报文体（口令字符，与编号无关）
Lm = length(detMsg);
bmI = zeros(NMsg * Lm * 7, 1);
for k = 1:NMsg
    bmI((k-1)*Lm*7 + (1:Lm*7)) = (k-1)*bitsPerMsg + (1:Lm*7);
end

theta = -3*pi/4 + candR.rot;
ref   = barker(:) .* exp(1j*theta);

frames = struct('start', {}, 'hdrErr', {}, 'cnt', {}, 'text', {}, 'ber', {}, 'berMask', {});
for ip = 1:numel(R.peaks)
    m0 = R.peaks(ip) - Lb + 1;
    if m0 < 1 || m0 + frameSize - 1 > numel(yCarr), continue; end
    fr = yCarr(m0 : m0 + frameSize - 1);
    phiHat  = angle(sum(fr(1:Lb) .* conj(ref)));
    frRot   = fr .* exp(-1j*phiHat);
    chipHat = sign(real(frRot(1:Lb) .* exp(-1j*theta)));
    hdrErr  = sum(chipHat ~= barker(:));
    sIdx   = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
    rxBits = reshape(gBits(sIdx+1, :).', [], 1);       % 2Lb + nPay 个 bit
    if numel(rxBits) < 2*Lb + nPay, continue; end
    descram = comm.Descrambler('CalculationBase', 2, ...   % 逐帧复位解扰（初相=搜索结果）
        'Polynomial', [1 1 1 0 1], 'InitialConditions', icBest);
    payBits = descram(rxBits(2*Lb+1 : 2*Lb+nPay));
    text  = char(bi2de(reshape(payBits, 7, []).', 'left-msb'));
    % 发端计数器跨帧连续（模 1000）：由本帧首行编号重建参考报文
    seg = reshape(text(1:min(numel(text), mL)), 1, []);
    sp2 = find(seg == ' ', 1, 'last');              % 最后一个空格（口令含空格时首个空格后面不是编号）
    if ~isempty(sp2)
        cnt = str2double(seg(sp2+1 : min(end, sp2+digitW)));
    else
        cnt = 0;
    end
    if isnan(cnt), cnt = 0; end
    fmtMsg = sprintf('%%s %%0%dd\\n', digitW);      % 编号位数随定标结果（%03d / %04d …）
    refSet = zeros(NMsg * mL, 1);
    for k = 0:NMsg-1
        refSet(k*mL + (1:mL)) = sprintf(fmtMsg, detMsg, mod(cnt+k, 10^digitW));
    end
    txRef = de2bi(refSet, 7, 'left-msb')';  txRef = txRef(:);
    ber     = mean(payBits ~= txRef);
    berMask = mean(payBits(bmI) ~= txRef(bmI));
    frames(end+1) = struct('start', m0, 'hdrErr', hdrErr, 'cnt', cnt, 'text', text, ...
                           'ber', ber, 'berMask', berMask); %#ok<AGROW>
end
R.frames = frames;
bers = [frames.ber];
[R.berBest, ib] = min(bers);
R.bestFrameIdx = ib;
R.variant = sprintf('前导相位基准 %.2f rad；帧长 %d 符号（%d 条/帧，口令 %s）；逐帧解扰', ...
    theta, frameSize, NMsg, detMsg);
if P.Verbose && ~isempty(frames)
    t0 = reshape(frames(ib).text(1:min(end,mL)), 1, []);
    fprintf('[process] 解码 %d 帧，最佳 BER=%.4g（帧 %d，起始编号 %03d），最佳帧首行: %s\n', ...
        numel(frames), R.berBest, ib, frames(ib).cnt, strrep(t0, newline, '\n'));
end
end

function [cfo, snrDb] = localCfo4(x, Fs, fGuess, span)
% QPSK 四次方法精估载波频偏：x.^4 后调制相位消去（e^{j4θ}=−1），剩 4·CFO 单音。
% 在 4·fGuess ± 4·span 内找谱峰（取前 4 s 数据，补到 2 的幂次 FFT，分辨率 < 0.3 Hz）；
% 返回 CFO 估计与"峰高 / 窗内中位数"的 dB 显著度。去直流后仍可能残留窄的 0 Hz 尖峰，
% 若 fGuess 本身接近 0 可能选中它——此时结果≈0，与真值相差不过几十 Hz，仍优于谱中心值。
x = x(1:min(numel(x), round(4*Fs)));
z = (x(:) - mean(x)).^4;
nfft = 2^nextpow2(numel(z));
Z  = fftshift(fft(z, nfft));
fz = (-nfft/2 : nfft/2-1) * Fs / nfft;
sel = abs(fz - 4*fGuess) <= 4*span;
Zs = abs(Z(sel));  fs = fz(sel);
[zm, im] = max(Zs);
cfo   = fs(im) / 4;
snrDb = 20*log10(zm / max(median(Zs), eps));
end

function s = tern(cond, a, b)
if cond, s = a; else, s = b; end
end

function keep = localNms(pos, val, radius)
% 半径 radius 内只保留最强的峰：按强度降序贪心保留，返回升序位置
if isempty(pos), keep = []; return; end
[val, od] = sort(val, 'descend');  pos = pos(od);
keep = [];
for ii = 1:numel(pos)
    if isempty(keep) || all(abs(pos(ii) - keep) >= radius)
        keep(end+1) = pos(ii); %#ok<AGROW>
    end
end
keep = sort(keep);
end

function [fL, fR] = localCrossWidth(f, pdb, iL0, iR0, lvl)
% 从占用带边缘（iL0 / iR0）向内找平滑谱 pdb 首次达到 lvl 的交点（线性插值），返回左右频率
iL = iL0;  while iL < numel(pdb) && pdb(iL) < lvl, iL = iL + 1; end
iR = iR0;  while iR > 1          && pdb(iR) < lvl, iR = iR - 1; end
fL = f(iL);  fR = f(iR);
if iL > 1 && pdb(iL) ~= pdb(iL-1)
    fL = f(iL-1) + (lvl - pdb(iL-1)) * (f(iL) - f(iL-1)) / (pdb(iL) - pdb(iL-1));
end
if iR < numel(pdb) && pdb(iR) ~= pdb(iR+1)
    fR = f(iR+1) + (lvl - pdb(iR+1)) * (f(iR) - f(iR+1)) / (pdb(iR) - pdb(iR+1));
end
end

function [Rs, lineDb] = localSymRateLine(x, Fs, RsEst)
% 符号率谱线法：|x|² 去均值后的功率谱在 f=Rsym 处有离散谱线——线性调制信号的包络平方
% 按符号周期起伏（ excess bandwidth 越大谱线越强；实录 RC 信号高出 70 dB，合成 RRC 46 dB）。
% 在粗估值 ±25% 内找最高谱线；返回谱线频率与"峰高出本段中位数"的 dB 数（< 6 dB 视为不可信 → 退回粗估）。
p = abs(x).^2;  p = p - mean(p);
nfft = 2^min(20, max(14, round(log2(numel(p)/8))));   % 段长 ≈ 总长/8，Welch 多段平均压连续谱
[pxx, f] = pwelch(p, hann(nfft), nfft/2, nfft, Fs, 'onesided');
sel = f > 0.75*RsEst & f < 1.25*RsEst;
ps = pxx(sel);  fs = f(sel);
[pm, im] = max(ps);
lineDb = 10*log10(pm / median(ps));
Rs = fs(im);
if lineDb < 6, Rs = RsEst; end
end

function txt = localDecodeFrame(yCarr, m0, L, Lb, ref0, gBits, descramC, icBits)
% 按（帧起点 m0、帧长 L）切片 → 判决 → 解扰 → 字符（定标打分/初相试解共用）
% icBits：解扰器初始状态（默认全零）；自同步扰码仅载荷前 4 bit 受初相影响
if nargin < 8, icBits = [0 0 0 0]; end
fr = yCarr(m0 : m0+L-1);
phiHat = angle(sum(fr(1:Lb) .* conj(ref0)));
frRot  = fr .* exp(-1j*phiHat);
sIdx = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
rb = reshape(gBits(sIdx+1, :).', [], 1);
nPayL = 2*(L - Lb);
release(descramC);                              % InitialConditions 不可调：改前须 release
descramC.InitialConditions = icBits(:).';
reset(descramC);
pb = descramC(rb(2*Lb+1 : 2*Lb+nPayL));
pb = pb(1:7*floor(numel(pb)/7));              % 截到 7 的整数倍（候选含 2×周期间距时）
txt = reshape(char(bi2de(reshape(pb, 7, []).', 'left-msb')), 1, []);
end
