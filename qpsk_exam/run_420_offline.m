% 一键离线解调 上次考核录制 420 MHz / 300 kBaud（回归验证用；在 qpsk_exam 根目录运行）
% 文件在 config.m 的 CFG.MatReg420；产出 figs_real\<mat名>\，答案表打印在命令行
addpath('code');
CFG = config();
R = exam_offline(CFG.MatReg420, CFG.SecLimit, CFG.MsgHead);
