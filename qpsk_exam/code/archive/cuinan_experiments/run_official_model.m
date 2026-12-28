function run_official_model(task, durS)
% RUN_OFFICIAL_MODEL  用官方模型（离线回放版）解调考核数据，作交叉验证基线
%   前提：先运行 build_offline_model 生成 sdruqpskrx_offline.slx
%
%   run_official_model('task1')       % 全时长 10 s
%   run_official_model('task1', 2)    % 只回放前 2 s（快速验证；示波器记录
%                                     % 全程 10 s 在 normal 模式会内存耗尽）

if nargin < 1, task = 'task1'; end
if nargin < 2 || isempty(durS), durS = []; end
sigDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\signal_example';
examDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023';
addpath(examDir);                 % FrameSynchronizer.m 等组件
addpath(pwd);                     % exam_init.m

f = fullfile(sigDir, sprintf('BUPTQPSK%s_XTCL10H_10s.mat', task));
S = load(f);
assignin('base', 'rtlsdr_data', S.rtlsdr_data);   % From Workspace 从基础工作区读
fprintf('=== 官方模型回放 %s：%s ===\n', task, f);

mdl = 'sdruqpskrx_offline';
load_system(mdl);
if isempty(durS)
    stopT = S.rtlsdr_data.Time(end) + 0.05;
else
    stopT = min(durS, S.rtlsdr_data.Time(end));
end
set_param(mdl, 'StopTime', num2str(stopT));
set_param(mdl, 'SimulationMode', 'normal');   % accelerator 需 C 编译器（机器未装）；
                                              % normal 可跑的前提是 From Workspace 显式离散采样时间（build 已设）

% 关闭示波器数据记录（全程记录在 normal 模式会内存耗尽）
scopes = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'Scope');
for j = 1:numel(scopes)
    try set_param(scopes{j}, 'DataLogging', 'off'); catch, end
end
cd = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'ConstellationDiagram');
for j = 1:numel(cd)
    try set_param(cd{j}, 'DataLogging', 'off'); catch, end
end

out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');

% 取 BER（To Workspace 变量，build 时打印过名字；这里枚举找）
tw = find_system(mdl, 'BlockType', 'ToWorkspace');
for j = 1:numel(tw)
    vn = get_param(tw{j}, 'VariableName');
    try
        v = out.(vn);
        if isnumeric(v) || isa(v, 'timeseries')
            fprintf('[官方模型] %s =\n', vn); disp(v);
        end
    catch
    end
end
close_system(mdl, 0);
end
