function F = qpsk_rt_frame(fr, prm, prevCnt)
%QPSK_RT_FRAME 单帧：Barker 头校验（两种旋转）→ 相位校正 → QPSK 判决 → 解扰（初相
%   逐帧自适应）→ ASCII → 报文结构校验 → BER（编号候选取最小误码）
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
    'cnt', NaN, 'ber', NaN, 'nErr', NaN, 'nBit', 0, 'syms', [], 'ic', [0 0 0 0], ...
    'pb', [], 'icHit', false, 'voted', false, 'nVote', 0);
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
% x(k) = y(k) ⊕ y(k−1) ⊕ y(k−2) ⊕ y(k−4)；历史 y(0..−3) = 初相倒序。
% 发端加扰状态可能逐帧变化（483 MHz 实收两态交替，疑为连续加扰不复位），定标的
% 固定 icBest 每帧约一半概率把首行首字符解坏 → 不可打印 → 结构校验全灭。初相只
% 影响前 4 bit，且 ic→pb(1:4) 为 GF(2) 可逆映射（16 种初相的首字符两两不同）→
% 逐帧选"首字符 == 口令首字符"的初相（命中即唯一）；首 4 bit 本身误码无命中时，
% 退回结构校验通过的初相，再退回定标 icBest。
w7 = (2.^(6:-1:0)).';
icUse = prm.icBest(:).';
pb = localDescr([flip(icUse(:)); pay]);
hit = false;
if ~isempty(prm.msg)
    for icTry = 0:15
        icB = double(de2bi(icTry, 4, 'left-msb'));
        pbT = localDescr([flip(icB(:)); pay]);
        if pbT(1:7).' * w7 == double(prm.msg(1))
            pb = pbT;  icUse = icB;  hit = true;  break   % 主判据：首字符命中即唯一
        end
    end
end
if ~hit                                               % 退路：结构校验通过的初相
    for icTry = 0:15
        icB = double(de2bi(icTry, 4, 'left-msb'));
        pbT = localDescr([flip(icB(:)); pay]);
        txtT = reshape(char(reshape(pbT, 7, []).' * w7), 1, []);
        if localStruct(txtT, nMsg, mL, dW)
            pb = pbT;  icUse = icB;  break
        end
    end
end
F.ic = icUse;  F.pb = pb;  F.icHit = hit;             % pb/icHit：上层多帧投票合成用
txt = reshape(pb, 7, []).' * w7;                      % 7 bit MSB 在前 → ASCII
F.text = reshape(char(txt), 1, []);
F.nBit = nPay;

% ---- 结构校验：每条 mL 字符、换行在第 mL、编号前一个空格、编号全数字、其余可打印 ----
F.valid = localStruct(F.text, nMsg, mL, dW);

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

function pb = localDescr(yy)
% 自同步解扰（[1 1 1 0 1] 的 FIR 等价式，与 comm.Descrambler 逐位一致）
% yy = [4×1 历史（初相倒序）; 加扰 bit 列]；x(k) = y(k) ⊕ y(k−1) ⊕ y(k−2) ⊕ y(k−4)
pb = xor(xor(yy(5:end), yy(4:end-1)), xor(yy(3:end-2), yy(1:end-4)));
end

function ok = localStruct(txt, nMsg, mL, dW)
% 报文结构校验：nMsg 条、每条 mL 字符、换行在第 mL、编号前一个空格、编号全数字、其余可打印
nl = find(txt == 10);
ok = numel(nl) == nMsg && isequal(nl(:), (mL*(1:nMsg)).');
if ~ok, return; end
lines = reshape(txt, mL, nMsg).';
dig = lines(:, mL-dW : mL-1);
body = lines(:, 1:mL-dW-2);
ok = all(dig(:) >= '0' & dig(:) <= '9') && all(lines(:, mL-dW-1) == ' ') ...
    && all(body(:) >= 32 & body(:) <= 126);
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
