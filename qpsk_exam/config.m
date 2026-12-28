function CFG = config()
%CONFIG 全局参数配置 —— 换电脑/换信号只改这个文件
% 被 run_*.m 包装脚本和 run_exam.ps1 读取;
% run_exam.ps1 会自动从下面 CFG.MatlabPath 这一行提取 MATLAB 路径。

% ══════ 电脑相关（换电脑必查）══════
CFG.MatlabPath = 'D:\Program Files\MATLAB\R2024a\bin\matlab.exe';  % MATLAB 主程序路径（供 run_exam.ps1 启动用）

% ══════ 信号与采集 ══════
CFG.fc420  = 420e6;    % 普通信号中心频率 Hz
CFG.fc500  = 500e6;    % 提升信号中心频率 Hz
CFG.gainDb = 20;       % RTL 手动增益 dB（峰值>0.95 降、<0.05 升）
CFG.ppm    = 37;       % dongle 晶振频偏校正（换机器需重新标定）
CFG.durS   = 60;       % 实时采集时长 s
CFG.Fs420  = 2.4e6;    % 420 信号采样率（=300 kBaud × 8 样本/符号）
CFG.Fs500  = 2.0e6;    % 500 信号采样率（=500 kBaud × 4 样本/符号；须为符号率偶数倍）

% ══════ 解调 ══════
CFG.MsgHead  = '';     % 口令；'' = 自动从信号推断（推荐）
CFG.SecLimit = 12;     % 离线解调取前多少秒；考试全时长分析改 []

% ══════ 文件 ══════
CFG.Mat420 = 'data\exam_live_420MHz_g20_20261224_100935.mat';  % 普通信号录制
CFG.Mat500 = 'data\exam_live_500MHz_g20_20261224_103031.mat';  % 提升信号录制
end
