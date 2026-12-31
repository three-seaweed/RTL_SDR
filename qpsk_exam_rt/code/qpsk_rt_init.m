function rx = qpsk_rt_init(Fs, P)
%QPSK_RT_INIT 实时接收机状态初始化（与 qpsk_rt_step 配套）
%
%   rx = qpsk_rt_init(Fs, P)
%
% Fs 采样率 [Hz]；P 为参数结构体，可缺省字段：
%   Rsym     符号率 [Hz]，[] = 捕获阶段由占用带宽 + 包络谱线自动推定（缺省 []）
%   Beta     滚降系数（缺省 0.5）      Span  RRC 匹配滤波跨度符号数（缺省 10）
%   BlkS     每个采样块时长 [s]（缺省 0.1；显示刷新率 = 1/BlkS）
%   Tacq     首次捕获缓存时长 [s]（缺省 0.5；定标失败自动加倍重试，上限 TacqMax）
%   TacqMax  捕获缓存上限 [s]（缺省 3；超过仍定标不出 → 判定无信号/协议不符，重新捕获）
%   Message  已知口令（'' = 自动推断，缺省 ''）
%   Verbose  打印过程日志（缺省 false）
%
% 之后反复调用 [rx, fr] = qpsk_rt_step(rx, xBlk) 逐块处理。
% 状态机：ACQ（攒原始样本）→ CALIB（链路已建、攒符号定标）→ RUN（逐帧解码）；
%        无信号/定标失败回到 ACQ 周期重试。
%
% 实时链与静态版 qpsk_rx_process 的区别（全部前馈、无环路、无收敛暂态）：
%   去直流+增益归一 → 粗频偏补偿 → RRC 匹配滤波（N 样本/符号）
%   → O&M 前馈定时（|y|² 符号率谱线相位，每 10 ms 一个子块，线性拟合定时相位+钟差）
%   → 三次插值到 1 样本/符号 → 判决引导载波相位轨迹（子块四重圆周均值 + 解卷绕 + 平滑）
%   → Barker 相关逐帧再同步 → 头校验/结构校验门限 → 解扰 → ASCII → BER
if nargin < 2, P = struct(); end
d = struct('Rsym', [], 'Beta', 0.5, 'Span', 10, 'BlkS', 0.1, 'Tacq', 0.5, 'TacqMax', 3, ...
    'Message', '', 'Verbose', false, 'Cma', false);
fn = fieldnames(d);
for k = 1:numel(fn)
    if ~isfield(P, fn{k}), P.(fn{k}) = d.(fn{k}); end
end

rx = struct();
rx.Fs = Fs;  rx.P = P;  rx.blkLen = round(P.BlkS * Fs);
rx.barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];  rx.Lb = 13;
rx.gBits = [0 0; 0 1; 1 1; 1 0];
rx.state = 'ACQ';  rx.msg = 'ACQ: buffering first segment...';
rx.acq = complex(zeros(0,1));           % 捕获缓存（原始样本）
rx.pre = complex(zeros(0,1));           % 缓存过链后不足一块的零头
rx.n = 0;  rx.t = 0;                    % 已喂入样本数 / 对应信号时间
rx.cfo = 0;                             % 粗频偏 [Hz]（在抽取后按绝对采样序号补偿，无需相位累加器）
rx.emaP = [];  rx.thrSig = 0;  rx.sigOn = true;  rx.sigPrev = true;
rx.hFir = [];  rx.hp = {};  rx.zp = {};  rx.yTail = {};  rx.firstBlk = true;   % 多相匹配滤波
rx.N = 0;  rx.d = 0;  rx.nFull = 0;
rx.yPre = complex(zeros(0,1));  rx.mAbs = 0;  rx.kNext = 0;
rx.tim = struct('phi0', 0, 'eps', 0, 'Ls', 0, 'ok', false);
rx.car = struct('w', 0, 'ok', false, 'hasLast', false, 'thLast', 0, ...
    'carry', complex(zeros(0,1)), 'sLeft', complex(zeros(0,1)), ...
    'kCar', 0, 'kOut', 0, 'Wcands', [17 65 257], 'bestW', 65, 'fRes', NaN);
w0 = zeros(7, 1);  w0(4) = 1;
rx.cma = struct('en', P.Cma, 'L', 7, 'B', 32, 'mu', 3e-3, 'w', w0, 'w0', w0, ...
    'tail', complex(zeros(0,1)));
rx.sym = complex(zeros(0,1));  rx.symBase = 1;
rx.mDone = 0;                           % 相关峰已搜索到的绝对符号位置
rx.pend = zeros(0, 3);                  % 等待载荷到齐的帧（绝对起点, 旋转索引）
rx.pred = 0;  rx.locked = false;  rx.miss = 0;  rx.lastCnt = NaN;  rx.hRef = [];
rx.perEst = NaN;  rx.lastM0 = NaN;  rx.perList = [];   % 帧周期估计 / 上一帧起点 / 起点差缓冲（周期学习用）
rx.vote = zeros(0,1);  rx.nVote = 0;  rx.voteNErr = inf;  rx.voteBuilt = 0;  % 多帧明文投票（抗同频干扰）
rx.validSeen = false;                       % 当前协议下见过结构完好帧（之后不再因连续无效帧重捕）
rx.prm = [];                            % 协议参数（定标结果）
rx.calNext = 0;  rx.calTries = 0;
rx.nFr = 0;  rx.streak = 0;  rx.maxStreak = 0;  rx.invalRun = 0;
rx.stat = struct('nBlk', 0, 'nFr', 0, 'nClean', 0, 'nErr', 0, 'nInvalid', 0, 'nMiss', 0, ...
    'nResync', 0, 'nGap', 0, 'nVoted', 0, 'procT', []);
rx.spec = [];  rx.acqInfo = [];
rx.frNew = [];
                         % 诊断计数：窄窗命中/宽窗命中/开环命中/窄窗未到齐/宽窗未到齐
rx.disp = struct('v', complex(zeros(0,1)), 'sTim', complex(zeros(0,1)));   % 显示缓存：载波后 / 定时后符号
end
