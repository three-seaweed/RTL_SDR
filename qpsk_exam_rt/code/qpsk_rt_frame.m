function F = qpsk_rt_frame(fr, prm, prevCnt)
%QPSK_RT_FRAME 单帧：Barker 头校验（两种旋转）→ 相位校正 → QPSK 判决 → 解扰 → ASCII
%   → 报文结构校验 → BER（编号候选取最小误码）
%
%   F = qpsk_rt_frame(fr, prm, prevCnt)
%
% fr     自帧首起的符号（≥13）；不足 frameSize 时只做头校验并置 F.pending = true
% prm    协议参数（qpsk_rt_calib 输出：frameSize/nMsg/msg/mL/digitW/icBest/Lb/barker/gBits）
% prevCnt 上一帧起始编号（NaN = 未知），用于生成编号候选
% 输出 F：.ok 头校验通过 | .pending 载荷未到齐 | .rot 旋转索引 | .text 报文文本
%         .valid 结构完好（换行/空格/数字位置全对）| .cnt 起始编号 | .ber/.nErr/.nBit 误码统计
Lb = prm.Lb;  barker = prm.barker(:);  gBits = prm.gBits;  L = prm.frameSize;
F = struct('ok', false, 'pending', false, 'rot', 1, 'text', '', 'valid', false, ...
    'cnt', NaN, 'ber', NaN, 'nErr', NaN, 'nBit', 0, 'syms', []);
fr = fr(:);
if numel(fr) < Lb, return; end
h = fr(1:Lb);
phi = 0;
for rc = 1:2
    theta = -3*pi/4 + (rc-1)*pi;
    ref = barker .* exp(1j*theta);
    phi = angle(sum(h .* conj(ref)));                 % 前导 13 符号估相（吸收 90°·M 模糊与残余相偏）
    chip = sign(real((h.*exp(-1j*phi)) .* exp(-1j*theta)));
    if all(chip == barker), F.ok = true;  F.rot = rc;  break; end
end
if ~F.ok, return; end
if numel(fr) < L, F.pending = true;  return; end

% ---- 相位校正 + QPSK 硬判决（π/4-Gray：角度 (θ−π/4)/(π/2) mod 4 → [00;01;11;10]）----
frRot = fr .* exp(-1j*phi);
sIdx = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
rb = reshape(gBits(sIdx+1, :).', [], 1);
mL = prm.mL;  nMsg = prm.nMsg;  dW = prm.digitW;
nPay = nMsg * mL * 7;
pay = rb(2*Lb + (1:nPay));

% ---- 解扰（自同步扰码 [1 1 1 0 1] 的 FIR 等价式，与 comm.Descrambler 逐位一致）----
% x(k) = y(k) ⊕ y(k−1) ⊕ y(k−2) ⊕ y(k−4)；历史 y(0..−3) = 初相倒序
yy = [flip(prm.icBest(:)); pay];
pb = xor(xor(yy(5:end), yy(4:end-1)), xor(yy(3:end-2), yy(1:end-4)));
txt = reshape(pb, 7, []).' * (2.^(6:-1:0)).';        % 7 bit MSB 在前 → ASCII
F.text = reshape(char(txt), 1, []);
F.nBit = nPay;

% ---- 结构校验：每条 mL 字符、换行在第 mL、编号前一个空格、编号全数字、其余可打印 ----
nl = find(F.text == 10);
F.valid = numel(nl) == nMsg && isequal(nl(:), (mL*(1:nMsg)).');
if F.valid
    lines = reshape(F.text, mL, nMsg).';
    dig = lines(:, mL-dW : mL-1);
    body = lines(:, 1:mL-dW-2);
    F.valid = all(dig(:) >= '0' & dig(:) <= '9') && all(lines(:, mL-dW-1) == ' ') ...
        && all(body(:) >= 32 & body(:) <= 126);
end

% ---- 编号候选 → 重建参考报文 → 取误码最小者（首行编号优先，BER=0 即提前退出）----
pred = mod(prevCnt + nMsg, 10^dW);
c1 = localDigits(F.text(mL-dW : mL-1));            % 首行编号
c2 = localDigits(F.text(2*mL-dW : 2*mL-1)) - 1;    % 次行编号 − 1
cand = [c1, pred, c2, pred + nMsg, pred - nMsg, pred + 2*nMsg, 0];
cand = mod(cand(isfinite(cand)), 10^dW);
cand = cand([true, diff(cand) ~= 0]);              % 去相邻重复
bestN = inf;  bestC = NaN;
for q = 1:numel(cand)
    nE = sum(pb ~= qpsk_rt_refbits(cand(q), prm));
    if nE < bestN, bestN = nE;  bestC = cand(q); end
    if bestN == 0, break; end
end
F.nErr = bestN;  F.ber = bestN / nPay;
F.syms = frRot;                                    % 前导相位校正后的符号（星座显示用）
if bestN / nPay <= 0.3, F.cnt = bestC; end          % 误码过大时编号不可信
end

function v = localDigits(str)
% 快速十进制解析（str2double 每次 0.5 ms，逐帧调用太慢）；非数字返回 NaN
dd = double(str);
if all(dd >= 48 & dd <= 57)
    v = (dd - 48) * (10.^(numel(dd)-1 : -1 : 0)).';
else
    v = NaN;
end
end
