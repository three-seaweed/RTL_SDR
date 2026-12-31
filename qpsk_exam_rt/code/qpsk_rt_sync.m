function [rx, fr] = qpsk_rt_sync(rx)
%QPSK_RT_SYNC 帧同步与逐帧解码（每块新符号到齐后调用）
%
%   [rx, fr] = qpsk_rt_sync(rx)
%
% 两级搜索：
%   锁定时先在预测位置 ±4 符号的窄窗找 Barker 峰（载荷里的假头几乎不可能落进窄窗）；
%   窄窗落空再在"预测位置之后到下一帧周期末"宽窗找（允许帧长变化 / 跳帧），仍过双重门限；
%   连续 3 帧落空才退回开环全搜索（新区域内所有强峰按位置逐个试）。
% 帧周期 perEst：定标给峰间距众数（帧间可有大段空闲，483 MHz 实收帧长 489、周期
% 2988 符号），运行中再用接受帧起点差的众数稳健更新；未拿到时退回帧长。
% 每帧独立用前导相位校正，帧间不累积漂移；只有头校验通过且报文结构完好的帧才作为文本输出。
prm = rx.prm;  Lb = rx.Lb;  L = prm.frameSize;  w = 4;
per = rx.perEst;  if isnan(per), per = L; end         % 帧周期（含帧间空闲符号）
sym = rx.sym;  base = rx.symBase;  kLast = base + numel(sym) - 1;
fr = [];  frC = {};

% ---- 1. 载荷到齐的等待帧：补解码 ----
if ~isempty(rx.pend)
    done = (rx.pend(:,1) + L - 1) <= kLast;
    for q = find(done).'
        m0 = rx.pend(q,1);
        F = qpsk_rt_frame(sym(m0-base+1 : m0-base+L), prm, rx.lastCnt);
        [rx, F] = localAccept(rx, F, m0, rx.pend(q,3), false);
        if ~F.valid, rx.locked = false;  rx.miss = 0; end   % 临时锁定的帧结构损坏：解锁重搜
        frC{end+1} = F; %#ok<AGROW>
    end
    rx.pend(done, :) = [];
    if ~isempty(rx.pend)
        if ~isempty(frC), fr = [frC{:}]; end
        return                                  % 更早的帧还没到齐：本块到此为止
    end
end

% ---- 2. 新区域相关（只算上次搜索前沿之后的位置）----
mStart = max(rx.mDone + 1, base);
if kLast - mStart + 1 < Lb, return; end         % 连一个帧头都不够
b0 = max(base, mStart - Lb + 1);                % 相关起点（帧头可能跨前沿回看 Lb−1 个符号）
seg = sym(b0 - base + 1 : end);
ref0 = prm.barker(:) .* exp(1j*(-3*pi/4));     % 相关只取幅度，与旋转无关
ca = abs(conv(seg, conj(ref0(end:-1:1))));      % ca(q) ↔ 绝对位置 m = b0 + q − 1
ca = ca(1 : kLast - b0 + 1);
locMax = ca > [0; ca(1:end-1)] & ca >= [ca(2:end); 0];
candStrong = locMax & ca >= 0.75*rx.hRef;      % 开环/宽窗：峰高 ≥ 真峰中位数 75%（假峰约 60%）
candLoose = locMax & ca >= 0.45*rx.hRef;       % 窄窗：位置已知，门限可低
qi = @(m) m - b0 + 1;                           % 绝对位置 → ca 序号

