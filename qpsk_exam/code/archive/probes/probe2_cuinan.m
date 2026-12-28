% probe2_cuinan.m —— 全参数打印：两个同步环 + 成形/检测块（崔楠版 vs 原版对照）
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
mdl = 'sdruqpskrx_R2017b';
load_system(fullfile(dir_, [mdl '.slx']));

focus = {'Timing Recovery', 'Fine Frequency Compensation', ...
         'Raised Cosine Receive Filter', 'Preamble Detector', 'Frame Synchronizer', 'AGC'};
hits = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
for n = 1:numel(focus)
    for j = 1:numel(hits)
        nm = strrep(hits{j}, [mdl '/'], '');
        nm = strrep(nm, newline, ' ');
        nm = strrep(nm, '  ', ' ');                 % 块名内换行可能带两空格
        if ~contains(nm, focus{n}), continue; end
        fprintf('--- %s  (路径: %s) ---\n', nm, strrep(hits{j}, newline, '\n'));
        try
            dp = get_param(hits{j}, 'DialogParameters');
            fn = fieldnames(dp);
            for m = 1:numel(fn)
                try
                    v = get_param(hits{j}, fn{m});
                    if ischar(v) && ~isempty(v) && ~strcmp(v,'off') && ~strcmp(v,'on')
                        fprintf('  %-28s = %s\n', fn{m}, strrep(v, newline, ' '));
                    end
                catch
                end
            end
        catch
        end
        fprintf('\n');
    end
end
close_system(mdl, 0);
disp('=== probe2_cuinan done ===');
