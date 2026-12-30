function CFG = config()
%CONFIG 全局参数配置——换电脑只改这里；信号参数（频点/带宽/采样率）不在此固定，
% 全部作为 qpsk_exam(...) 的入参传入（中心频率是输入参数，不写死任何频点）。
% run_exam.ps1 会自动从下面 CFG.MatlabPath 这一行提取 MATLAB 路径。

% ══════ 电脑相关（换电脑必查）══════
CFG.MatlabPath = 'D:\Program Files\MATLAB\R2024a\bin\matlab.exe';  % MATLAB 主程序路径

% ══════ 采集与解调默认值（均可被 qpsk_exam 的名称-值参数覆盖）══════
CFG.gainDb   = 20;     % RTL 手动增益 dB（峰值>0.95 降、<0.05 升）
CFG.ppm      = 34;     % dongle 晶振频偏校正（换 dongle 需重新标定；2026-12-29 这只用 34）
CFG.durS     = 60;     % 实时采集时长 s
CFG.Fs       = 2.4e6;  % 默认采集采样率（须为符号率偶数倍：200k→12sps、300k→8sps；500k 用 2.0e6）
CFG.MsgHead  = '';     % 口令；'' = 自动从信号推断（推荐）
CFG.SecLimit = 12;     % 离线解调取前多少秒（快验）；[] = 全时长

% ══════ 回归验证用录制（上一场考核 420/500 MHz，离线重解验代码不回退）══════
CFG.MatReg420 = 'data\exam_live_420MHz_g20_20261224_100935.mat';
CFG.MatReg500 = 'data\exam_live_500MHz_g20_20261224_103031.mat';
end
