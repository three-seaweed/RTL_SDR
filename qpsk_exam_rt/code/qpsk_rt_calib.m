function C = qpsk_rt_calib(v, rx)
%QPSK_RT_CALIB 捕获定标：在载波已恢复的符号流上推断帧长 / 口令 / 行长 / 编号位数 / 条数 / 解扰初相
%
%   C = qpsk_rt_calib(v, rx)     v：1 样本/符号的符号流（≥ 若干帧）
%
% 算法与静态版 qpsk_rx_process §7 一致（明文无关定标）：
%   ① Barker 相关峰 → 头校验（两种旋转取通过多者）→ 峰高过滤 → 200 符号内非极大值抑制
%   ② 通过峰间距直方图取前 6 候选帧长；按候选帧长切片解码，"可打印比例 × 行结构一致性"
%      为质量分（散布采样，取 max），乘间距频次权重 → 最高者胜
%   ③ 选定帧长后多帧多行投票出口令（首行受解扰初相影响，取第 2..N−1 行）、行长、编号位数
%   ④ 按"载荷 bit 被每条 bit 精确整除"在 ±10 符号内细化帧长
%   ⑤ 16 种解扰初相中选"首行首字符 == 口令首字符"票数最高者
% 输出 C：.ok | .frameSize .nMsg .msg .mL .digitW .icBest | .hMed（真峰高中位数，门限基准）
%         .lastPk（最后一个通过峰位置）| .info（诊断字串）
barker = rx.barker;  Lb = rx.Lb;  gBits = rx.gBits;  P = rx.P;
C = struct('ok', false, 'frameSize', NaN, 'nMsg', NaN, 'msg', '', 'mL', NaN, 'digitW', NaN, ...
    'icBest', [0 0 0 0], 'hMed', NaN, 'lastPk', NaN, 'info', '');
v = v(:);

