%% run_fm_capture_analyze.m —— 一键流水线：RTL-SDR 采集 → IQ 分析出图出指标
% 用法（Windows MATLAB 或 WSL 无头调用）：
%   matlab -batch run_fm_capture_analyze
% 流程：capture_fm_iq 手动增益采集存 .mat → 预置 IQ_FILE/IQ_FS → analyze_fm_iq 出图谱与指标。

cd(fileparts(mfilename('fullpath')));   % 切到本脚本所在目录，输出文件都落在这里

%% 1. 实测采集（起始 45 dB，削顶自动降档；fc=103.9 MHz, fs=300 kHz, 3 秒）
[~, fs_used, g_used] = capture_fm_iq(103.9e6, 300e3, 45, 3, 'fm_capture_103.9MHz.mat');

%% 2. 预置分析输入（IQ_FILE/IQ_FS 会被 analyze_fm_iq 保留并采用）
IQ_FILE = 'fm_capture_103.9MHz.mat';
IQ_FS   = fs_used;
fprintf('[流水线] 增益 %g dB, Fs=%g Hz, 开始分析\n', g_used, IQ_FS);

%% 3. 运行分析脚本（脚本模式：共享本工作区变量，自动读 IQ_FILE）
analyze_fm_iq;

%% 4. 收尾提示
fprintf('\n[完成] 图谱在 %s\\figs_out\\，实验指标见上方汇总表。\n', pwd);
