function debug_sim(Rsym, esn0Db, shape, doManual)
%DEBUG_SIM 合成信号诊断：看相关峰/头校验/锁相质量，手动协议直接解码
% 用法：debug_sim(200e3, 20, 'Square root', true)
if nargin < 1 || isempty(Rsym), Rsym = 200e3; end
if nargin < 2 || isempty(esn0Db), esn0Db = 20; end
if nargin < 3 || isempty(shape), shape = 'Square root'; end
if nargin < 4 || isempty(doManual), doManual = true; end
Fs = 2.4e6; msg = 'Merry Christmas!'; NMsg = 40;
[x, truth] = qpsk_tx_sim(Rsym, Fs, NMsg, msg, [0 0 0 0], shape, 6, esn0Db);
if doManual
    P = struct('Message', msg, 'NMsg', NMsg, 'Verbose', true);
else
    P = struct('Message', '', 'NMsg', [], 'Verbose', true);
end
R = qpsk_rx_process(x, Fs, P);
fprintf('\n--- truth frameSize=%d, sps=%d; rx frameSize=%d ---\n', truth.frameSize, truth.sps, R.frameSize);
if isempty(R.peaks), fprintf('no peaks passed header check\n'); return; end
fprintf('peaks passed=%d, spacing=%s\n', numel(R.peaks), mat2str(diff(R.peaks(1:min(8,end)))));
% 真帧峰占比：真帧起点 mod 帧长 应集中在同一个余数
res = mod(R.peaks, truth.frameSize);
rc = histcounts(res, 0:truth.frameSize); [mx, im] = max(rc);
fprintf('residue mod frameSize: mode bin %d holds %d / %d peaks (%.0f%%)\n', im, mx, numel(res), 100*mx/numel(res));
dR = round(diff(R.peaks)/10)*10; [u, ~, ic] = unique(dR); cc = accumarray(ic, 1); [cc, od] = sort(cc, 'descend');
fprintf('rounded spacing histogram top: %s\n', mat2str([u(od(1:6)), cc(1:6).'], 6));
% 发端载荷是否随机化：相邻帧载荷 bit 的相同比例（应 ≈ 0.5）
L2 = 2*truth.frameSize; fb = reshape(truth.bitsAll, L2, []).';
same = mean(fb(1, 27:end) == fb(2, 27:end));
% 发端符号流自相关（随机数据应 ≈ 0）：按行周期 147 bit 的整数/半整数符号滞后
b1t = truth.bitsAll(1:2:end); b2t = truth.bitsAll(2:2:end);
stx = exp(1j*(pi/4 + (2*b1t + bitxor(b1t, b2t))*pi/2));  stx = stx(:) / sqrt(2);
lags = [73 74 147 441];
acf = arrayfun(@(L) abs(mean(stx(1:end-L) .* conj(stx(1+L:end)))), lags);
fprintf('TX frame1 vs frame2 payload bit agreement = %.3f (0.5 = scrambled); symbol ACF at lags %s = %s\n', ...
    same, mat2str(lags), mat2str(round(acf, 3)));
% 真帧位置处的相关值：按第一个真峰外推所有帧起点，看门限/局部极大/头校验各筛掉多少
barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
ref = barker(:).*exp(-1j*3*pi/4);
ca = abs(conv(R.yCarr, conj(ref(end:-1:1))));
thr = 0.45*max(ca);
p0 = R.peaks(find(res >= im-1 & res <= im, 1));
expk = p0 : truth.frameSize : numel(R.yCarr) - 20;
expk = expk(expk > 13);
vals = ca(expk);
isMax = ca(expk) > ca(expk-1) & ca(expk) >= ca(expk+1);
hdr = false(size(expk));
for k = 1:numel(expk)
    fr = R.yCarr(expk(k)-12 : expk(k));
    phi = angle(sum(fr .* conj(ref)));
    ch = sign(real(fr .* exp(-1j*phi) .* exp(1j*3*pi/4)));   % 与接收链一致：再转回 e^{-j3π/4} 基准
    hdr(k) = all(ch == barker(:));
end
fprintf('true-frame corr: median %.2f, max(ca) %.2f, thr %.2f; above thr %d/%d, local max %d/%d, hdr pass %d/%d\n', ...
    median(vals), max(ca), thr, sum(vals > thr), numel(vals), sum(isMax), numel(expk), sum(hdr), numel(expk));
% 逐格排查：真帧栅格上每一格，接收链最终有没有保留（R.peaks），没保留的原因是什么
inPk = ismember(expk, R.peaks);
fprintf('grid slots %d, kept in R.peaks %d, missing %d\n', numel(expk), sum(inPk), sum(~inPk));
miss = expk(~inPk);
if ~isempty(miss)
    % 每个漏掉的格：±200 内有没有更高的"通过峰"（NMS 压制）；该格本身的头校验/相关值
    pkAll = R.peaks; caAll = ca(pkAll);
    suppressed = 0; lowH = 0; hdrFail = 0;
    for k = 1:numel(miss)
        T = miss(k);  near = pkAll(abs(pkAll - T) < 200);
        if ~isempty(near), suppressed = suppressed + 1; end
    end
    fprintf('missing: with a kept peak within ±200 (NMS-suppressed) = %d\n', suppressed);
    fprintf('first 10 missing slots: %s\n', mat2str(miss(1:min(10,end))));
    fprintf('first 10 kept slots    : %s\n', mat2str(expk(inPk(1:min(10,end)))));
    fprintf('corr at first 10 missing: %s\n', mat2str(round(ca(miss(1:min(10,end))),2)));
    fprintf('corr at first 10 kept   : %s\n', mat2str(round(ca(expk(inPk(1:min(10,end)))),2)));
end
% 锁相质量：|E[y^4]| / E|y|^4，接近 1 = 四相锁定
L = truth.frameSize; m0 = R.peaks(min(3, numel(R.peaks))) - 13 + 1;
seg = R.yCarr(m0 : m0 + 4*L - 1);
q4 = abs(mean(seg.^4)) / mean(abs(seg).^4);
fprintf('carrier lock metric |E[y^4]|/E|y|^4 = %.3f\n', q4);
% 决策 EVM：到最近理想点(±1±j)/√2 的距离（按接收机自己的判决表）
g = (sqrt(2)/2)*[1+1j, -1+1j, -1-1j, 1-1j];
d2 = inf(numel(seg),1);
for gk = 1:4, d2 = min(d2, abs(seg - g(gk)).^2); end
fprintf('decision EVM = %.1f %% (rms dist to nearest ideal / 1)\n', 100*sqrt(mean(d2)));
if ~isempty(R.frames)
    bers = [R.frames.ber]; hdr = [R.frames.hdrErr];
    fprintf('frames=%d, ber min=%.4g median=%.4g, lock(<0.01)=%d, hdrErr max=%d\n', ...
        numel(bers), min(bers), median(bers), sum(bers<0.01), max(hdr));
    fprintf('best frame text (first 100 chars):\n%s\n', R.frames(R.bestFrameIdx).text(1:min(100,end)));
else
    fprintf('no frames decoded\n');
end
end
