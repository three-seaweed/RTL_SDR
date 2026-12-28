% probe_cfo_track.m —— 任意采集 mat 的分段谱中心轨迹诊断（量化频率扰动大小）
% 用法：probe_cfo_track('exam_live_420MHz_g20_20261224_100935.mat')
%       probe_cfo_track('x.mat', 30)   % 限制前 30 s
% 输出：30 段谱中心轨迹、均值/极差/std；与 qpsk_rx_process 的扰动检测同参数
function probe_cfo_track(matFile, secLimit)
if nargin < 1, matFile = 'data\exam_live_420MHz_g20_20261224_100935.mat'; end % 默认=data\ 下的普通信号录制
if nargin < 2, secLimit = []; end
S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16) / 32767;  x = x(:);
if ~isempty(secLimit), x = x(1:min(end, round(secLimit*Fs))); end
nSeg = min(30, max(1, floor(numel(x)/round(2*Fs))));
Lseg = floor(numel(x)/nSeg);
cTrk = nan(nSeg,1);
nfftS = min(8192, 2^nextpow2(Lseg));
for k = 1:nSeg
    seg = x((k-1)*Lseg + (1:Lseg));  seg = seg - mean(seg);
    [pxx, f] = pwelch(seg, hann(nfftS), nfftS/2, nfftS, Fs, 'centered');
    pdb  = 10*log10(pxx + eps);
    pdbS = movmean(pdb, max(9, round(30e3/(Fs/nfftS))));
    edgeN = round(numel(f)/6);
    fl = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
    inB = pdbS > fl + 6;
    [~, im] = max(pdbS);
    iL = im; while iL > 1          && inB(iL-1), iL = iL - 1; end
    iR = im; while iR < numel(inB) && inB(iR+1), iR = iR + 1; end
    cTrk(k) = (f(iL) + f(iR)) / 2;
end
fprintf('%s：%d 段 × %.2f s，谱中心均值 %+.1f Hz，极差 %.1f Hz，std %.1f Hz\n', ...
    matFile, nSeg, Lseg/Fs, mean(cTrk), range(cTrk), std(cTrk));
fprintf('  %s\n', sprintf('%+.0f ', cTrk));
end
