function lines = qpsk_rt_lines(fr, opt)
%QPSK_RT_LINES 把一批新解出的帧变成显示/日志行（显示窗口与 decoded_rt.txt 共用）
%
%   lines = qpsk_rt_lines(fr, opt)
%
% 每帧先给一行分隔栏，再给报文各行。全部 ASCII 英文——MATLAB 图形窗口在部分系统上
% 显示不了中文，列表框里只放英文（控制台与 txt 同源，英文同样可读）。
% 分隔栏字段：帧号 / 信号时间 / 编号区间 / 误码 / 计数器连续性（reset=逐帧复位，
% continuous=跨帧连续，SKIP n=漏帧）。结构完好的帧文本原样列出，结构损坏的帧只给
% 一行 [invalid frame dropped] 说明而不刷乱码。
if nargin < 2, opt = struct('showText', true); end
lines = {};
for k = 1:numel(fr)
    F = fr(k);
    if ~F.valid
        lines{end+1} = sprintf('[invalid frame dropped]  #%d  t=%.3fs  header ok but payload struct broken (ber %.0f%%)', ...
            F.idx, F.t, 100*F.ber); %#ok<AGROW>
        continue
    end
    if isfield(F, 'dW'), dW = F.dW; else, dW = 3; end
    if isnan(F.cnt)
        idTxt = 'cnt ?-?';
    else
        idTxt = sprintf('cnt %0*d-%0*d', dW, F.cnt, dW, mod(F.cnt + F.nMsg - 1, 10^dW));
    end
    if F.nErr == 0, errTxt = 'BER=0'; else, errTxt = sprintf('%d bit errs', F.nErr); end
    if isfield(F, 'voted') && F.voted                      % 多帧投票合成帧（无帧号/无计数器连续性）
        lines{end+1} = sprintf('---- Voted frame (x%d)  t=%.3fs  %s  %s ----', ...
            F.nVote, F.t, idTxt, errTxt); %#ok<AGROW>
    else
        switch F.gap
            case 0
                if isfield(F, 'cntMode') && strcmp(F.cntMode, 'reset')
                    gapTxt = 'counter: reset';
                else
                    gapTxt = 'counter: continuous';
                end
            case -1, gapTxt = 'counter: unknown';
            otherwise, gapTxt = sprintf('SKIP %d frames', F.gap);
        end
        if F.resync, rsTxt = '  [resync]'; else, rsTxt = ''; end
        lines{end+1} = sprintf('---- Frame #%d  t=%.3fs  %s  %s  %s%s ----', ...
            F.idx, F.t, idTxt, errTxt, gapTxt, rsTxt); %#ok<AGROW>
    end
    if isfield(opt, 'showText') && ~opt.showText, continue; end
    tl = regexp(F.text, '\n', 'split');
    lines = [lines, tl(1:end-1)]; %#ok<AGROW>
end
end
