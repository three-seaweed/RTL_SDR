% 一键离线解调 500 MHz 提高难度信号（带频率扰动；扰动对策自动启用）
addpath('code');
CFG = config();
R = exam_offline(CFG.Mat500, CFG.SecLimit, CFG.MsgHead);