% ---- 3. 逐帧推进（pred = 下一帧起点；相关峰位置 m = 起点 + Lb − 1，窄窗锚定在 m 上）----
mFront = mStart;                                % 开环搜索前沿（试过且无效的峰不再重试）
nIter = 0;
while true
    nIter = nIter + 1;
    if nIter > 50 + 3*ceil((kLast - mStart + 1)/max(L, 1))
        % 防御上限（正常每帧一次迭代，远到不了）：优雅降级而不是崩溃——
        % 解锁并交给上层的连续无效帧监测 / 下块重新搜索
        warning('qpsk_rt_sync: 搜索迭代超限（%d 次），本块放弃并解锁', nIter);
        rx.locked = false;  rx.pend = zeros(0, 3);  rx.streak = 0;
        break
    end
    if ~isempty(rx.pend), break; end            % 有帧在等载荷：后面的先不动
    if rx.locked
        mPk = rx.pred + Lb - 1;                 % 预测的相关峰位置
        lo = mPk - w;  hi = mPk + w;
        if hi > kLast, break; end               % 窄窗还没全到：等下一块
        q = qi(max(lo, mStart)) : qi(hi);
        q = q(candLoose(q));
        if ~isempty(q)
            [~, o] = sort(ca(q), 'descend');  q = q(o);
            for qq = q(:).'
                [rx, F, hit] = localTry(rx, b0 + qq - 1, ca(qq), false);
                if hit, break; end
            end
            if hit
                rx = localLock(rx, F);
                if ~isempty(F)
                    frC{end+1} = F; %#ok<AGROW>
                    mFront = max(mFront, F.start + L);   % 解锁回开环时不得重复处理同一帧
                end
                continue
            end
        end
        % 窄窗落空 → 宽窗：预测峰之后到下一帧周期末（允许帧长变化 / 跳帧）
        lo2 = hi + 1;  hi2 = rx.pred + per + Lb - 2;
        if hi2 > kLast, break; end              % 宽窗未到齐
        q = qi(max(lo2, mStart)) : qi(hi2);
        q = q(candStrong(q));
        if ~isempty(q)
            [~, o] = sort(ca(q), 'descend');  q = q(o);
            for qq = q(:).'
                [rx, F, hit] = localTry(rx, b0 + qq - 1, ca(qq), true);
                if hit, break; end
            end
            if hit
                rx = localLock(rx, F);
                if ~isempty(F)
                    frC{end+1} = F; %#ok<AGROW>
                    mFront = max(mFront, F.start + L);   % 解锁回开环时不得重复处理同一帧
                end
                continue
            end
        end
        % 两级都没找到：记一次漏帧，预测位置前推一个帧周期
        rx.miss = rx.miss + 1;  rx.stat.nMiss = rx.stat.nMiss + 1;
        rx.pred = rx.pred + per;  rx.streak = 0;
        rx.msg = sprintf('no frame at predicted pos (miss #%d)...', rx.miss);
        if rx.miss >= 3
            rx.locked = false;  rx.miss = 0;  rx.msg = 'lost lock: full search...';
        end
    else
        % 开环全搜索：按时间升序逐个试强峰（避免捕获攒满的 0.5 s 内因最强峰靠后而跳过前面全部好帧）
        q = find(candStrong(1 : min(numel(ca), qi(kLast - Lb + 1))));
        q = q(b0 + q - 1 >= mFront);            % 只试搜索前沿之后的峰
        q = q(1:min(end, 20));                  % 每轮只试最靠前的 20 个峰（垃圾模式下限耗）
        hit = false;
        for qq = q(:).'
            [rx, F, hit] = localTry(rx, b0 + qq - 1, ca(qq), false);
            if hit, break; end
        end
        if ~hit, break; end
        rx = localLock(rx, F);
        if ~isempty(F)
            frC{end+1} = F; %#ok<AGROW>
            mFront = F.start + L;                    % 无论有效与否，前沿跳过整帧（防止同峰重试/死循环）
        end
    end
end

% ---- 4. 搜索前沿与缓冲裁剪 ----
if rx.locked
    rx.mDone = min(kLast, rx.pred + Lb - 2 - w);  % 下次从窄窗起点重新算相关
else
    rx.mDone = kLast;
end
keepFrom = rx.mDone - Lb + 2;
if ~isempty(rx.pend), keepFrom = min(keepFrom, rx.pend(1,1)); end
keepFrom = max(keepFrom, base);
if keepFrom > base
    rx.sym = rx.sym(keepFrom - base + 1 : end);
    rx.symBase = keepFrom;
end

% ---- 投票合成帧输出：仅在已确认逐帧复位编号模式下启用，且误码严格减少才输出 ----
if rx.nVote >= 2 && rx.nVote > rx.voteBuilt && rx.voteNErr > 0
    rx.voteBuilt = rx.nVote;
    Fv = localVoteBuild(rx);
    if Fv.valid && Fv.nErr < rx.voteNErr
        rx.voteNErr = Fv.nErr;
        rx.stat.nVoted = rx.stat.nVoted + 1;
        rx.validSeen = true;
        frC{end+1} = Fv; %#ok<AGROW>
    end
end
if ~isempty(frC), fr = [frC{:}]; end
end

