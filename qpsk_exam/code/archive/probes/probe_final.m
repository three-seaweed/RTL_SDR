% probe_final.m —— 考核数据与官方模型勘察（阶段0）
% 目的：确认两段实录 mat 的采样率/维度/类型；确认官方 slx 在 R2024a 能否打开、
%       依赖哪些工作区变量、模型回调里写了什么。
finalDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final';
examDir  = fullfile(finalDir, 'Final_exam_QPSK_Rx_2023');
sigDir   = fullfile(finalDir, 'signal_example');
addpath(examDir);

%% 1. 数据文件勘察
files = {fullfile(sigDir,'BUPTQPSKtask1_XTCL10H_10s.mat'), ...
         fullfile(sigDir,'BUPTQPSKtask2_XTCL10H_10s.mat')};
for k = 1:numel(files)
    fprintf('\n===== %s =====\n', files{k});
    s = whos('-file', files{k});
    for j = 1:numel(s)
        fprintf('变量: %s  class=%s  size=%s\n', s(j).name, s(j).class, mat2str(s(j).size));
    end
    t = load(files{k});
    v = t.(s(1).name);
    if isa(v, 'timeseries')
        d  = v.Data;
        tm = v.Time;
        fprintf('timeseries: N=%d  Time=[%g .. %g]  单位=%s\n', ...
            numel(tm), tm(1), tm(end), v.TimeInfo.Units);
        dt  = tm(2) - tm(1);
        dtm = mean(diff(tm));
        fprintf('dt: 首=%g  平均=%.10g  TimeInfo.Increment=%g  → Fs=%.7g Hz\n', ...
            dt, dtm, v.TimeInfo.Increment, 1/dtm);
        fprintf('Data: class=%s size=%s  平均功率=%.4g\n', class(d), mat2str(size(d)), mean(abs(d(:)).^2));
    else
        fprintf('非 timeseries: class=%s\n', class(v));
    end
    clear t v
end

%% 2. 官方模型勘察
mdl = 'sdruqpskrx_R2017b';
try
    openMat = load_system(fullfile(examDir, [mdl '.slx']));
    fprintf('\n===== 模型 %s 加载成功 =====\n', mdl);
    cbs = {'InitFcn','StartFcn','StopFcn','PreLoadFcn','PostLoadFcn'};
    for c = 1:numel(cbs)
        val = get_param(mdl, cbs{c});
        if ~isempty(val)
            fprintf('--- 回调 %s ---\n%s\n', cbs{c}, val);
        end
    end
    blks = find_system(mdl, 'Type','Block', 'SearchDepth', 1);   % 只看顶层
    fprintf('顶层块共 %d 个:\n', numel(blks));
    for j = 1:numel(blks)
        bt = get_param(blks{j}, 'BlockType');
        nm = strrep(blks{j}, [mdl '/'], '');
        line = sprintf('  %-38s %-22s', nm, bt);
        try
            rt = get_param(blks{j}, 'ReferenceBlock');
            if ~isempty(rt), line = [line '  ← ' rt]; end
        catch, end
        fprintf('%s\n', line);
    end
    % From Workspace 源块参数
    fw = find_system(mdl, 'BlockType','FromWorkspace');
    for j = 1:numel(fw)
        fprintf('FromWorkspace "%s": VariableName=%s  SampleTime=%s\n', ...
            fw{j}, get_param(fw{j},'VariableName'), get_param(fw{j},'SampleTime'));
    end
    % 仿真时长/求解器
    fprintf('StopTime=%s Solver=%s\n', get_param(mdl,'StopTime'), get_param(mdl,'Solver'));
    close_system(mdl, 0);
catch ME
    fprintf('模型加载失败: %s\n', ME.message);
end
disp('=== probe done ===');
