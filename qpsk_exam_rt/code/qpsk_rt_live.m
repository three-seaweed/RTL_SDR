function R = qpsk_rt_live(fc, varargin)
%QPSK_RT_LIVE 【实收实时解调】RTL-SDR 逐块采集 → qpsk_rt_step 流式解调 → 实时打印解码文本
%
%   R = qpsk_rt_live(fc, 'Name', Value, ...)
%
% fc 中心频率 [Hz]（必填）。名称-值参数：
%   'gain' 增益 dB（缺省 10）| 'ppm' dongle 频偏校正（缺省 34）| 'dur' 时长 s（缺省 20）
%   'fs' 采样率 Hz（缺省 2e6，须为符号率偶数倍：500k→4sps；2.4e6 对 500k 非法，
%        且会把 480 MHz 带外干扰混叠到 -600 kHz 贴近信号带）
%   'blkS' 处理块长 s（缺省 0.1 = 显示刷新 10 Hz）| 'msg' 已知口令（'' = 自动推断）
%   'view' 开显示窗口（缺省 true；批处理/无桌面时自动关闭）
%   'cma'  开启 7 抽头盲 CMA 均衡（缺省 false；对抗多径频选衰落）
%   'out'  产出目录（缺省 results\rt_live_<fc>MHz_<时间戳>；'' = 不存盘）
% 实时行为：采集与解调逐块交替进行（不解调整段再打印），每块新解出的帧立即打印
%   分隔栏 + 报文行；无信号提示、电平提示与静态版一致。停止：显示窗口"停止"按钮
%   或 Ctrl+C（批处理跑满 dur 自动结束）。
opt = struct('gain', 20, 'ppm', 37, 'dur', 20, 'fs', 2e6, 'blkS', 0.1, 'msg', '', ...
    'view', true, 'cma', false, 'out', '*');
for k = 1:2:numel(varargin)
    if ~isfield(opt, lower(varargin{k})), error('qpsk_rt_live: 未知参数 ''%s''', varargin{k}); end
    opt.(lower(varargin{k})) = varargin{k+1};
end
if opt.view && ~usejava('desktop'), opt.view = false; end   % 批处理模式不开窗口
if strcmp(opt.out, '*')
    opt.out = fullfile('results', sprintf('rt_live_%.4gMHz_%s', fc/1e6, datestr(now, 'yyyymmdd_HHMMSS'))); %#ok<DATSTR>
end

frameLen = round(opt.blkS * opt.fs);
rx = qpsk_rt_init(opt.fs, struct('Rsym', [], 'Message', opt.msg, 'BlkS', opt.blkS, 'Cma', opt.cma));
fprintf('[rt-live] fc=%.4g MHz  Fs=%.4g  增益 %d dB  ppm=%d  时长 %g s  块长 %d 样本（%.0f ms）\n', ...
    fc/1e6, opt.fs, opt.gain, opt.ppm, opt.dur, frameLen, 1e3*opt.blkS);
sdr = comm.SDRRTLReceiver( ...
    'CenterFrequency', fc, 'SampleRate', opt.fs, ...
    'EnableTunerAGC', false, 'TunerGain', opt.gain, ...
    'FrequencyCorrection', opt.ppm, 'OutputDataType', 'double', ...
    'SamplesPerFrame', frameLen);
cOb = onCleanup(@() release(sdr));                 % 出错/中断也释放 dongle（RTL 独占设备） %#ok<NASGU>

setappdata(groot, 'qpsk_rt_stop', false);
V = [];  frames = [];  fid = -1;
if ~isempty(opt.out)
    if ~isfolder(opt.out), mkdir(opt.out); end
    fid = fopen(fullfile(opt.out, 'decoded_rt.txt'), 'w');
end
peakAll = 0;  wall0 = tic;  acqWall = NaN;  firstFrameWall = NaN;  tStep = [];  iFirstBlk = 0;
nB = round(opt.dur * opt.fs / frameLen);
for b = 1:nB
    xb = sdr();
    peakAll = max(peakAll, max(abs(xb)));
    t0 = tic;  [rx, fr] = qpsk_rt_step(rx, xb);  tStep(b) = toc(t0); %#ok<AGROW>
    if isnan(acqWall) && ~strcmp(rx.state, 'ACQ'), acqWall = toc(wall0); end
    if ~isempty(fr)
        frames = [frames, fr]; %#ok<AGROW>
        ln = qpsk_rt_lines(fr);
        fprintf('%s\n', ln{:});
        if fid > 0, fprintf(fid, '%s\n', ln{:}); end
        if isnan(firstFrameWall), firstFrameWall = toc(wall0);  iFirstBlk = b; end
    end
    if opt.view
        V = qpsk_rt_view(V, rx, fr, xb, struct());
        if V.stop, fprintf('[rt-live] 用户停止（%.1f s）\n', rx.t); break; end
    end
    if b == 10 && peakAll < 0.02
        fprintf('[rt-live] 注意：前 1 s 峰值仅 %.3f——信号弱或频点不对，继续尝试…\n', peakAll);
    end
end
release(sdr);
if fid > 0, fclose(fid); end
R = struct('rx', rx, 'frames', frames, 'tStep', tStep, 'acqWall', acqWall, ...
    'firstFrameWall', firstFrameWall, 'iFirstBlk', iFirstBlk, 'V', V, 'out', opt.out, ...
    'Fs', opt.fs, 'fc', fc, 'opt', opt, 'peak', peakAll, 'wall', toc(wall0));

st = rx.stat;  pt = tStep(max(2, iFirstBlk+1):end);
fprintf('\n════════ 实时解调摘要（%.1f s 信号，墙钟 %.1f s）════════\n', rx.t, toc(wall0));
if ~isempty(rx.prm)
    fprintf('帧长 %d 符号，%d 条/帧，口令 ''%s''\n', rx.prm.frameSize, rx.prm.nMsg, rx.prm.msg);
end
fprintf('解出 %d 帧：干净 %d / 误码 %d / 丢弃无效 %d / 漏帧 %d / 重同步 %d\n', ...
    st.nFr, st.nClean, st.nErr, st.nInvalid, st.nMiss, st.nResync);
fprintf('投票合成帧输出 %d 次（多帧明文加权投票，抗同频干扰）\n', st.nVoted);
fprintf('连续无乱码最长 %d 帧；定标墙钟 %.2f s，首帧墙钟 %.2f s\n', rx.maxStreak, acqWall, firstFrameWall);
if ~isempty(pt)
    fprintf('块处理 均值 %.1f / 中位 %.1f / 最大 %.1f ms（块长 %.0f ms）%s\n', ...
        1e3*mean(pt), 1e3*median(pt), 1e3*max(pt), 1e3*rx.blkLen/opt.fs, ...
        tern(max(pt) < rx.blkLen/opt.fs, '—— 实时跟上', '—— 有超时块'));
end
fprintf('峰值 %.3f（>0.95 建议降增益，<0.05 建议升增益）\n', peakAll);
if ~strcmp(opt.out, '') && ~isempty(opt.out)
    qpsk_rt_save(R, struct('title', sprintf('实收实时解调 fc=%.4g MHz', fc/1e6), 'fc', fc));
    fprintf('产出已存 %s\n', opt.out);
end
disp('=== qpsk_rt_live done ===');
end

function s = tern(c, a, b)
if c, s = a; else, s = b; end
end
