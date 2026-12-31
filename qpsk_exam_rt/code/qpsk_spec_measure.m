function S = qpsk_spec_measure(x, Fs, Rsym, beta)
%QPSK_SPEC_MEASURE 频谱测量——带宽标定的唯一实现，所有入口共用
%（实时版副本：仅把 pwelch 换成向量化的 qpsk_rt_psd，其余与静态版逐字相同）
%
%   S = qpsk_spec_measure(x, Fs)                基础档：功率谱 + 中心偏移 + 占用带宽
%   S = qpsk_spec_measure(x, Fs, Rsym, beta)    完整档：另加 3dB/6dB 带宽、滚降沿电平、
%                                               发端成形判别（RRC / RC）
%
% 带宽标定口径（beta = 发端滚降系数，默认 0.5）：
%   占用带宽   平滑谱（30 kHz）超出「带缘底噪中位数 + 6 dB」的连通宽度；
%   中心偏移   占用带左右边缘中点，相对调谐频率 [Hz]；
%   3dB/6dB    平顶区（|f| < 0.2·Rsym）参考电平下降 3/6 dB 的交点宽度
%              （5 kHz 平滑 + 线性插值，从占用带边缘向内找，避开中心凹陷）；
%   成形判别   滚降段 (1-beta)/2 + 0.7·beta 处相对平顶的电平 rolloffDb：
%              RRC 功率谱 = RC(f)  → 该点恒为 -6.9 dB（与 beta 无关，cos²(0.7π)）；
%              RC  功率谱 = RC²(f) → 恒为 -13.8 dB；阈值 -10 dB。
% 无信号防护：占用带宽 < 20 kHz 视为带上无信号，直接报错（检查频点/增益/信号源）；
%             0 Hz 附近的 DC 尖峰不参与谱峰搜索（RTL 直流泄漏，弱信号时会抢峰）。
% 输出 S 字段：f/pdb/pdbS/pdbS2/floorDb/iL/iR/imax/occBW/center；
%   完整档另加：bw3/bw6/bw3Ratio/bw6Ratio/bw3Ref/bw3Idx/rolloffDb/pulse/pulseTag
if nargin < 3, Rsym = [];  end
if nargin < 4, beta = 0.5; end

%% ---------- 功率谱 ----------
nfft = min(16384, 2^nextpow2(numel(x)));
[pxx, f] = qpsk_rt_psd(x, hann(nfft), nfft/2, nfft, Fs, 'centered');   % 实时版：向量化 Welch（口径同 pwelch）
pdb  = 10*log10(pxx + eps);
pdbS  = movmean(pdb, max(9, round(30e3/(Fs/nfft))));   % 30 kHz 平滑（带宽/中心）
pdbS2 = movmean(pdb, max(5, round(5e3 /(Fs/nfft))));   % 5 kHz 平滑（3dB 带宽）
S = struct('f', f, 'pdb', pdb, 'pdbS', pdbS, 'pdbS2', pdbS2);

%% ---------- 底噪 / 占用带宽 / 谱中心 ----------
edgeN = round(numel(f)/6);
floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
% DC 尖峰防护：RTL 直流泄漏在 0 Hz 有窄尖峰，弱信号/无信号时会抢"最高谱线"。
% 只从谱峰搜索中剔除 0 Hz 附近，不改动 inBand（带宽游走保持连续，
% 信号中心贴近 0 Hz 时不受影响）。
pdbM = pdbS;  pdbM(abs(f) <= 3e3) = -inf;
[pkDb, imax] = max(pdbM);                              % 最高谱线为起点向两侧走
floorDb = max(floorDb, pkDb - 35);                     % 无噪声旁瓣防护（有噪实测 SNR≤35 dB 不受影响）
S.floorDb = floorDb;
inBand  = pdbS > floorDb + 6;
iL = imax; while iL > 1             && inBand(iL-1), iL = iL - 1; end
iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
S.iL = iL;  S.iR = iR;  S.imax = imax;
S.occBW  = f(iR) - f(iL);
S.center = (f(iL) + f(iR)) / 2;
if S.occBW < 20e3
    error('qpsk_spec_measure:noSignal', ...
        '占用带宽仅 %.1f kHz——带上没有信号。检查：频点是否正确 / 增益是否够 / 发信机是否开机 / 天线是否接好', ...
        S.occBW/1e3);
end
if isempty(Rsym), return; end

%% ---------- 3dB / 6dB 带宽 + 成形判别（需 Rsym） ----------
flat  = abs(f - S.center) < 0.2*Rsym;
if any(flat)
    refDb = median(S.pdbS2(flat));
else
    refDb = median(S.pdbS2(iL:iR));                    % 极短数据兜底
end
[fL3, fR3] = localCrossWidth(f, S.pdbS2, iL, iR, refDb - 3);
[fL6, fR6] = localCrossWidth(f, S.pdbS2, iL, iR, refDb - 6);
S.bw3 = fR3 - fL3;   S.bw6 = fR6 - fL6;
S.bw3Ratio = S.bw3 / Rsym;     S.bw6Ratio = S.bw6 / Rsym;
S.bw3Ref = refDb - 3;
jL = find(f >= fL3, 1);  jR = find(f >= fR3, 1);
if isempty(jL), jL = iL; end
if isempty(jR), jR = iR; end
S.bw3Idx = [jL, jR];
rollPt  = ((1 - beta)/2 + 0.7*beta) * Rsym;            % 滚降段中部（该点电平与 beta 无关）
rollWin = max(0.05*Rsym, 2*(f(2)-f(1)));               % 窗口 ±0.05·Rsym（β≥0.1 时恒在滚降段内），最窄 2 bin
roll    = abs(abs(f - S.center) - rollPt) < rollWin;
if any(roll)
    S.rolloffDb = mean(S.pdbS2(roll)) - refDb;
else
    S.rolloffDb = NaN;
end
if S.rolloffDb > -10
    S.pulse = '根升余弦 RRC';  S.pulseTag = 'RRC';
else
    S.pulse = '升余弦 RC';     S.pulseTag = 'RC';
end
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
