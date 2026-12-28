% fix_cuinan_model.m —— 修复崔楠版模型的两个同步环参数，另存副本（不动原文件）
% 依据：init 注释引用 Rice《Digital Communications - A Discrete-Time Approach》式 7.30，
%       推荐配置 = 阻尼系数 1（临界阻尼，锁定快且过冲小）、归一化环路带宽 0.01
%       （0.01×符号率=3 kHz，锁定时间约 1/(0.01×Rsym)≈0.3 ms，稳且够快）。
% 现状（slx 本体 12:03 版）：Timing Recovery 阻尼被改成 1.5（过阻尼，定时环抖动加大）；
%       Fine Frequency Compensation 阻尼/带宽正常。统一显式写回参考值，幂等。
% 注：RTL 块 FrequencyCorrection=37 是硬编码的某台 dongle 标定值，本次不动；
%     考试实收前必须按当日 dongle 标定（见使用指南）。

dir_  = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);
outFile = fullfile(pwd, 'sdruqpskrx_cuinan_fixed.slx');
mdl = 'sdruqpskrx_R2017b';

load_system(fullfile(dir_, [mdl '.slx']));

% 定位两个同步块（块名含真实换行，用 find_system 返回的完整路径）
hits = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
tBlk = '';  fBlk = '';
for j = 1:numel(hits)
    nmFlat = strrep(strrep(hits{j}, [mdl '/'], ''), newline, ' ');
    if endsWith(nmFlat, 'Timing Recovery'),    tBlk = hits{j}; end
    if endsWith(nmFlat, 'Fine Frequency Compensation'), fBlk = hits{j}; end
end
assert(~isempty(tBlk) && ~isempty(fBlk), '未找到同步块');

fprintf('修改前：\n');
fprintf('  Timing:   Damping=%s  Bw=%s\n', get_param(tBlk,'DampingFactor'), get_param(tBlk,'NormalizedLoopBandwidth'));
fprintf('  FineFreq: Damping=%s  Bw=%s\n', get_param(fBlk,'DampingFactor'), get_param(fBlk,'NormalizedLoopBandwidth'));

% 写回参考值
set_param(tBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', '0.01');
set_param(fBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', '0.01');

fprintf('修改后：\n');
fprintf('  Timing:   Damping=%s  Bw=%s\n', get_param(tBlk,'DampingFactor'), get_param(tBlk,'NormalizedLoopBandwidth'));
fprintf('  FineFreq: Damping=%s  Bw=%s\n', get_param(fBlk,'DampingFactor'), get_param(fBlk,'NormalizedLoopBandwidth'));

% 全部 System object 块切解释执行（无编译器环境可跑）
msBlks = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'MATLABSystem');
for j = 1:numel(msBlks)
    try set_param(msBlks{j}, 'SimulateUsing', 'Interpreted execution'); catch, end
end

% 示波器关数据记录（防 normal 模式内存耗尽）
sc = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'Scope');
for j = 1:numel(sc)
    try set_param(sc{j}, 'DataLogging', 'off'); catch, end
end
cdB = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'ConstellationDiagram');
for j = 1:numel(cdB)
    try set_param(cdB{j}, 'DataLogging', 'off'); catch, end
end

save_system(mdl, outFile);
close_system('sdruqpskrx_R2017b', 0);
fprintf('已生成 %s（原文件未动）\n', outFile);
