% probe2_final.m —— 修正块列表 + 频谱分析（测中心频率/带宽/符号速率）
finalDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final';
examDir  = fullfile(finalDir, 'Final_exam_QPSK_Rx_2023');
sigDir   = fullfile(finalDir, 'signal_example');
addpath(examDir);

%% 1. 频谱分析
files = {fullfile(sigDir,'BUPTQPSKtask1_XTCL10H_10s.mat'), ...
         fullfile(sigDir,'BUPTQPSKtask2_XTCL10H_10s.mat')};
tags  = {'task1','task2'};
for k = 1:2
    t = load(files{k});
    d = t.rtlsdr_data.Data;
    fprintf('\n===== %s: isreal=%d  size=%s =====\n', tags{k}, isreal(d), mat2str(size(d)));
    x = reshape(d.', [], 1);          % 帧行 → 时间序列（转置后按列拉直，帧序正确）
    Fs = 2e6;
    nfft = 8192;
    [pxx, f] = pwelch(x, hann(nfft), nfft/2, nfft, Fs, 'centered');
    pdb = 10*log10(pxx + eps);
    % 平滑后找信号主瓣
    pdbS = movmean(pdb, 15);
    [~, imax] = max(pdbS);
    fcOff = f(imax);
    fprintf('谱峰(信号中心)偏移 ≈ %.1f kHz\n', fcOff/1e3);
    % 3dB 带宽：峰两侧各降 3dB 的宽度
    p3 = pdbS(imax) - 3;
    iL = imax;  while iL > 1           && pdbS(iL) > p3, iL = iL - 1; end
    iR = imax;  while iR < numel(pdbS) && pdbS(iR) > p3, iR = iR + 1; end
    bw3db = f(iR) - f(iL);
    fprintf('3dB 带宽 ≈ %.1f kHz\n', bw3db/1e3);
    % 截止(零点)带宽：从中心向两侧找局部最低点（RRC 频谱滚降到零）
    pFloor = movmean(pdbS, 61);
    iL2 = imax;  while iL2 > 2           && pFloor(iL2-1) < pFloor(iL2) + 0.5, iL2 = iL2 - 1; end
    iR2 = imax;  while iR2 < numel(pdbS) && pFloor(iR2+1) < pFloor(iR2) + 0.5, iR2 = iR2 + 1; end
    fprintf('滚降截止带宽 ≈ %.1f kHz  → 若 RRC β=0.5: Rsym = %.1f kBaud\n', ...
        f(iR2)-f(iL2), (f(iR2)-f(iL2))/1.5e3);
    % 99% 占用带宽
    P = cumsum(pxx) / sum(pxx);
    i99a = find(P >= 0.005, 1);  i99b = find(P >= 0.995, 1);
    fprintf('99%%功率带宽 ≈ %.1f kHz\n', (f(i99b)-f(i99a))/1e3);
    % 存图
    fig = figure('Visible','off','Position',[100 100 900 420]);
    plot(f/1e3, pdb, 'Color',[.7 .7 .7]); hold on;
    plot(f/1e3, pdbS, 'b', 'LineWidth', 1.2);
    xline(fcOff/1e3, 'r--', sprintf('中心 %.1fkHz', fcOff/1e3));
    xline((fcOff-bw3db/2)/1e3, 'g:', '3dB'); xline((fcOff+bw3db/2)/1e3, 'g:', '3dB');
    grid on; xlabel('频率 (kHz)'); ylabel('PSD (dB)');
    title(sprintf('%s 接收基带功率谱（Fs=2MS/s, 调谐中心=0）', tags{k}));
    print(fig, '-dpng', '-r110', sprintf('spec_%s.png', tags{k}));
    close(fig);
    clear t d x
end

%% 2. 模型块列表（find_system 选项必须在参数名之前）
mdl = 'sdruqpskrx_R2017b';
load_system(fullfile(examDir, [mdl '.slx']));
blks = find_system(mdl, 'SearchDepth', 2, 'Type', 'Block');
fprintf('\n===== 模型块列表（%d 个，含子系统两层）=====\n', numel(blks));
for j = 1:numel(blks)
    bt = get_param(blks{j}, 'BlockType');
    nm = strrep(blks{j}, [mdl '/'], '');
    line = sprintf('  %-42s %-20s', nm, bt);
    try
        rt = get_param(blks{j}, 'ReferenceBlock');
        if ~isempty(rt), line = [line ' ← ' rt]; end
    catch, end
    fprintf('%s\n', line);
end
fw = find_system(mdl, 'BlockType', 'FromWorkspace');
for j = 1:numel(fw)
    fprintf('FromWorkspace "%s": VariableName=%s SampleTime=%s\n', ...
        fw{j}, get_param(fw{j}, 'VariableName'), get_param(fw{j}, 'SampleTime'));
end
% 顶层部分关键块的参数示例：看 dataIn 之类源块
srcs = find_system(mdl, 'BlockType', 'Inport');
for j = 1:numel(srcs)
    fprintf('Inport "%s" 端口=%s\n', srcs{j}, get_param(srcs{j}, 'Port'));
end
close_system(mdl, 0);
disp('=== probe2 done ===');
