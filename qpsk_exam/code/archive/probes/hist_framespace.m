% hist_framespace.m —— 帧周期直方图裁决：通过 Barker 头校验的峰间距分布
% 分歧：按 init 占位（8 字符报文）帧长应为 1378 符号；
%       按解码反推（9 字符 WSXRFVYHN）帧长应为 1483 符号。
% 峰间距是客观测量（与明文假设无关），直方图直接裁决。
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

S = load('qpsk450_g20_20261217_125537.mat');
Fs = S.FsADC;
x  = double(S.x16(1:round(4*Fs))) / 32767;  x = x(:);
P = struct('Rsym', 0.3e6, 'Message', 'WSXRFVYHN', 'NMsg', 30, 'Verbose', false);
R = qpsk_rx_process(x, Fs, P);
assert(~isempty(R.peaks), '无峰');

dP = diff(R.peaks);                              % 通过头校验的峰间距
fprintf('通过头校验峰数：%d，间距样本数：%d\n', numel(R.peaks), numel(dP));
edges = 1250:5:1650;
h = histcounts(dP, edges);
for e = 1:numel(h)
    if h(e) > 0
        fprintf('  间距 %4d~%4d 符号：%d 次\n', edges(e), edges(e+1), h(e));
    end
end
[modeCnt, modeIdx] = max(h);
fprintf('>>> 最常见间距：%d~%d 符号（出现 %d 次）<<<\n', ...
    edges(modeIdx), edges(modeIdx+1), modeCnt);
fprintf('>>> 帧周期裁决：1378（8 字符报文假设）vs 1483（9 字符报文实测）<<<\n');

fig = figure('Visible','off','Position',[60 60 900 420]);
histogram(dP, edges); hold on;
xline(1378, 'r--', '1378（8字符假设）');
xline(1483, 'b--', '1483（9字符反推）');
grid on; xlabel('通过头校验的峰间距（符号）'); ylabel('次数');
title('帧周期直方图（4 s 数据）');
print(fig, '-dpng', '-r110', 'frame_period_hist.png');
close(fig);
disp('=== hist_framespace done ===');
