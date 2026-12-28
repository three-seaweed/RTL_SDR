% probe4_final.m —— 修正版频谱测量 + 循环谱符号率估计 + 块参数导出
finalDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final';
examDir  = fullfile(finalDir, 'Final_exam_QPSK_Rx_2023');
sigDir   = fullfile(finalDir, 'signal_example');
addpath(examDir);
Fs = 2e6;

files = {fullfile(sigDir,'BUPTQPSKtask1_XTCL10H_10s.mat'), ...
         fullfile(sigDir,'BUPTQPSKtask2_XTCL10H_10s.mat')};
tags  = {'task1','task2'};
for k = 1:2
    t = load(files{k});
    x = reshape(t.rtlsdr_data.Data.', [], 1);
    clear t;

    %% --- 平滑功率谱：中心 / 占用带宽 ---
    nfft = 16384;
    [pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
    pdb  = 10*log10(pxx + eps);
    pdbS = movmean(pdb, round(30e3/(Fs/nfft)));
    edgeN = round(numel(f)/6);
    floorDb = median([pdbS(1:edgeN); pdbS(end-edgeN+1:end)]);
    inBand = pdbS > floorDb + 6;
    [~, imax] = max(pdbS);
    iL = imax; while iL > 1             && inBand(iL-1), iL = iL - 1; end
    iR = imax; while iR < numel(inBand) && inBand(iR+1), iR = iR + 1; end
    cOff  = (f(iL) + f(iR)) / 2;
    bwOcc = f(iR) - f(iL);
    topDb = max(pdbS(iL:iR));
    fprintf('\n===== %s =====\n', tags{k});
    fprintf('底噪 %.1f dB | 谱顶 %.1f dB | 信噪谱差 %.1f dB\n', floorDb, topDb, topDb-floorDb);
    fprintf('中心偏移 %+.2f kHz | 截止(占用)带宽 %.1f kHz\n', cOff/1e3, bwOcc/1e3);

    % 3dB 带宽（带内自顶向下 3dB 的左右交叉点）
    p3 = topDb - 3;
    jl = find(pdbS(iL:imax) < p3, 1, 'last');
    jr = find(pdbS(imax:iR) < p3, 1, 'first');
    if ~isempty(jl) && ~isempty(jr)
        fL3 = f(iL + jl - 1);  fR3 = f(imax + jr - 1);
        fprintf('3dB 带宽 %.1f kHz\n', fR3 - fL3);
    else
        fL3 = f(iL); fR3 = f(iR);
        fprintf('3dB 交叉点未找到，退化为占用带宽 %.1f kHz\n', fR3-fL3);
    end

    %% --- 循环平稳符号率估计：|x|^2 的谱线 ---
    nfft2 = 2^16;                              % RBW≈30 Hz，足够分辨谱线
    z  = abs(x).^2 - mean(abs(x).^2);          % 去均值，消 0 Hz
    pz = pwelch(z, hann(nfft2), [], nfft2, Fs);
    fz = (0:numel(pz)-1).' * Fs / numel(pz);   % 单边
    [pk, ik] = max(pz(fz > 8e4 & fz < 7e5));   % 只在 80~700 kHz 窗内找
    ikAbs = find(fz > 8e4 & fz < 7e5);  ikFull = ikAbs(ik);
    RsymCyc = fz(ikFull);
    fprintf('|x|^2 谱线（符号率）≈ %.2f kBaud\n', RsymCyc/1e3);

    %% --- 4 次方谱线：4×CFO 估计 ---
    x4 = x.^4;
    p4 = pwelch(x4, hann(nfft2), [], nfft2, Fs);
    f4 = (0:numel(p4)-1).' * Fs / numel(p4);
    [pk4, ik4] = max(p4(f4 > 1e3 & f4 < 6e4));
    ik4Abs = find(f4 > 1e3 & f4 < 6e4);  ik4Full = ik4Abs(ik4);
    cfo4 = f4(ik4Full)/4;
    fprintf('x^4 谱线 ≈ %.1f Hz → CFO ≈ %+.1f Hz\n', 4*cfo4, cfo4);

    %% --- 存图 ---
    fig = figure('Visible','off','Position',[80 80 1180 460]);
    subplot(1,2,1);
    plot(f/1e3, pdb, 'Color', [.75 .75 .75]); hold on;
    plot(f/1e3, pdbS, 'b', 'LineWidth', 1.4);
    yl = ylim;
    patch([f(iL) f(iR) f(iR) f(iL)]/1e3, [yl(1) yl(1) yl(2) yl(2)], ...
        'g', 'FaceAlpha', 0.08, 'EdgeColor', 'none');
    xline(cOff/1e3, 'r--', sprintf('中心 %+.1f kHz', cOff/1e3), 'LabelOrientation','horizontal');
    plot([f(iL) f(iR)]/1e3, [floorDb+6 floorDb+6], 'g--', 'DisplayName', '底噪+6dB');
    grid on; xlabel('频率 (kHz)'); ylabel('PSD (dB)');
    title(sprintf('%s 功率谱：占用 %.0f kHz，3dB %.0f kHz', tags{k}, bwOcc/1e3, fR3-fL3));
    subplot(1,2,2);
    semilogy(fz/1e3, pz, 'b'); hold on;
    xline(RsymCyc/1e3, 'r--', sprintf('Rsym≈%.0f kBaud', RsymCyc/1e3), 'LabelOrientation','horizontal');
    xlim([0 800]); grid on;
    xlabel('频率 (kHz)'); ylabel('|x|^2 谱');
    title(sprintf('%s 循环谱符号率估计', tags{k}));
    print(fig, '-dpng', '-r110', sprintf('spec_%s.png', tags{k}));
    close(fig);
end

%% 块参数导出
mdl = 'sdruqpskrx_R2017b';
load_system(fullfile(examDir, [mdl '.slx']));
blks = find_system(mdl, 'Type', 'Block');
fprintf('\n===== 含 sdrqpskrx/rtlsdr 引用的块参数 =====\n');
for j = 1:numel(blks)
    try, dp = get_param(blks{j}, 'DialogParameters'); catch, dp = []; end
    if isempty(dp), continue; end
    names = fieldnames(dp);
    for m = 1:numel(names)
        try
            val = get_param(blks{j}, names{m});
            if ischar(val) && (contains(val, 'sdrqpskrx') || contains(val, 'rtlsdr'))
                fprintf('%-46s %-26s = %s\n', strrep(blks{j},[mdl '/'],''), names{m}, strrep(val, newline, ' '));
            end
        catch, end
    end
end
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
dd = find_system([mdl '/QPSK Receiver/Data Decoding'], 'Type', 'Block');
fprintf('\n===== Data Decoding 子系统块 =====\n');
for j = 1:numel(dd)
    fprintf('  %-52s %s\n', strrep(dd{j}, [mdl '/QPSK Receiver/Data Decoding/'], ''), get_param(dd{j}, 'BlockType'));
end
close_system(mdl, 0);
disp('=== probe4 done ===');
