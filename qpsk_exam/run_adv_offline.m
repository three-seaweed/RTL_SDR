% 一键离线解调 提高版录制（在 qpsk_exam 根目录运行）
% 录制文件：config.m 的 CFG.MatAdv（留空 = 自动取 data\ 里最新的 exam_live_426MHz_*.mat）
% 产出：figs_real\<mat名>\ 全套图 + decoded.txt / summary.txt；答案表打印在命令行
addpath('code');
CFG = config();
if isempty(CFG.MatAdv) || ~exist(CFG.MatAdv, 'file')
    error('找不到提高版录制文件——先运行 run_adv_live（或 run_exam.ps1 -Target adv）采集');
end
R = exam_offline(CFG.MatAdv, CFG.SecLimit, CFG.MsgHead);
