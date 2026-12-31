function R = qpsk_rt_stream(x, Fs, opt)
%QPSK_RT_STREAM 把整段样本按定长块喂给实时接收机（仿真 / 录制回放共用），可按实时节奏推进
%
%   R = qpsk_rt_stream(x, Fs, opt)
%
% opt 字段（均可缺省）：.blkS 块长 s | .tacq 捕获缓存 s | .rs 已知符号率 | .msg 已知口令
%   .beta / .span | .cma 开 7 抽头盲 CMA 均衡 | .fsOut 离线有理重采样目标 Fs [Hz]
%   .view 开显示窗口 | .pace 按实时节奏 pause（演示用）| .verbose 每帧打印分隔栏
%   .out 产出目录（'' = 不存盘）| .stopSec 提前停止 [s] | .lines / .specEvery 显示参数
% R：.rx 最终状态 | .frames 全部帧 | .lines 显示行 | .tStep/.tView 每块耗时 s
%    .acqWall 捕获完成墙钟 s | .firstFrameWall 首帧出现墙钟 s | .iFirstBlk 首帧所在块号 | .V 显示句柄 | .out 产出目录
if nargin < 3, opt = struct(); end
d = struct('blkS', 0.1, 'tacq', 0.5, 'rs', [], 'msg', '', 'beta', 0.5, 'span', 10, ...
    'cma', false, 'fsOut', [], 'view', false, 'pace', false, 'verbose', false, ...
    'out', '', 'stopSec', 0, 'lines', 600, 'specEvery', 3);
fn = fieldnames(d);
for k = 1:numel(fn)
    if ~isfield(opt, fn{k}), opt.(fn{k}) = d.(fn{k}); end
end
if ~isempty(opt.fsOut) && abs(opt.fsOut - Fs) > 1e-3
    [pR, qR] = rat(opt.fsOut / Fs, 1e-6);
    x = resample(double(x(:)), pR, qR);
    Fs = opt.fsOut;
end
P = struct('Rsym', opt.rs, 'Message', opt.msg, 'Beta', opt.beta, 'Span', opt.span, ...
    'BlkS', opt.blkS, 'Tacq', opt.tacq, 'Verbose', opt.verbose, 'Cma', opt.cma);
rx = qpsk_rt_init(Fs, P);
setappdata(groot, 'qpsk_rt_stop', false);
V = [];  frames = [];  lines = {};  tStep = [];  tView = [];
wall0 = tic;  acqWall = NaN;  firstFrameWall = NaN;  iFirstBlk = 0;
fid = -1;
if ~isempty(opt.out)
    if ~isfolder(opt.out), mkdir(opt.out); end
    fid = fopen(fullfile(opt.out, 'decoded_rt.txt'), 'w');
end
nB = floor(numel(x)/rx.blkLen);
for b = 1:nB
    xb = x((b-1)*rx.blkLen + (1:rx.blkLen));
    t0 = tic;  [rx, fr] = qpsk_rt_step(rx, xb);  tStep(b) = toc(t0); %#ok<AGROW>
    if isnan(acqWall) && ~strcmp(rx.state, 'ACQ'), acqWall = toc(wall0); end
    if ~isempty(fr)
        frames = [frames, fr]; %#ok<AGROW>
        ln = qpsk_rt_lines(fr);
        lines = [lines, ln]; %#ok<AGROW>
        if fid > 0, fprintf(fid, '%s\n', ln{:}); end
        if isnan(firstFrameWall), firstFrameWall = toc(wall0);  iFirstBlk = b; end
        if opt.verbose
            isSep = strncmp(ln, '──', 2) | strncmp(ln, '[丢弃', 4);
            fprintf('%s\n', ln(isSep));
        end
    end
    if opt.view
        t1 = tic;  V = qpsk_rt_view(V, rx, fr, xb, opt);  tView(b) = toc(t1); %#ok<AGROW>
        if V.stop, break; end
    end
    if opt.pace && b < nB
        dt = rx.blkLen/Fs - (tStep(b) + getopt(tView, b));
        if dt > 0, pause(dt); end
    end
    if opt.stopSec > 0 && rx.t >= opt.stopSec, break; end
end
if fid > 0, fclose(fid); end
R = struct('rx', rx, 'frames', frames, 'lines', {lines}, 'tStep', tStep, 'tView', tView, ...
    'acqWall', acqWall, 'firstFrameWall', firstFrameWall, 'iFirstBlk', iFirstBlk, 'V', V, 'out', opt.out, 'Fs', Fs, 'opt', opt);
end

function v = getopt(t, k)
if numel(t) >= k, v = t(k); else, v = 0; end
end
