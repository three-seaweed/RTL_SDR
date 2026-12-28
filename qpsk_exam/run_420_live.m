% 一键实收 420 MHz 普通信号（RTL 采集 → 存 data\ → 解调 → 出全套产出）
% 需要 RTL-SDR 插在本机；采集时长/增益/频点在 config.m 改
addpath('code');
CFG = config();
R = exam_live(CFG.fc420, CFG.gainDb, CFG.ppm, CFG.durS, CFG.MsgHead, CFG.Fs420);
