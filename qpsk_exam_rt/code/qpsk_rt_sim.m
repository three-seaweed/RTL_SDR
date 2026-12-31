function out = qpsk_rt_sim(durS, sel)
%QPSK_RT_SIM 实时接收机无硬件仿真测试：合成信号分块喂入 → 逐项断言 → 报告 + 产出
%
%   out = qpsk_rt_sim            % 全部用例，每例 8 s
%   out = qpsk_rt_sim(6)         % 每例 6 s（更快）
%   out = qpsk_rt_sim(8, {'gap','clock+'})   % 只跑指定用例（名称关键字）
%
% 用例覆盖：三档考核参数（200k/300k/500k）、慢符号率 100k、收发钟差 ±20 ppm、残余频偏
% 双频摆动（模拟 500 MHz 扰动信号）、信号中断 0.6 s（"两帧之间"不乱码）、低信噪比 10 dB、
% 无噪声、RC 成形失配、不同块长。
% 每例断言：
%   lock        捕获定标结果 = 真值（帧长/口令/条数/解扰初相）
%   coverage    解出帧数 ≥ 应有完整帧数 − 2（中断用例扣除中断区帧数）
%   clean       (高信噪比) 全部有效帧 BER=0，且无"结构损坏"帧（中断用例允许被切断的那 1 帧）
%   continuity  有效帧编号逐帧 +NMsg 连续（中断用例允许恰好 1 次跳帧）
%   text        每个干净帧的文本 == 由其编号重建的参考文本（逐字符）
%   realtime    稳态每块处理时间 < 块长（且均值 < 80%）
%   latency     首帧出现墙钟 < 6 s
% 产出：results\rt_sim_<时间戳>\report.txt + 每例 decoded_rt.txt / summary.txt
if nargin < 1 || isempty(durS), durS = 8; end
if nargin < 2, sel = {}; end
RRC = 'Square root';  RC = 'Normal';
E = struct('ppm', 0, 'driftA', 0, 'driftF', 0.4, 'gap', [], 'pnStd', 0);
cases = {
%  名称          Rsym    Fs      NMsg 口令              初相        成形  Es/N0  额外损伤                    允许无效帧 允许跳帧 块长
 'basic200k',   200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  E,                            0, 0, 0.1;
 'adv300k',     300e3, 2.4e6,  30, '20261229',         [1 0 0 0],  RRC, 20,  E,                            0, 0, 0.1;
 'hard500k',    500e3, 2.0e6,  30, '20261224',         [0 0 0 0],  RRC, 20,  setDrift(E, [2300 1200], [0.37 0.9]), 0, 0, 0.1;
 'slow100k',    100e3, 2.4e6,  20, 'qwertytyu',        [0 0 0 0],  RRC, 20,  E,                            0, 0, 0.1;
 'clock+20ppm', 200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  setPpm(E, 20),                 0, 0, 0.1;
 'clock-20ppm', 200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  setPpm(E, -20),                0, 0, 0.1;
 'clock+90ppm', 500e3, 2.0e6,  30, '20261224',         [0 0 0 0],  RRC, 20,  setPpm(E, 90),                 0, 0, 0.1;
 'pnoise483',   500e3, 2.0e6,  30, '20261224',         [0 0 0 0],  RRC, 16,  setPn(setPpm(E, 85), 0.045),   9e9, 9e9, 0.1;
 'gap0.6s',     200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  setGap(E, [3.0 3.6]),          1, 1, 0.1;
 'snr10dB',     200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 10,  E,                            9e9, 9e9, 0.1;
 'noiseless',   200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, Inf, E,                            0, 0, 0.1;
 'rc-pulse',    300e3, 2.4e6,  30, '20261229',         [0 0 0 0],  RC,  20,  E,                            9e9, 0, 0.1;
 'blk50ms',     200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  E,                            0, 0, 0.05;
 'blk200ms',    200e3, 2.4e6,  40, 'Merry Christmas!', [0 0 0 0],  RRC, 20,  E,                            0, 0, 0.2;
};
stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<DATSTR>
outDir = fullfile('results', ['rt_sim_' stamp]);
if ~isfolder(outDir), mkdir(outDir); end
fprintf('=== qpsk_rt_sim：每例 %g s，产出 %s ===\n', durS, outDir);
out = struct('ok', true, 'cases', {{}}, 'dir', outDir);
fidR = fopen(fullfile(outDir, 'report.txt'), 'w');
fprintf(fidR, 'qpsk_rt_sim  %s  每例 %g s\n', stamp, durS);
for c = 1:size(cases, 1)
    K = cases(c, :);
    if ~isempty(sel) && ~any(contains(K{1}, sel)), continue; end
    name = K{1};
    extra = K{9};
    [x, truth] = qpsk_rt_tx_sim(K{2}, K{3}, K{4}, K{5}, K{6}, K{7}, durS, K{8}, extra);
    cDir = fullfile(outDir, name);
    R = qpsk_rt_stream(x, K{3}, struct('blkS', K{12}, 'out', cDir, 'verbose', false));
    rx = R.rx;  fr = R.frames;
    % ---- 断言 ----
    chk = struct();
    chk.lock = strcmp(rx.state, 'RUN') && ~isempty(rx.prm) && rx.prm.frameSize == truth.frameSize ...
        && strcmp(rx.prm.msg, K{5}) && rx.prm.nMsg == K{4} && isequal(rx.prm.icBest, K{6});
    nExpect = floor(durS * K{2} / truth.frameSize) - 1;
    if ~isempty(extra.gap)
        nExpect = nExpect - ceil(diff(extra.gap) * K{2} / truth.frameSize) - 1;
    end
    nDec = numel(fr);
    chk.coverage = nDec >= nExpect - 2;
    valid = [fr.valid];  nErr = [fr.nErr];  gap = [fr.gap];
    chk.clean = true;
    if K{8} >= 14 && K{10} < 9e9
        chk.clean = all(nErr(valid) == 0) && sum(~valid) <= K{10};
    end
    chk.continuity = sum(gap > 0) <= K{11} && all(gap == -1 | (gap >= 0 & gap <= K{11}));   % −1 仅首帧允许
    chk.text = true;
    for q = reshape(find(valid & nErr == 0), 1, [])
        ref = qpsk_rt_refbits(fr(q).cnt, rx.prm);
        txt = reshape(char(reshape(ref, 7, []).' * (2.^(6:-1:0)).'), 1, []);
        if ~strcmp(txt, fr(q).text), chk.text = false;  break; end
    end
    pt = R.tStep(R.iFirstBlk+1:end);                 % 稳态：首帧所在块（追赶块）之后
    blk = rx.blkLen/K{3};
    chk.realtime = ~isempty(pt) && max(pt) < blk && mean(pt) < 0.8*blk;
    chk.latency = R.firstFrameWall < 6;
    ok = true;  fl = fieldnames(chk);
    for k = 1:numel(fl), ok = ok && isequal(chk.(fl{k}), true); end
    % ---- 报告 ----
    line1 = sprintf('[%s] %s：帧长 %d（真值 %d） 口令 %s %d 条/帧 初相 [%s]；解出 %d/应有 %d 帧，干净 %d 误码 %d 丢弃 %d 漏 %d；跳帧 %d 次；最长连续 %d', ...
        name, tfStr(ok), rx.prm.frameSize, truth.frameSize, rx.prm.msg, rx.prm.nMsg, num2str(rx.prm.icBest), ...
        nDec, nExpect, rx.stat.nClean, rx.stat.nErr, rx.stat.nInvalid, rx.stat.nMiss, sum(gap > 0), rx.maxStreak);
    line2 = sprintf('    定标墙钟 %.2f s，首帧 %.2f s；块处理 均值 %.1f / 最大 %.1f ms（块长 %.0f ms）；钟差 %+.1f ppm（真值 %+g），残余频偏 %+.1f Hz', ...
        R.acqWall, R.firstFrameWall, 1e3*mean(pt), 1e3*max(pt), 1e3*blk, -1e6*rx.tim.eps, extra.ppm, rx.car.fRes);
    if ~ok, line2 = [line2, sprintf('\n    失败项：%s', strjoin(fl(~cellfun(@(f) isequal(chk.(f), true), fl)), ', '))]; end
    fprintf('%s\n%s\n', line1, line2);
    fprintf(fidR, '%s\n%s\n', line1, line2);
    out.cases{end+1} = struct('name', name, 'ok', ok, 'chk', chk, 'nDec', nDec, 'nExpect', nExpect, ...
        'maxStreak', rx.maxStreak, 'tStepMean', mean(pt), 'tStepMax', max(pt), 'blk', blk); %#ok<AGROW>
    out.ok = out.ok && ok;
end
fprintf(fidR, '=== qpsk_rt_sim %s ===\n', tfStr(out.ok));
fclose(fidR);
fprintf('=== qpsk_rt_sim %s ===\n', tfStr(out.ok));
end

function E = setDrift(E, a, f)
E.driftA = a;  E.driftF = f;
end

function E = setPpm(E, p)
E.ppm = p;
end

function E = setGap(E, g)
E.gap = g;
end

function E = setPn(E, s)
E.pnStd = s;
end

function s = tfStr(ok)
if ok, s = '通过'; else, s = '失败'; end
end
