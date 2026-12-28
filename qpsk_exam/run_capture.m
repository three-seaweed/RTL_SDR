% 只采集 + 静态分析（不解调）——方向 B 第 1 步；默认 420 信号参数
addpath('code');
CFG = config();
capture_cuinan_60s(CFG.gainDb, CFG.ppm, CFG.fc420, CFG.Fs420);
