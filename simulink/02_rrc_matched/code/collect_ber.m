% Collect per-case BER results, generate BER curve figure.
wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd); fs = 100e6; R = 10; NL = char(10);
eblist = [0 2 4 6 8 10];
res = zeros(numel(eblist), 4, 3);
for c = 1:3
    S = load(fullfile(wd, sprintf('ber_case%d.mat', c)));
    res(:, :, c) = S.res;
end
save(fullfile(wd, 'ber_results.mat'), 'res', 'eblist');

cs = {'k', 'r', 'b'};
names = {'情况1：发端成形+收端匹配（匹配滤波）', '情况2：跨过发端成形滤波器', '情况3：跨过收端匹配滤波器'};
fh = figure('Visible', 'off', 'Position', [100 100 860 460]); hold on;
berth = qfunc(sqrt(2 * 10 .^ (eblist / 10)));
semilogy(eblist, berth, 'k--', 'LineWidth', 1.2);
mk = {'o', 's', '^'};
leg = {'QPSK 理论值 P_b=Q(\surd2E_b/N_0)（Gray 映射）'};
for c = 1:3
    semilogy(res(:,1,c), res(:,2,c), ['-' mk{c}], 'LineWidth', 1, 'MarkerFaceColor', 'w');
    leg{end+1} = names{c}; %#ok<SAGROW>
end
grid on; set(gca, 'YScale', 'log'); ylim([1e-6 1]); xlabel('E_b/N_0 (dB)'); ylabel('误比特率 BER');
legend(leg, 'Location', 'southwest', 'FontSize', 8);
title('误码率性能：三种滤波器配置 vs QPSK 理论曲线');
saveas(fh, fullfile(wd, 'ber_curves.png')); close(fh);

% numbers table for the report
for c = 1:3
    for k = 1:numel(eblist)
        fprintf('TABLE case%d %g %g %d %d\n', c, res(k,1,c), res(k,2,c), res(k,3,c), res(k,4,c));
    end
end
fprintf('COLLECT_DONE\n');