% ---- ① 相关峰 + 头校验 ----
best = struct('ok', false, 'nPass', 0);
for rc = 1:2
    theta = -3*pi/4 + (rc-1)*pi;
    ref = barker(:) .* exp(1j*theta);
    ca = abs(conv(v, conj(ref(end:-1:1))));          % 帧首 m 的峰在 m+Lb-1
    thr = 0.45 * max(ca);
    locMax = ca > [0; ca(1:end-1)] & ca >= [ca(2:end); 0];
    cand = find(locMax & ca > thr);
    cand = cand(cand >= Lb & cand <= numel(v));   % 头校验需要 m0..m0+Lb−1 全在缓冲内
    if isempty(cand), passPk = [];  passCa = []; else
    % 头校验向量化：所有候选的 13 个前导符号组成矩阵，一次算相位与 chips
        H = v(cand(:) - Lb + 1 + (0:Lb-1));               % nCand × LB，第 i 行 = v(m0..m0+Lb−1)
        phiHat = angle(sum(H .* conj(ref.'), 2));
        chipHat = sign(real((H .* exp(-1j*phiHat)) .* exp(-1j*theta)));
        pass = all(chipHat == barker(:).', 2);
        passPk = cand(pass);  passCa = ca(passPk);            % 峰高按候选位置取（pass 是候选上的掩码）
    end
    if ~isempty(passCa)                             % 峰高过滤：低于强峰中位数 70% 的丢弃
        hRef = median(passCa(passCa >= median(passCa)));
        keepA = passCa >= 0.7*hRef;
        passPk = passPk(keepA);  passCa = passCa(keepA);
    end
    keepI = localNmsIdx(passPk, passCa, 200);       % 半径 200 内只留最强
    passPk = passPk(keepI);  passCa = passCa(keepI);
    if best.nPass < numel(passPk)
        best = struct('ok', true, 'nPass', numel(passPk), 'rc', rc, 'pk', passPk(:), 'ca', passCa(:), 'caAll', ca);
    end
end
if ~best.ok || isempty(best.pk)
    C.info = '无通过 Barker 头校验的峰';
    return
end
C.hMed = median(best.ca);
C.lastPk = best.pk(end);
theta0 = -3*pi/4 + (best.rc-1)*pi;
ref0 = barker(:) .* exp(1j*theta0);
passPk = best.pk;

% ---- ② 帧长候选：通过峰间距直方图（10 符号量化）前 6 + 频次权重 ----
dP = diff(passPk);
dP = dP(dP > 200);
if isempty(dP), C.info = '通过峰太少（<2）';  return; end
dPr = round(dP/10)*10;
[uc, ~, ic] = unique(dPr);
cnts = accumarray(ic, 1);
[~, od] = sort(cnts, 'descend');
nC = min(6, numel(od));
cands = uc(od(1:nC));
candW = cnts(od(1:nC)).' / max(cnts);
bestScore = -inf;  bestQ = -inf;  bestL = NaN;
candInfo = nan(0, 3);
idxS = unique(round(linspace(1, numel(passPk), 8)));   % 散布采样，避开边缘
for ii = 1:nC
    L = cands(ii);
    nPayL = 2*(L - Lb);
    if nPayL < 200, continue; end
    sc = [];
    for ip = idxS(1:min(5, numel(idxS)))
        m0 = passPk(ip) - Lb + 1;
        if m0 < 1 || m0 + L - 1 > numel(v), continue; end
        txt = localDecodeFrame(v, m0, L, Lb, ref0, gBits, [0 0 0 0]);
        printable = mean(isstrprop(txt, 'print'));
        nlP = find(txt == 10);
        if numel(nlP) >= 3
            gaps = diff(nlP);
            cv = std(gaps) / max(1, mean(gaps));
        else
            cv = 1;
        end
        sc(end+1) = printable * (1 - min(1, cv)); %#ok<AGROW>
    end
    if isempty(sc), continue; end
    q = max(sc);
    w = q * candW(ii);
    candInfo(end+1, :) = [L, candW(ii), q]; %#ok<AGROW>
    if w > bestScore, bestScore = w;  bestQ = q;  bestL = L; end
end
if isnan(bestL) || bestQ < 0.5
    C.info = sprintf('帧长定标失败（最高质量分 %.2f）', bestQ);
    return
end
frameSize = bestL;
nPay = 2*(frameSize - Lb);

% ---- ③ 口令 / 行长 / 编号位数：多帧多行投票 ----
lineC = {};
for ip = idxS(1:min(8, numel(idxS)))
    m0 = passPk(ip) - Lb + 1;
    if m0 < 1 || m0 + frameSize - 1 > numel(v), continue; end
    tx = localDecodeFrame(v, m0, frameSize, Lb, ref0, gBits, [0 0 0 0]);
    nlP = find(tx == 10);
    if numel(nlP) < 3, continue; end
    for ll = 2:numel(nlP)-1                      % 首行受解扰初相影响，末行可能截断：跳过
        lineC{end+1} = tx(nlP(ll-1)+1 : nlP(ll)-1); %#ok<AGROW> %#ok<SAGROW>
    end
end
if isempty(lineC), C.info = '解码文本无换行，行结构推断失败';  return; end
msgV = cell(size(lineC));  dgV = zeros(size(lineC));
for ii = 1:numel(lineC)
    lx = lineC{ii};
    se = find(lx == ' ', 1, 'last');              % 口令可含空格：按最后一个空格分离
    if isempty(se) || se >= numel(lx), msgV{ii} = ''; continue; end
    msgV{ii} = lx(1:se-1);
    dgV(ii) = numel(lx) - se;
end
okV = find(~cellfun(@isempty, msgV) & cellfun(@numel, msgV) >= 3);
if isempty(okV), C.info = '解码行无空格分隔，行结构推断失败';  return; end
[uqM, ~, icM] = unique(msgV(okV));
cntM = accumarray(icM, 1);
[~, imM] = max(cntM);
detMsg = uqM{imM};
winL = okV(icM == imM);                           % 只从获胜口令的行取行长/位数众数
digitW = mode(dgV(winL));
mL = 1 + mode(cellfun(@numel, lineC(winL)));
if mL ~= numel(detMsg) + digitW + 2
    C.info = sprintf('行长推断异常（%d ≠ 口令 %d + 空格 + 编号 %d + 换行）', mL, numel(detMsg), digitW);
    return
end
bitsPerMsg = mL * 7;

% ---- ④ 帧长细化：候选有 ±几符号量化偏差，按"载荷 bit 精确整除每条 bit"锁定 ----
NMsg = round(nPay / bitsPerMsg);
if abs(NMsg - nPay/bitsPerMsg) > 1e-9
    fixed = false;
    for dL = -10:10
        L2 = bestL + dL;
        if L2 <= Lb, continue; end
        nPay2 = 2*(L2 - Lb);
        NMsg2 = nPay2 / bitsPerMsg;
        if NMsg2 >= 1 && abs(NMsg2 - round(NMsg2)) < 1e-9
            bestL = L2;  frameSize = L2;  nPay = nPay2;  NMsg = round(NMsg2);
            fixed = true;  break
        end
    end
    if ~fixed
        C.info = sprintf('帧长细化失败（%d±10 内无整除解）', bestL);
        return
    end
end

% ---- ⑤ 解扰初相搜索：首行首字符 == 口令首字符 票数最高者 ----
icBest = [0 0 0 0];  bestAgree = -1;
for icTry = 0:15
    icB = double(de2bi(icTry, 4, 'left-msb'));
    agree = 0;
    for ip = idxS(1:min(3, numel(idxS)))
        m0 = passPk(ip) - Lb + 1;
        if m0 < 1 || m0 + frameSize - 1 > numel(v), continue; end
        tx = localDecodeFrame(v, m0, frameSize, Lb, ref0, gBits, icB);
        if ~isempty(tx) && tx(1) == detMsg(1), agree = agree + 1; end
    end
    if agree > bestAgree, bestAgree = agree;  icBest = icB; end
end

C.ok = true;  C.frameSize = frameSize;  C.nMsg = NMsg;  C.msg = detMsg;
C.mL = mL;  C.digitW = digitW;  C.icBest = icBest;
C.info = sprintf('帧长 %d（得分 %.2f）；口令 ''%s''，%d 字符/条，%d 条/帧；初相 [%s]（%d/3）', ...
    frameSize, bestScore, detMsg, mL, NMsg, num2str(icBest), bestAgree);
end

%% ---------- 工具 ----------
function keepI = localNmsIdx(pos, val, radius)
% 半径 radius 内只保留最强的峰：按强度降序贪心保留，返回保留的索引（升序位置）
if isempty(pos), keepI = [];  return; end
[val, od] = sort(val, 'descend');  pos = pos(od);
keep = [];
for ii = 1:numel(pos)
    if isempty(keep) || all(abs(pos(ii) - pos(keep)) >= radius)
        keep(end+1) = ii; %#ok<AGROW>
    end
end
keepI = sort(od(keep));                           % 换回原索引，按位置升序
end

function txt = localDecodeFrame(v, m0, L, Lb, ref0, gBits, icBits)
% 按（帧起点 m0、帧长 L）切片 → 判决 → 解扰 → 字符（定标打分/初相试解共用）
fr = v(m0 : m0+L-1);
phiHat = angle(sum(fr(1:Lb) .* conj(ref0)));
sIdx = mod(round((angle(fr .* exp(-1j*phiHat)) - pi/4)/(pi/2)), 4);
rb = reshape(gBits(sIdx+1, :).', [], 1);
nPayL = 2*(L - Lb);
yy = [flip(icBits(:)); rb(2*Lb+1 : 2*Lb+nPayL)];
pb = xor(xor(yy(5:end), yy(4:end-1)), xor(yy(3:end-2), yy(1:end-4)));
pb = pb(1:7*floor(numel(pb)/7));                  % 截到 7 的整数倍（候选含 2×周期间距时）
txt = reshape(char(reshape(pb, 7, []).' * (2.^(6:-1:0)).'), 1, []);
end
