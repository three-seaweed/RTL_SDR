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
%   ⑥ 用真解码器 qpsk_rt_frame 回放若干帧，至少 1 帧结构完好才采信（干扰打丢换行时
%      行长众数会被粘连线带偏 → 假协议，验证挡住它）
%   ⑦ 帧周期 = 通过峰间距众数（帧间可有大段空闲，周期远大于帧长：483 MHz 实收
%      帧长 489、周期 2988 符号）
% 输出 C：.ok | .frameSize .nMsg .msg .mL .digitW .icBest | .period | .hMed（真峰高中位数，门限基准）
%         .lastPk（最后一个通过峰位置）| .info（诊断字串）
barker = rx.barker;  Lb = rx.Lb;  gBits = rx.gBits;  P = rx.P;
C = struct('ok', false, 'frameSize', NaN, 'nMsg', NaN, 'msg', '', 'mL', NaN, 'digitW', NaN, ...
    'icBest', [0 0 0 0], 'hMed', NaN, 'lastPk', NaN, 'period', NaN, 'info', '');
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
% ---- ③～⑥ 候选帧长 × 行长逐个尝试：口令投票 → 帧长细化 → 初相搜索 → 整帧验证 ----
% 整帧验证（⑥）必不可少：干扰/误码会把换行打丢，相邻两行粘连成 2 倍长的"假行"，
% 行长众数被投成 2×mL → 锁出 4 条/帧的假协议（483 MHz 实收实测），此后帧帧结构
% 校验失败。所以每个候选协议都要用真解码器 qpsk_rt_frame（含逐帧自适应初相 +
% 结构校验）回放若干帧，至少 1 帧结构完好才采信；首个通过的候选即为定标结果。
C.ok = false;
[~, ordC] = sort(candInfo(:, 2) .* candInfo(:, 3), 'descend');
idxV = unique(round(linspace(1, numel(passPk), min(40, numel(passPk)))));  % 验证采样
for ci = ordC(:).'
    L0 = candInfo(ci, 1);
    nPay0 = 2*(L0 - Lb);
    % ---- ③ 解码样本帧 → 按换行切行 → 行长候选（众数前 3）----
    lineC = {};
    for ip = idxS(1:min(8, numel(idxS)))
        m0 = passPk(ip) - Lb + 1;
        if m0 < 1 || m0 + L0 - 1 > numel(v), continue; end
        tx = localDecodeFrame(v, m0, L0, Lb, ref0, gBits, [0 0 0 0]);
        nlP = find(tx == 10);
        if numel(nlP) < 3, continue; end
        for ll = 2:numel(nlP)-1                       % 首行受解扰初相影响，末行可能截断：跳过
            lineC{end+1} = tx(nlP(ll-1)+1 : nlP(ll)-1); %#ok<AGROW>
        end
    end
    if isempty(lineC), continue; end
    % 只保留"最后空格后全为数字"的行（口令可含空格，按最后一个空格分离）
    nLn = numel(lineC);  msk = false(nLn, 1);  lens = zeros(nLn, 1);
    for ii = 1:nLn
        lx = lineC{ii};
        lens(ii) = numel(lx);
        se = find(lx == ' ', 1, 'last');
        msk(ii) = ~isempty(se) && se < numel(lx) && all(lx(se+1:end) >= '0' & lx(se+1:end) <= '9');
    end
    if ~any(msk), continue; end
    [ul, ~, il] = unique(lens(msk));
    cntl = accumarray(il, 1);
    [~, ol] = sort(cntl, 'descend');
    mLc = 1 + ul(ol(1:min(3, numel(ol))));
    for mL = mLc(:).'
        % ---- ③ 该行长下的口令 / 编号位数投票（不同行长分开投，互不污染）----
        sel = find(msk & lens == mL - 1);
        if isempty(sel), continue; end
        msgV = cell(numel(sel), 1);  dgV = zeros(numel(sel), 1);
        for jj = 1:numel(sel)
            lx = lineC{sel(jj)};
            se = find(lx == ' ', 1, 'last');
            msgV{jj} = lx(1:se-1);
            dgV(jj) = numel(lx) - se;
        end
        okV = find(cellfun(@numel, msgV) >= 3);
        if isempty(okV), continue; end
        [uqM, ~, icM] = unique(msgV(okV));
        cntM = accumarray(icM, 1);
        [~, imM] = max(cntM);
        detMsg = uqM{imM};
        winL = okV(icM == imM);                       % 只从获胜口令的行取位数众数
        digitW = mode(dgV(winL));
        if mL ~= numel(detMsg) + digitW + 2, continue; end
        bitsPerMsg = mL * 7;
        % ---- ④ 帧长细化：候选有 ±几符号量化偏差，按"载荷 bit 精确整除每条 bit"锁定 ----
        NMsg = round(nPay0 / bitsPerMsg);
        Lf = L0;  nPay = nPay0;
        if abs(NMsg - nPay0/bitsPerMsg) > 1e-9
            fixed = false;
            for dL = -10:10
                L2 = L0 + dL;
                if L2 <= Lb, continue; end
                nPay2 = 2*(L2 - Lb);
                NMsg2 = nPay2 / bitsPerMsg;
                if NMsg2 >= 1 && abs(NMsg2 - round(NMsg2)) < 1e-9
                    Lf = L2;  nPay = nPay2;  NMsg = round(NMsg2);
                    fixed = true;  break
                end
            end
            if ~fixed, continue; end
        end
        % ---- ⑤ 解扰初相搜索：首行首字符 == 口令首字符 票数最高者 ----
        icBest = [0 0 0 0];  bestAgree = -1;
        for icTry = 0:15
            icB = double(de2bi(icTry, 4, 'left-msb'));
            agree = 0;
            for ip = idxS(1:min(3, numel(idxS)))
                m0 = passPk(ip) - Lb + 1;
                if m0 < 1 || m0 + Lf - 1 > numel(v), continue; end
                tx = localDecodeFrame(v, m0, Lf, Lb, ref0, gBits, icB);
                if ~isempty(tx) && tx(1) == detMsg(1), agree = agree + 1; end
            end
            if agree > bestAgree, bestAgree = agree;  icBest = icB; end
        end
        % ---- ⑥ 整帧验证：真解码器回放验证采样，至少 1 帧结构完好才采信 ----
        prmT = struct('frameSize', Lf, 'nMsg', NMsg, 'msg', detMsg, 'mL', mL, ...
            'digitW', digitW, 'icBest', icBest, 'Lb', Lb, 'barker', barker, 'gBits', gBits);
        nValid = 0;  nTryV = 0;
        for ip = idxV(:).'
            m0 = passPk(ip) - Lb + 1;
            if m0 < 1 || m0 + Lf - 1 > numel(v), continue; end
            nTryV = nTryV + 1;
            F = qpsk_rt_frame(v(m0 : m0+Lf-1), prmT, NaN);
            if F.ok && F.valid, nValid = nValid + 1; end
        end
        if nValid >= 1
            C.ok = true;  C.frameSize = Lf;  C.nMsg = NMsg;  C.msg = detMsg;
            C.mL = mL;  C.digitW = digitW;  C.icBest = icBest;
            % ---- ⑦ 帧周期：通过峰间距众数（帧间可有大段空闲，周期远大于帧长：
            %       483 MHz 实收帧长 489、周期 2988 符号 = 6 ms 一帧）----
            dPp = diff(passPk);  dPp = dPp(dPp >= Lf);
            perEst = Lf;
            if ~isempty(dPp)
                dQ = round(dPp/10)*10;
                [uqP, ~, iqP] = unique(dQ);
                cqP = accumarray(iqP, 1);
                [cmP, imP] = max(cqP);
                if cmP >= 2
                    selP = dPp(abs(dPp - uqP(imP)) <= 10);
                    perEst = round(median(selP));
                end
            end
            C.period = perEst;
            C.info = sprintf('帧长 %d（得分 %.2f）；口令 ''%s''，%d 字符/条，%d 条/帧；初相 [%s]（%d/3）；验证 %d/%d 帧完好；周期 %d', ...
                Lf, candInfo(ci, 3), detMsg, mL, NMsg, num2str(icBest), bestAgree, nValid, nTryV, perEst);
            return
        end
    end
end
C.info = sprintf('候选协议均未通过整帧验证（%d 个帧长候选）', numel(ordC));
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
