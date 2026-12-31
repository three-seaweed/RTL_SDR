function [rx, fr] = qpsk_rt_step(rx, x)
%QPSK_RT_STEP 实时接收机处理一个采样块，返回本块新解出的帧
%
%   [rx, fr] = qpsk_rt_step(rx, xBlk)
%
% xBlk 为原始复样本块（长度 = rx.blkLen）。fr 为结构体数组（可能为空），字段：
%   .t     帧首对应的信号时间 [s]      .start 帧首绝对符号序号
%   .cnt   本帧起始编号                 .text  报文文本（NMsg 行，含换行）
%   .ber/.nErr  载荷误码率 / 误 bit 数   .valid 报文结构是否完好（换行/空格/数字位置）
%   .gap   相对上一帧跳过的帧数（0 = 编号连续，-1 = 未知）
%   .rot   前导旋转索引（1/2）          .h     相关峰高   .resync 是否偏离预测位置
% 门限约定：只有通过 Barker 头校验且 .valid 的帧才把文本送显示；.valid 为假的帧只计数
% （rx.stat.nInvalid），不把乱码刷到窗口里。
t0 = tic;
x = x(:);
if ~isempty(rx.pre), x = [rx.pre; x];  rx.pre = complex(zeros(0,1)); end
rx.n = rx.n + numel(x);  rx.t = rx.n / rx.Fs;
rx.stat.nBlk = rx.stat.nBlk + 1;

switch rx.state
    case 'ACQ'                                    % 攒原始样本 → 捕获
        rx.acq = [rx.acq; x]; %#ok<AGROW>
        if numel(rx.acq) >= round(rx.P.Tacq * rx.Fs)
            rx = qpsk_rt_acquire(rx);
        end
    case 'CALIB'                                  % 链路已建：过链 + 攒符号定标
        rx = qpsk_rt_runblk(rx, x, false);
        if numel(rx.sym) >= rx.calNext
            rx = qpsk_rt_lock(rx);
        end
    case 'RUN'                                    % 逐块过链 + 逐帧解码
        [rx, frNew] = qpsk_rt_runblk(rx, x, true);
        rx.frNew = [rx.frNew, frNew];
        if rx.invalRun >= 20 && ~rx.validSeen      % 连续无效帧且从未见过结构完好帧：定标锁到垃圾结构（错频点/协议不符）
            rx = qpsk_rt_reset(rx, 'decode garbage 20+ frames: re-acquiring (check fc!)');
        end
end
fr = rx.frNew;  rx.frNew = [];
rx.stat.procT(end+1) = toc(t0);
if numel(rx.stat.procT) > 400, rx.stat.procT(1) = []; end
end