%% ---------- 建立锁定（只在结构完好的帧上） ----------
function rx = localLock(rx, F)
if isempty(F), return; end                     % 等待载荷的帧：localTry 已置 provisional 锁
if F.valid
    rx.locked = true;  rx.miss = 0;
else
    rx.locked = false;                          % 结构损坏：不锁，继续开环搜索
end
end

%% ---------- 试一个候选峰：头校验 → 解码（载荷未到齐则挂起） ----------
function [rx, F, hit] = localTry(rx, m, h, resync)
% m 为相关峰位置（绝对，= 帧首 + Lb − 1）；hit = 该峰通过头校验
% 通过头校验的帧立即解码并计入统计；载荷未到齐的挂起（并临时锁定到它之后的位置）。
Lb = rx.Lb;  L = rx.prm.frameSize;  m0 = m - Lb + 1;
per = rx.perEst;  if isnan(per), per = L; end         % 帧周期（含帧间空闲符号）
sym = rx.sym;  base = rx.symBase;
F = qpsk_rt_frame(sym(m0-base+1 : min(m0-base+L, end)), rx.prm, rx.lastCnt);
hit = F.ok;
if ~hit, return; end
rx.pred = m0 + per;  rx.miss = 0;
if F.pending
    rx.pend(end+1, :) = [m0, F.rot, h]; %#ok<AGROW>   % 起点 / 旋转 / 峰高
    rx.locked = true;                           % 临时锁定：载荷到齐后若结构损坏则解锁
    F = [];
    return
end
[rx, F] = localAccept(rx, F, m0, h, resync);
end

%% ---------- 接受一帧：统计、编号连续性、连续无乱码计数 ----------
function [rx, F] = localAccept(rx, F, m0, h, resync)
prm = rx.prm;  st = rx.stat;
F.start = m0;  F.t = m0 / rx.P.Rsym;  F.h = h;  F.resync = resync;  F.idx = rx.nFr + 1;
F.nMsg = prm.nMsg;  F.dW = prm.digitW;
% 帧周期学习：仅在缓冲未满或每 20 帧做一次 O(N log N) 众数更新，避免稳态逐帧 O(100²)
if ~isnan(rx.lastM0)
    dP = m0 - rx.lastM0;
    if dP >= prm.frameSize
        rx.perList(end+1) = dP;
        if numel(rx.perList) > 100, rx.perList(1) = []; end
        nP = numel(rx.perList);
        if nP >= 3 && (nP <= 20 || mod(nP, 20) == 0)
            dS = sort(rx.perList);
            bestCnt = 0;  bestL = 1;  bestR = 1;  iL = 1;
            for iR = 1:nP
                while dS(iR) - dS(iL) > 4, iL = iL + 1; end
                if iR - iL + 1 > bestCnt
                    bestCnt = iR - iL + 1;  bestL = iL;  bestR = iR;
                end
            end
            if bestCnt >= 3
                rx.perEst = round(median(dS(bestL:bestR)));
            end
        end
    end
end
rx.lastM0 = m0;
% 编号连续性：发端计数器有两种形态——跨帧连续（每帧 +NMsg）或逐帧复位（每帧回到 0）。
% 取模环上的实际前进量 adv（折到 ±500 内）：adv==NMsg 或 adv==0 都视为"没漏帧"（gap=0）；
% adv 是 NMsg 整数倍且更大 → 中间漏了 adv/NMsg−1 帧；其余（负跳变/非整除）= 未知。
gap = -1;
if ~isnan(F.cnt) && ~isnan(rx.lastCnt)
    adv = mod(F.cnt - rx.lastCnt, 10^prm.digitW);
    if adv > 10^prm.digitW/2, adv = adv - 10^prm.digitW; end
    if adv == 0 || adv == prm.nMsg
        gap = 0;
    elseif adv > prm.nMsg && mod(adv, prm.nMsg) == 0
        gap = adv/prm.nMsg - 1;
    end
end
F.gap = gap;
F.cntMode = '+NMsg';
if ~isnan(F.cnt) && ~isnan(rx.lastCnt) && mod(F.cnt - rx.lastCnt, 10^prm.digitW) == 0
    F.cntMode = 'reset';
