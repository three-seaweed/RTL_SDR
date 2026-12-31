function rx = qpsk_rt_lock(rx)
%QPSK_RT_LOCK 在当前符号缓冲上做定标（qpsk_rt_calib），成功则进入 RUN 逐帧解码
%   rx = qpsk_rt_lock(rx)     失败：再攒一倍符号重试；攒到 TacqMax 仍失败 → 回 ACQ 重新捕获
C = qpsk_rt_calib(rx.sym, rx);
rx.calTries = rx.calTries + 1;
if rx.P.Verbose
    fprintf('[rt] 定标尝试 %d（%d 符号）：%s\n', rx.calTries, numel(rx.sym), C.info);
end
if C.ok
    rx.prm = struct('frameSize', C.frameSize, 'nMsg', C.nMsg, 'msg', C.msg, 'mL', C.mL, ...
        'digitW', C.digitW, 'icBest', C.icBest, 'Lb', rx.Lb, 'barker', rx.barker, 'gBits', rx.gBits);
    rx.hRef = C.hMed;
    rx.locked = false;  rx.miss = 0;               % 开环起步：定标期间攒下的帧从缓冲起点按序解出
    rx.perEst = C.period;  rx.lastM0 = NaN;  rx.perList = [];   % 帧周期（定标峰间距众数，可远大于帧长——483 MHz 实收 489/2988）
    rx.vote = zeros(C.nMsg*C.mL*7, 1);  rx.nVote = 0;  rx.voteNErr = inf;  rx.voteBuilt = 0;
    rx.validSeen = false;
    rx.mDone = rx.symBase + C.frameSize - 1;      % 最初一帧长内含滤波器起始暂态，跳过
    rx.state = 'RUN';
    rx.msg = sprintf('locked: frame %d sym, %d msg/fr, pwd %s', C.frameSize, C.nMsg, C.msg);
    if ~isempty(rx.P.Message) && ~strcmp(rx.P.Message, C.msg)
        rx.msg = sprintf('warn: given pwd %s != actual %s, using actual', rx.P.Message, C.msg);
    end
    return
end
if numel(rx.sym) >= round(rx.P.TacqMax * rx.P.Rsym)
    rx.msg = sprintf('calib failed (%s): reacquiring...', C.info);
    if rx.P.Verbose, fprintf('[rt] %s\n', rx.msg); end
    rx.state = 'ACQ';  rx.acq = complex(zeros(0,1));  rx.pre = complex(zeros(0,1));
    rx.sym = complex(zeros(0,1));  rx.yPre = complex(zeros(0,1));  rx.mAbs = 0;  rx.kNext = 0;
    for p = 1:numel(rx.zp), rx.zp{p}(:) = 0;  rx.yTail{p} = zeros(0,1); end
    rx.firstBlk = true;  rx.nFull = 0;
    rx.car.carry = complex(zeros(0,1));  rx.car.sLeft = complex(zeros(0,1));
    rx.car.ok = false;  rx.car.hasLast = false;
    rx.tim.ok = false;  rx.tim.eps = 0;  rx.tim.phi0 = 0;
    rx.cma.w = rx.cma.w0;  rx.cma.tail = complex(zeros(0,1));
    rx.calTries = 0;  rx.lastM0 = NaN;
    return
end
rx.calNext = 2*numel(rx.sym);
rx.msg = sprintf('ACQ: calib pending (%s), buffering...', C.info);
end
