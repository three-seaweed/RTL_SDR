% 一键实收 基础版（316 MHz / 200 kBaud）：RTL 采集 → 存 data\ → 解调 → 出全套产出
% 需要 RTL-SDR 插在本机；频点/采样率/增益/时长/ppm 在 config.m 改
addpath('code');
CFG = config();
R = exam_live(CFG.fcBasic, CFG.gainDb, CFG.ppm, CFG.durS, CFG.MsgHead, CFG.FsBasic);