end
% 多帧明文投票（同频干扰对策）：仅在编号逐帧复位（reset）模式下启用——跨帧递增
% （+NMsg）模式下各帧编号不同，混投会人为制造假误码帧。
if strcmp(F.cntMode, 'reset') && F.icHit && ~isempty(F.pb) && numel(F.pb) == numel(rx.vote) && ...
        numel(prm.msg) >= 2 && strncmp(F.text, prm.msg, 2) && isfinite(F.ber)
    wV = max(0, 1 - 2*F.ber)^4;
    if wV > 0
        rx.vote = rx.vote + wV * (2*F.pb(:) - 1);
        rx.nVote = rx.nVote + 1;
    end
end
F.pb = [];                                      % 仅投票使用，用后即清避免帧拼接反复拷贝
rx.nFr = rx.nFr + 1;  st.nFr = st.nFr + 1;
if ~F.valid
    st.nInvalid = st.nInvalid + 1;  rx.streak = 0;
    rx.invalRun = rx.invalRun + 1;                 % 连续无效帧计数（错频点/协议不符时触发重捕）
elseif F.nErr == 0
    st.nClean = st.nClean + 1;
    if gap == 0, rx.streak = rx.streak + 1; else, rx.streak = 0; end
rx.invalRun = 0;
else
    st.nErr = st.nErr + 1;  rx.streak = 0;  rx.invalRun = 0;
end
if gap > 0, st.nGap = st.nGap + 1; end
if resync, st.nResync = st.nResync + 1; end
rx.maxStreak = max(rx.maxStreak, rx.streak);
if F.valid, rx.validSeen = true;  end   % 该协议下见过结构完好帧：不再因连续无效帧重捕
if F.valid, rx.lastCnt = F.cnt;  end   % 峰高基准用定标值固定不变：EMA 跟随会被低峰污染
rx.stat = st;
end

%% ---------- 投票合成：把多帧明文 bit 的加权多数票合成一个"虚拟帧" ----------
function Fv = localVoteBuild(rx)
% 多数票 → 文本 → 结构校验 → 编号候选 BER（与 qpsk_rt_frame 同法；每块至多一次，
% str2double 即可）。借空输入调用 qpsk_rt_frame 拿到字段齐全的缺省模板。
prm = rx.prm;  mL = prm.mL;  nMsg = prm.nMsg;  dW = prm.digitW;  nPay = numel(rx.vote);
Fv = qpsk_rt_frame(complex(zeros(0,1)), prm, rx.lastCnt);
pb = double(rx.vote > 0);  w7 = (2.^(6:-1:0)).';
Fv.ok = true;  Fv.nBit = nPay;  Fv.pb = pb;  Fv.icHit = true;
Fv.text = reshape(char(reshape(pb, 7, []).' * w7), 1, []);
nl = find(Fv.text == 10);
Fv.valid = numel(nl) == nMsg && isequal(nl(:), (mL*(1:nMsg)).');
if Fv.valid
    lines = reshape(Fv.text, mL, nMsg).';
    dig = lines(:, mL-dW : mL-1);  body = lines(:, 1:mL-dW-2);
    Fv.valid = all(dig(:) >= '0' & dig(:) <= '9') && all(lines(:, mL-dW-1) == ' ') ...
        && all(body(:) >= 32 & body(:) <= 126);
end
pred = mod(rx.lastCnt + nMsg, 10^dW);
c1 = str2double(Fv.text(mL-dW : mL-1));  c2 = str2double(Fv.text(2*mL-dW : 2*mL-1)) - 1;
cand = [c1, pred, c2, pred + nMsg, pred - nMsg, pred + 2*nMsg, 0];
cand = mod(cand(isfinite(cand)), 10^dW);  cand = cand([true, diff(cand) ~= 0]);
bestN = inf;  bestC = NaN;
for q = 1:numel(cand)
    nE = sum(pb ~= qpsk_rt_refbits(cand(q), prm));
    if nE < bestN, bestN = nE;  bestC = cand(q); end
    if bestN == 0, break; end
end
Fv.nErr = bestN;  Fv.ber = bestN / nPay;
if bestN / nPay <= 0.3, Fv.cnt = bestC; end
Fv.idx = rx.nFr + 1;  Fv.t = rx.lastM0 / rx.P.Rsym;  Fv.h = NaN;  Fv.resync = false;
Fv.start = NaN;  Fv.gap = 0;  Fv.cntMode = 'reset';  Fv.nMsg = nMsg;  Fv.dW = dW;
Fv.voted = true;  Fv.nVote = rx.nVote;
end
