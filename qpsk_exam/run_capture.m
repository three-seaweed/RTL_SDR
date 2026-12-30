% 只采集 + 静态分析（不解调）——默认基础版参数（316 MHz / 200 kBaud / 2.4 MS/s）
% 提高版用：capture_cuinan_60s(CFG.gainDb, CFG.ppm, CFG.fcAdv, CFG.FsAdv)（或 run_exam.ps1 -Target capture_adv）
addpath('code');
CFG = config();
capture_cuinan_60s(CFG.gainDb, CFG.ppm, CFG.fcBasic, CFG.FsBasic);
