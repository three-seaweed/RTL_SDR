% 一键实收 500 MHz 提高难度信号（注意采样率 2.0 MS/s，与 420 不同）
addpath('code');
CFG = config();
R = exam_live(CFG.fc500, CFG.gainDb, CFG.ppm, CFG.durS, CFG.MsgHead, CFG.Fs500);
