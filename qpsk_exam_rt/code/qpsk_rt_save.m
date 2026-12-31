function outs = qpsk_rt_save(R, meta)
%QPSK_RT_SAVE 实时运行产出：summary.txt + frames.mat + 窗口截图/星座/频谱 PNG
%   outs = qpsk_rt_save(R, meta)   meta：.title 标题 | .fc 频点 | .matFile 录制路径
if isempty(R.out), outs = struct();  return; end
rx = R.rx;  st = rx.stat;  ai = rx.acqInfo;
if ~isfolder(R.out), mkdir(R.out); end
fid = fopen(fullfile(R.out, 'summary.txt'), 'w');
fprintf(fid, '%s\n', getopt(meta, 'title', 'QPSK 实时解调'));
fprintf(fid, '信号时长=%.2f s  Fs=%.6g  块长=%.0f ms  捕获完成墙钟=%.2f s  首帧墙钟=%.2f s\n', ...
    rx.t, R.Fs, 1e3*rx.blkLen/R.Fs, R.acqWall, R.firstFrameWall);
if ~isempty(ai)
    fprintf(fid, '中心偏移=%+.2f Hz  占用带宽=%.1f kHz  3dB=%.1f kHz  6dB=%.1f kHz  成形=%s（滚降沿 %.1f dB）\n', ...
        ai.center, ai.occBW/1e3, ai.bw3/1e3, ai.bw6/1e3, ai.pulse, ai.rolloffDb);
    fprintf(fid, '符号率=%g Baud（谱线 %.3f kHz，显著度 %.0f dB）  sps=%d  粗频偏=%+.2f Hz\n', ...
        ai.Rsym, ai.RsLine/1e3, ai.RsLineDb, ai.sps, ai.cfo4);
end
if ~isempty(rx.prm)
    fprintf(fid, '帧长=%d 符号  每帧=%d 条  口令=%s  编号位数=%d  解扰初相=[%s]\n', ...
        rx.prm.frameSize, rx.prm.nMsg, rx.prm.msg, rx.prm.digitW, num2str(rx.prm.icBest));
end
pt = R.tStep(max(2, R.iFirstBlk+1):end);
fprintf(fid, '解码帧数=%d  干净=%d  误码=%d  丢弃无效=%d  漏帧=%d  重同步=%d  连续无乱码最长=%d\n', ...
    st.nFr, st.nClean, st.nErr, st.nInvalid, st.nMiss, st.nResync, rx.maxStreak);
fprintf(fid, '每块处理时间：均值 %.1f ms  中位 %.1f ms  最大 %.1f ms（块长 %.0f ms）\n', ...
    1e3*mean(pt), 1e3*median(pt), 1e3*max(pt), 1e3*rx.blkLen/R.Fs);
fclose(fid);
frames = R.frames;  %#ok<NASGU>
save(fullfile(R.out, 'frames.mat'), 'frames', 'rx', '-v7.3');

outs = struct('summary', fullfile(R.out, 'summary.txt'), 'decoded', fullfile(R.out, 'decoded_rt.txt'), ...
    'window', '', 'const', '', 'spec', '');
% 窗口截图（需要可见窗口；批处理模式尝试 exportapp，失败则跳过）
if ~isempty(R.V) && ishandle(R.V.fig)
    try
        exportapp(R.V.fig, fullfile(R.out, 'rt_window.png'));
        outs.window = fullfile(R.out, 'rt_window.png');
    catch
    end
    try
        fig = figure('Visible', 'off', 'Position', [60 60 560 520]);
        copyobj(allchild(R.V.axC), fig); axis(fig, 'square');
        title('星座（最新一帧）'); print(fig, '-dpng', '-r110', fullfile(R.out, 'rt_const.png'));
        close(fig);  outs.const = fullfile(R.out, 'rt_const.png');
    catch
    end
    try
        fig = figure('Visible', 'off', 'Position', [60 60 900 460]);
        copyobj(allchild(R.V.axS), fig); box on; grid on;
        xlabel('相对调谐中心频率 (kHz)'); ylabel('PSD (dB)'); title('接收功率谱');
        print(fig, '-dpng', '-r110', fullfile(R.out, 'rt_spectrum.png'));
        close(fig);  outs.spec = fullfile(R.out, 'rt_spectrum.png');
    catch
    end
end
end

function v = getopt(s, f, d)
if isstruct(s) && isfield(s, f) && ~isempty(s.(f)), v = s.(f); else, v = d; end
end
