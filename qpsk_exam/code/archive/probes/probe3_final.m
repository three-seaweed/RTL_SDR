% probe3_final.m —— 正确的频谱测量（信号中心/带宽/符号速率估计） + 关键块参数导出
finalDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final';
examDir  = fullfile(finalDir, 'Final_exam_QPSK_Rx_2023');
sigDir   = fullfile(finalDir, 'signal_example');
addpath(examDir);
Fs = 2e6;

%% 1. 频谱测量（稳健版：强平滑 + 底噪阈值找信号带缘）
files = {fullfile(sigDir,'BUPTQPSKtask1_XTCL10H_10s.mat'), ...
         fullfile(sigDir,'BUPTQPSKtask2_XTCL10H_10s.mat')};
tags  = {'task1','task2'};
for k = 1:2
    t = load(files{k});
    x = reshape(t.rtlsdr_data.Data.', [], 1);
    nfft = 16384;
    [pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
    pdb = 10*log10(pxx + eps);
    smoothBins = round(30e3/(Fs/nfft));          % ≈30 kHz 平滑
    pdbS = movmean(pdb, smoothBins);
    % 底噪 = 带外（两端各 1/6 频带）平滑谱的中位数
    edgeN = round(numel(f)/6);
    floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
    fprintf('\n===== %s: 底噪≈%.1f dB =====\n', tags{k}, floorDb);
    % 信号带：平滑谱 > 底噪+6dB 的最大连通域
    inBand = pdbS > floorDb + 6;
    % 找包含全局最大值的连通段
    [~, imax] = max(pdbS);
    iL = imax; while iL > 1           && inBand(iL-1), iL = iL - 1; end
    iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
    cOff  = (f(iL) + f(iR)) / 2;
    bwOcc = f(iR) - f(iL);
    fprintf('信号中心偏移 ≈ %+.1f kHz   截止(占用)带宽 ≈ %.1f kHz\n', cOff/1e3, bwOcc/1e3);
    fprintf('  → 若 RRC β=0.5 : Rsym ≈ %.1f kBaud\n', bwOcc/1.5e3);
    fprintf('  → 若矩形 NRZ   : Rsym ≈ null-null/2 ≈ %.1f kBaud（谱零点带宽/2）\n', bwOcc/2e3);
    % 3dB 带宽：以信号顶部（带内平滑谱最大值）为参考
    topDb = max(pdbS(iL:iR));
    p3 = topDb - 3;
    jL = find(pdbS(iL:imax) < p3, 1, 'last') + iL - 1;
    jR = find(pdbS(imax:iR) < p3, 1, 'first') + imax - 1;
    fprintf('3dB 带宽 ≈ %.1f kHz（RRC 的 −3dB 点≈±Rsym/2 → Rsym≈%.1f kBaud）\n', ...
        f(jR)-f(jL), (f(jR)-f(jL))/1e3);
    % 存图（原始+平滑+标注）
    fig = figure('Visible','off','Position',[80 80 980 460]);
    plot(f/1e3, pdb, 'Color', [.75 .75 .75]); hold on;
    plot(f/1e3, pdbS, 'b', 'LineWidth', 1.4);
    yl = ylim;
    patch([f(iL) f(iR) f(iR) f(iL)]/1e3, [yl(1) yl(1) yl(2) yl(2)], ...
        'g', 'FaceAlpha', 0.08, 'EdgeColor', 'none');
    xline(cOff/1e3, 'r--', sprintf('中心 %+.1f kHz', cOff/1e3));
    plot([f(iL) f(iR)]/1e3, [floorDb+6 floorDb+6], 'g--', '底噪+6dB');
    grid on; xlabel('相对调谐中心的频率 (kHz)'); ylabel('PSD (dB)');
    title(sprintf('%s 基带功率谱：占用带宽 %.0f kHz，中心 %+.1f kHz', tags{k}, bwOcc/1e3, cOff/1e3));
    print(fig, '-dpng', '-r110', sprintf('spec_%s.png', tags{k}));
    close(fig);
    clear t x
end

%% 2. 关键块参数导出
mdl = 'sdruqpskrx_R2017b';
load_system(fullfile(examDir, [mdl '.slx']));
blks = find_system(mdl, 'Type', 'Block');
fprintf('\n===== 各块含 sdrqpskrx / rtlsdr 引用的参数 =====\n');
for j = 1:numel(blks)
    try
        dp = get_param(blks{j}, 'DialogParameters');
    catch
        dp = [];
    end
    if isempty(dp), continue; end
    names = fieldnames(dp);
    for m = 1:numel(names)
        try
            val = get_param(blks{j}, names{m});
        catch
            continue;
        end
        if ischar(val) && (contains(val, 'sdrqpskrx') || contains(val, 'rtlsdr'))
            fprintf('%-46s %-28s = %s\n', strrep(blks{j},[mdl '/'],''), names{m}, val);
        end
    end
end
% 重点块的完整参数
focus = {'RTL-SDR Receiver', 'FIR Decimation', 'DC Blocker', 'AGC', ...
         'Raised Cosine Receive Filter', 'Timing Recovery', ...
         'Fine Frequency Compensation', 'Preamble Detector', 'Frame Synchronizer'};
for j = 1:numel(blks)
    nm = strrep(blks{j}, [mdl '/'], '');
    if ~any(strcmp(nm, focus)), continue; end
    fprintf('\n--- %s ---\n', nm);
    try
        dp = get_param(blks{j}, 'DialogParameters');
        names = fieldnames(dp);
        for m = 1:numel(names)
            try
                val = get_param(blks{j}, names{m});
                if ischar(val) && ~isempty(val) && ~strcmp(val,'off') && ~strcmp(val,'on')
                    fprintf('  %-26s = %s\n', names{m}, strrep(val, newline, ' '));
                end
            catch, end
        end
    catch, end
end
% Data Decoding 子系统结构（相位模糊校正原理）
dd = find_system([mdl '/QPSK Receiver/Data Decoding'], 'Type', 'Block');
fprintf('\n===== Data Decoding 子系统块 =====\n');
for j = 1:numel(dd)
    fprintf('  %-52s %s\n', strrep(dd{j}, [mdl '/QPSK Receiver/Data Decoding/'], ''), get_param(dd{j}, 'BlockType'));
end
% 顶层连线关系
lines = find_system(mdl, 'FindAll', 'on', 'Type', 'line');
fprintf('\n===== 顶层信号线 =====\n');
for j = 1:numel(lines)
    try
        sp = get_param(lines(j), 'SrcBlockHandle');
        dpH = get_param(lines(j), 'DstBlockHandle');
        sName = get_param(sp, 'Name'); dName = get_param(dpH, 'Name');
        fprintf('  %-30s → %s\n', strrep(sName,[mdl '/'],''), strrep(dName,[mdl '/'],''));
    catch, end
end
close_system(mdl, 0);
disp('=== probe3 done ===');
