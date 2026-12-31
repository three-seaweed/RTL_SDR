function rx = qpsk_rt_reset(rx, msgStr)
%QPSK_RT_RESET 全链复位到 ACQ（保留 Fs/块长等配置；丢掉链路状态与符号缓冲）
%   rx = qpsk_rt_reset(rx, msgStr)     连续无效帧（错频点/协议不符）或定标失败时调用
rx.state = 'ACQ';  rx.msg = msgStr;
rx.acq = complex(zeros(0,1));  rx.pre = complex(zeros(0,1));
rx.sym = complex(zeros(0,1));  rx.yPre = complex(zeros(0,1));
rx.mAbs = 0;  rx.kNext = 0;  rx.mDone = 0;  rx.nFull = 0;
for p = 1:numel(rx.zp), rx.zp{p}(:) = 0;  rx.yTail{p} = zeros(0,1); end
rx.firstBlk = true;
rx.car.carry = complex(zeros(0,1));  rx.car.sLeft = complex(zeros(0,1));
rx.car.ok = false;  rx.car.hasLast = false;
rx.tim.ok = false;  rx.tim.eps = 0;  rx.tim.phi0 = 0;
rx.cma.w = rx.cma.w0;  rx.cma.tail = complex(zeros(0,1));
rx.locked = false;  rx.pend = zeros(0, 3);  rx.miss = 0;  rx.invalRun = 0;
rx.lastM0 = NaN;  rx.perList = [];   % 符号流已断：帧周期学习的上一起点/缓冲作废
rx.validSeen = false;
rx.calTries = 0;  rx.calNext = 0;
end
