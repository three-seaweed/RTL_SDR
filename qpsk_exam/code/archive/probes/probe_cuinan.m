% probe_cuinan.m —— 勘察崔楠版模型：两个同步环的当前参数与原版差异
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
mdl = 'sdruqpskrx_R2017b';
load_system(fullfile(dir_, [mdl '.slx']));

% 回调引用哪个 init？
fprintf('=== 回调 ===\n');
for c = {'InitFcn','PreLoadFcn'}
    fprintf('%s: %s\n', c{1}, get_param(mdl, c{1}));
end

% 顶层块清单（与原版对比是否一致）
blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
fprintf('\n=== 顶层块（%d 个）===\n', numel(blks));
for j = 1:numel(blks)
    fprintf('  %s  [%s]\n', strrep(blks{j}, [mdl '/'], ''), get_param(blks{j}, 'BlockType'));
end

% 两个同步块的当前参数（重点：阻尼系数与带宽是否硬编码错误值）
fprintf('\n=== 同步块参数 ===\n');
names = {'Timing Recovery', 'Fine Frequency Compensation'};
for n = 1:numel(names)
    hits = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
    for j = 1:numel(hits)
        nm = strrep(hits{j}, [mdl '/'], '');
        if strcmp(strrep(nm, newline, ' '), names{n})
            fprintf('--- %s ---\n', names{n});
            dp = get_param(hits{j}, 'DialogParameters');
            fn = fieldnames(dp);
            for m = 1:numel(fn)
                try
                    v = get_param(hits{j}, fn{m});
                    if ischar(v) && ~isempty(v)
                        fprintf('  %-28s = %s\n', fn{m}, strrep(v, newline, ' '));
                    end
                catch
                end
            end
        end
    end
end

% RTL 块参数（确认采样率链路）
fprintf('\n=== RTL-SDR 块参数 ===\n');
rtl = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
for j = 1:numel(rtl)
    try
        rt = get_param(rtl{j}, 'ReferenceBlock');
        if ~isempty(rt) && contains(rt, 'sdrrlib')
            dp = get_param(rtl{j}, 'DialogParameters');
            fn = fieldnames(dp);
            for m = 1:numel(fn)
                try
                    v = get_param(rtl{j}, fn{m});
                    if ischar(v) && (contains(v, 'sdrqpskrx') || contains(v, 'e6') || contains(v, '\d') == false && ~isempty(v) && ~strcmp(v,'off') && ~strcmp(v,'on'))
                        fprintf('  %-24s = %s\n', fn{m}, strrep(v, newline, ' '));
                    end
                catch
                end
            end
        end
    catch
    end
end
close_system(mdl, 0);
disp('=== probe_cuinan done ===');
