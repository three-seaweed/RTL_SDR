% 一键离线解调 420 MHz 普通信号（在 qpsk_exam 根目录运行）
% 产出：figs_real\<mat名>\ 全套图 + decoded.txt / summary.txt；答案表打印在命令行
addpath('code');
CFG = config();
R = exam_offline(CFG.Mat420, CFG.SecLimit, CFG.MsgHead);
