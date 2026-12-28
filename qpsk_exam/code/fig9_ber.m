% fig9_ber.m —— 每帧 BER 曲线图（模板第三问"误码率截图"用）
% 用法：先跑 exam_offline/exam_live 得到 R，再：
%       fig9_ber(R, 'figs_real/exam_live_500MHz_g20_xxx/fig9_ber_per_frame.png')
%       fig9_ber(R)  → 存当前目录 fig9_ber_per_frame.png
function fig9_ber(R, outPng)
if nargin < 2 || isempty(outPng), outPng = 'fig9_ber_per_frame.png'; end
bers = [R.frames.berMask];
n = numel(bers);
fig = figure('Visible','off','Position',[60 60 1000 460]);
stem(1:n, max(bers, 1e-4), 'filled', 'Color', [.2 .4 .8]); hold on;
yline(1e-2, 'r--', 'BER 10^{-2}', 'LabelHorizontalAlignment','left');
yline(0.5, 'm:', 'BER 0.5（假锁/旁瓣）');
set(gca, 'YScale', 'log'); ylim([1e-4 1]);
grid on; xlabel('帧序号'); ylabel('报文体 BER');
nTrue = sum(bers < 0.01);
title(sprintf(['每帧报文体误码率：共 %d 帧，真锁 %d 帧（%.1f%%），' ...
    '最佳 BER=%.4g，帧长 %d 符号，口令 ''%s'''], ...
    n, nTrue, 100*nTrue/max(1,n), R.berBest, R.frameSize, R.detectedMsg));
print(fig, '-dpng', '-r110', outPng);
close(fig);
fprintf('[fig9] BER 图已存 %s（真锁 %d/%d，最佳 %.4g）\n', outPng, nTrue, n, R.berBest);
end
