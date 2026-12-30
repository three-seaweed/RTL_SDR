function [rx, fr] = qpsk_rt_sync(rx)
%QPSK_RT_SYNC 帧同步与逐帧解码（每块新符号到齐后调用）
%
%   [rx, fr] = qpsk_rt_sync(rx)
%
% 两级搜索：
%   锁定时先在预测位置 ±4 符号的窄窗找 Barker 峰（载荷里的假头几乎不可能落进窄窗）；
%   窄窗落空再在"预测位置之后到下一帧周期末"宽窗找（允许帧长变化 / 跳帧），仍过双重门限；
%   连续 3 帧落空才退回开环全搜索（新区域内所有强峰按位置逐个试）。
% 每帧独立用前导相位校正，帧间不累积漂移；只有头校验通过且报文结构完好的帧才作为文本输出。
prm = rx.prm;  Lb = rx.Lb;  L = prm.frameSize;  w = 4;
sym = rx.sym;  base = rx.symBase;  kLast = base + numel(sym) - 1;
fr = [];

% ---- 1. 载荷到齐的等待帧：补解码 ----
if ~isempty(rx.pend)
    done = (rx.pend(:,1) + L - 1) <= kLast;
    for q = find(done).'
        m0 = rx.pend(q,1);
        F = qpsk_rt_frame(sym(m0-base+1 : m0-base+L), prm, rx.lastCnt);
        [rx, F] = localAccept(rx, F, m0, rx.pend(q,3), false);
        if ~F.valid, rx.locked = false;  rx.miss = 0; end   % 临时锁定的帧结构损坏：解锁重搜
        fr = [fr, F]; %#ok<AGROW>
    end
    rx.pend(done, :) = [];
    if ~isempty(rx.pend)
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
                if ~isempty(F), fr = [fr, F]; end %#ok<AGROW>
                continue
            end
        end
        % 窄窗落空 → 宽窗：预测峰之后到下一帧周期末（允许帧长变化 / 跳帧）
        lo2 = hi + 1;  hi2 = rx.pred + L + Lb - 2;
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
                if ~isempty(F), fr = [fr, F]; end %#ok<AGROW>
                continue
            end
        end
        % 两级都没找到：记一次漏帧，预测位置前推一个帧周期
        rx.miss = rx.miss + 1;  rx.stat.nMiss = rx.stat.nMiss + 1;
        rx.pred = rx.pred + L;  rx.streak = 0;
        rx.msg = sprintf('no frame at predicted pos (miss #%d)...', rx.miss);
        if rx.miss >= 3
            rx.locked = false;  rx.miss = 0;  rx.msg = 'lost lock: full search...';
        end
    else
        % 开环全搜索：新区域内所有强峰（帧头必须完整落在缓冲内），按位置逐个试；
        % 只有结构完好的帧才建立锁定（假峰偶然通过 13 位头校验时会被结构校验挡住）
        q = find(candStrong(1 : min(numel(ca), qi(kLast - Lb + 1))));
        q = q(b0 + q - 1 >= mFront);            % 只试搜索前沿之后的峰
        [~, o] = sort(ca(q), 'descend');  q = q(o);
        q = q(1:min(end, 20));                  % 每轮只试最强的 20 个峰（垃圾模式下限耗）
        hit = false;
        for qq = q(:).'
            [rx, F, hit] = localTry(rx, b0 + qq - 1, ca(qq), false);
            if hit, break; end
        end
        if ~hit, break; end
        rx = localLock(rx, F);
        if ~isempty(F)
            fr = [fr, F]; %#ok<AGROW>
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
sym = rx.sym;  base = rx.symBase;
F = qpsk_rt_frame(sym(m0-base+1 : min(m0-base+L, end)), rx.prm, rx.lastCnt);
hit = F.ok;
if ~hit, return; end
rx.pred = m0 + L;  rx.miss = 0;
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
F.cntMode = '+NMsg';  if ~isnan(F.cnt) && ~isnan(rx.lastCnt) && mod(F.cnt - rx.lastCnt, 10^prm.digitW) == 0, F.cntMode = 'reset'; end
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
if F.valid, rx.lastCnt = F.cnt;  end   % 峰高基准用定标值固定不变：EMA 跟随会被低峰污染
rx.stat = st;
end
