function CFG = config()
%CONFIG 全局参数配置 —— 换电脑/换信号只改这个文件
% 被 run_*.m 包装脚本和 run_exam.ps1 读取;
% run_exam.ps1 会自动从下面 CFG.MatlabPath 这一行提取 MATLAB 路径。

% ══════ 电脑相关（换电脑必查）══════
CFG.MatlabPath = 'D:\Program Files\MATLAB\R2024a\bin\matlab.exe';  % MATLAB 主程序路径（供 run_exam.ps1 启动用）

% ══════ 信号与采集（2026-12 考核：基础版 / 提高版，均 RRC β=0.5、QPSK）══════
CFG.fcBasic = 316e6;    % 基础版中心频率 Hz（200 kBaud）
CFG.fcAdv   = 426e6;    % 提高版中心频率 Hz（300 kBaud）
CFG.gainDb  = 20;       % RTL 手动增益 dB（峰值>0.95 降、<0.05 升）
CFG.ppm     = 34;       % dongle 晶振频偏校正（换机器需重新标定；2026-12-29 换新 dongle 用 34）
CFG.durS    = 60;       % 实时采集时长 s
CFG.FsBasic = 2.4e6;    % 基础版采样率（=200 kBaud × 12 样本/符号）
CFG.FsAdv   = 2.4e6;    % 提高版采样率（=300 kBaud × 8 样本/符号；须为符号率偶数倍）

% ══════ 解调 ══════
CFG.MsgHead  = '';     % 口令；'' = 自动从信号推断（推荐）
CFG.SecLimit = 12;     % 离线解调取前多少秒；考试全时长分析改 []

% ══════ 文件 ══════
CFG.MatBasic = '';     % 基础版录制；'' = 自动取 data\ 里最新的 exam_live_316MHz_*.mat
CFG.MatAdv   = '';     % 提高版录制；'' = 自动取 data\ 里最新的 exam_live_426MHz_*.mat
CFG.MatReg420 = 'data\exam_live_420MHz_g20_20261224_100935.mat';  % 上次考核录制（回归验证用）
CFG.MatReg500 = 'data\exam_live_500MHz_g20_20261224_103031.mat';

% 录制文件留空 = 按文件名时间戳自动取最新一个（没有录制则保持 ''，包装脚本会提示先采集）
if isempty(CFG.MatBasic), CFG.MatBasic = newestMat('data\exam_live_316MHz_*.mat'); end
if isempty(CFG.MatAdv),   CFG.MatAdv   = newestMat('data\exam_live_426MHz_*.mat'); end
end

function f = newestMat(pattern)
% 目录下按文件名里的时间戳 yyyymmdd_HHMMSS 取最新一个；没有则返回 ''
f = '';
d = dir(pattern);
if isempty(d), return; end
[~, newest] = max([d.datenum]);
f = fullfile(d(newest).folder, d(newest).name);
end
