%% run_analyze_only.m —— 不重新采集，直接对已有 .mat 重跑分析出图（调试用）
cd(fileparts(mfilename('fullpath')));
IQ_FILE = 'fm_capture_103.9MHz.mat';
IQ_FS   = 300e3;
analyze_fm_iq;
fprintf('\n[完成] 图谱在 %s\\figs_out\\。\n', pwd);
