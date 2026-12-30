function R = qpsk_exam(mode, a, varargin)
%QPSK_EXAM 顶层通用接口——考核现场只用这一个入口，频点/带宽/采样率全是参数
%
%   R = qpsk_exam(mode, a, 'Name', Value, ...)
%
% 实收（需 RTL-SDR）：
%   R = qpsk_exam('live', 316e6)                          % 全默认，参数在 config.m
%   R = qpsk_exam('live', 316e6, 'fs', 2.4e6, 'dur', 60)  % 采样率/时长显式给
%   R = qpsk_exam('live', 426e6, 'msg', '口令')           % 已知口令时直接指定
% 离线解调：
%   R = qpsk_exam('offline', 'data\exam_live_316MHz_g20_xxx.mat')
%   R = qpsk_exam('offline', 'latest')                    % 自动取 data\ 最新录制
%   R = qpsk_exam('offline', 'latest', 'sec', 12)         % 只解前 12 s（快验）
% 只采集 + 静态分析（找信号/定采样率，不解调）：
%   out = qpsk_exam('capture', 316e6, 'dur', 30)
% 出图（对录制重画/补图，可选图种与样式）：
%   qpsk_exam('plots', 'data\xxx.mat', 'which', {'eye','ber'}, 'berstart', 100)
% 频带扫描（找信号）：
%   qpsk_exam('scan', 310e6, 320e6, 'extra', 426e6)
% 无硬件自检（合成信号过接收链）：
%   out = qpsk_exam('simcheck')
%
% 全部名称-值参数见 qpsk_opts（'gain'/'ppm'/'dur'/'fs'/'sec'/'msg'/'beta'/
% 'span'/'out'/'which'/'traces'/'berstart' 等），缺省值取 config.m。
% PowerShell 一键：run_exam.ps1 -Target live -Fc 316e6 ...
% 依赖：code\ 下的 qpsk_* / exam_* 函数；RTL 相关模式需要 dongle 与 WinUSB 驱动
%（设备管理器代码 28 = 驱动未装，用 Zadig 给 Bulk-In Interface 0 装 WinUSB）。
here = fileparts(mfilename('fullpath'));
cd(here);                                                % data\ 等相对路径以本目录为准
addpath(fullfile(here, 'code'));
if nargin < 2
    error('qpsk_exam: 缺少第 2 参。用法示例：qpsk_exam(''live'', 316e6) / qpsk_exam(''offline'', ''latest'')');
end

switch lower(mode)
    case 'live'                                      % 实收一条龙（fc 必填）
        R = exam_live(a, varargin{:});
    case 'offline'                                   % 离线解调（mat 路径或 'latest'）
        mat = resolveMat(a);
        R = exam_offline(mat, varargin{:});
    case 'capture'                                   % 只采集 + 静态分析
        R = qpsk_capture(a, varargin{:});
    case 'plots'                                     % 出图（R 结构体或录制路径）
        if isstruct(a)
            R = qpsk_figures(a, varargin{:});
        else
            R = exam_offline(resolveMat(a), varargin{:});
        end
    case 'scan'                                      % 频带扫描（f1, f2）
        R = scan_new_band(a, varargin{:});
    case 'simcheck'                                  % 无硬件自检
        R = sim_check(a, varargin{:});
    otherwise
        error('qpsk_exam: 未知模式 ''%s''（可用 live/offline/capture/plots/scan/simcheck）', mode);
end
end

function mat = resolveMat(a)
% 'latest' = data\ 里文件名时间戳最新的录制；否则原样当路径
if ~(ischar(a) || isstring(a))
    error('qpsk_exam: offline/plots 的第 2 参应为录制文件路径或 ''latest''');
end
if strcmpi(char(a), 'latest')
    d = dir(fullfile('data', 'exam_live_*.mat'));
    assert(~isempty(d), 'qpsk_exam: data\ 下没有录制——先 qpsk_exam(''live'', fc) 采集');
    [~, newest] = max([d.datenum]);
    mat = fullfile(d(newest).folder, d(newest).name);
    fprintf('[qpsk_exam] latest → %s\n', mat);
else
    mat = char(a);
    assert(exist(mat, 'file') == 2, 'qpsk_exam: 找不到录制文件 %s', mat);
end
end
