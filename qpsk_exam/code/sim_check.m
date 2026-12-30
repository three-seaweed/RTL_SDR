function out = sim_check(durS, esn0Db, verbose)
%SIM_CHECK 无硬件回归：按考核协议合成 QPSK 基带信号 → 过一遍 qpsk_rx_process
% 用法：
%   out = sim_check            % 默认每档 6 s、Es/N0 = 20 dB
%   out = sim_check(10)        % 每档 10 s（更长 = 更多帧，更慢）
%   out = sim_check(6, 14)     % 降低 Es/N0 看解码余量
%   out = sim_check(6, 20, true)  % 打印接收链过程日志
% 覆盖三档：
%   基础版 200 kBaud @ 2.4 MS/s（12 样本/符号）、提高版 300 kBaud @ 2.4 MS/s（8 样本/符号），
%   以及 RC 成形对照（验证"3dB 带宽 ÷ 符号率"的 RC/RRC 判别阈值）。
% 合成模型见 qpsk_tx_sim；检查项：符号率推定、成形判别、帧长（与真值）、口令、
% 最佳 BER=0、真帧检出率 ≥ 90%、检出的真帧无零星误码（假帧 = 载荷里偶然像 Barker 的假峰，只报告）。
% 输出：out.ok（总判定）、out.cases（每档明细）。
if nargin < 1 || isempty(durS),   durS = 6;   end
if nargin < 2 || isempty(esn0Db), esn0Db = 20; end
if nargin < 3 || isempty(verbose), verbose = false; end   % true = 打印接收链过程日志
RRC = 'Square root';  RC = 'Normal';          % comm.RaisedCosineTransmitFilter 的 Shape 取值
cases = {
%   名称            Rsym    Fs      NMsg  口令               解扰初相      成形  验解码
    '基础版 200k',  200e3,  2.4e6,  40,  'Merry Christmas!', [0 0 0 0], RRC, true;
    '提高版 300k',  300e3,  2.4e6,  30,  '20261229',         [1 0 0 0], RRC, true;
    'RC 对照 300k', 300e3,  2.4e6,  30,  '20261229',         [0 0 0 0], RC,  false;
};
fprintf('=== sim_check：每档 %g s，Es/N0 = %g dB ===\n', durS, esn0Db);
out = struct('ok', true, 'cases', {{}});
for c = 1:size(cases, 1)
    C = cases(c, :);
    [x, truth] = qpsk_tx_sim(C{2}, C{3}, C{4}, C{5}, C{6}, C{7}, durS, esn0Db);
    R = qpsk_rx_process(x, C{3}, struct('Verbose', verbose));
    tagExp = 'RC'; if strcmp(C{7}, RRC), tagExp = 'RRC'; end
    chk = struct('Rsym',  abs(R.Rsym - C{2}) < 1, ...
                 'pulse', strcmp(R.pulseTag, tagExp));
    nFr = NaN; lockPct = NaN; berBest = NaN;
    if C{8}
        bers = [R.frames.berMask];
        nFr = numel(bers);  lockPct = 100*mean(bers == 0);  berBest = R.berBest;
        nExpect = floor(durS * C{2} / truth.frameSize);          % 时长内应有的真帧数
        chk.frameSize = R.frameSize == truth.frameSize;
        chk.msg       = strcmp(R.detectedMsg, C{5});
        chk.berBest   = R.berBest == 0;
        chk.cover     = sum(bers == 0) >= 0.9*nExpect;           % 真帧检出率 ≥90%
        chk.clean     = sum(bers > 0 & bers < 0.2) == 0;         % 检出的真帧不允许有零星误码
    end
    ok = true;  fl = fieldnames(chk);
    for k = 1:numel(fl), ok = ok && isequal(chk.(fl{k}), true); end
    tail = sprintf('应有 %d 真帧', floor(durS * C{2} / truth.frameSize));
    if C{8} && ~isempty(R.frames)
        bAll = [R.frames.berMask];
        tail = sprintf(['应有真帧 %d：检出零误码帧 %d，零星误码帧 %d，假帧(BER≥0.2) %d，最佳 BER=%.4g'], ...
            floor(durS * C{2} / truth.frameSize), sum(bAll == 0), ...
            sum(bAll > 0 & bAll < 0.2), sum(bAll >= 0.2), berBest);
    end
    if ~C{8}, tail = '（仅验符号率/成形判别）'; end
    fprintf(['[%s] %s：推定 %g kBaud（sps=%d，包络谱线高出 %.0f dB）；%s（滚降沿 %.1f dB；3dB/符号率 %.2f，6dB/符号率 %.2f）；' ...
             '帧长 %d（真值 %d）；口令 ''%s''；%s\n'], ...
        C{1}, tfStr(ok), R.Rsym/1e3, R.sps, R.RsLineDb, R.pulse, R.rolloffDb, R.bw3Ratio, R.bw6Ratio, ...
        R.frameSize, truth.frameSize, R.detectedMsg, tail);
    if ~ok, fprintf('    失败项：%s\n', strjoin(fl(~cellfun(@(f) isequal(chk.(f), true), fl)), ', ')); end
    out.cases{c} = struct('name', C{1}, 'ok', ok, 'chk', chk, 'Rsym', R.Rsym, 'sps', R.sps, ...
        'pulse', R.pulse, 'bw3Ratio', R.bw3Ratio, 'frameSize', R.frameSize, ...
        'detectedMsg', R.detectedMsg, 'nFr', nFr, 'lockPct', lockPct, 'berBest', berBest);
    out.ok = out.ok && ok;
end
fprintf('=== sim_check %s ===\n', tfStr(out.ok));
end

function s = tfStr(ok)
if ok, s = '通过'; else, s = '失败'; end
end
