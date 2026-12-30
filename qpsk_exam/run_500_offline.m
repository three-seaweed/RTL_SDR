% 一键离线解调 上次考核录制 500 MHz / 500 kBaud（回归验证用；带频率扰动，扰动对策自动启用）
addpath('code');
CFG = config();
R = exam_offline(CFG.MatReg500, CFG.SecLimit, CFG.MsgHead);
