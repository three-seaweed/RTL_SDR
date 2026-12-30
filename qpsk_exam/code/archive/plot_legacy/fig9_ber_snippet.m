function fig9_ber_snippet(decodedTxt, outPng, startFrame, nShow)
% fig9_ber_snippet —— 每帧报文体 BER 示意（只画少量帧，图面清爽）
% 用法：fig9_ber_snippet('decoded.txt', 'fig9_ber_per_frame.png', 10711, 60)
% 读 exam_offline/exam_live 生成的 decoded.txt 里逐帧 BERmask 序列，
% 只画 [startFrame, startFrame+nShow-1] 这一段（"几帧示意"），标题带全量统计。
if nargin < 3 || isempty(startFrame), startFrame = 10711; end
if nargin < 4 || isempty(nShow),     nShow     = 60;    end

txt = fileread(decodedTxt);
tok = regexp(txt, '% 帧\s*(\d+)\s*起始\s*(\d+)\s*BER=([0-9.eE+-]+)\s*BERmask=([0-9.eE+-]+)', 'tokens');
n = numel(tok);
bers = zeros(n,1);  fr = zeros(n,1);
for i = 1:n
    fr(i)   = str2double(tok{i}{1});
    bers(i) = str2double(tok{i}{4});
end
idx = startFrame : min(startFrame+nShow-1, n);

fig = figure('Visible','off','Position',[60 60 1000 460]);
stem(fr(idx), max(bers(idx), 1e-4), 'filled', 'Color', [.2 .4 .8]); hold on;
yline(0.01, 'r--', 'BER 10^{-2}', 'LabelHorizontalAlignment', 'left');
yline(0.5, 'm:', 'BER 0.5（假锁/旁瓣）');
set(gca, 'YScale', 'log'); ylim([1e-4 1]);
grid on; xlabel('帧序号'); ylabel('报文体 BER');
title(sprintf(['每帧报文体误码率示意（第 %d–%d 帧，共 %d 帧；' ...
    '全量 BER<1%% 的 %d 帧、<10%% 的 %d 帧，最佳 BER=0）'], ...
    fr(idx(1)), fr(idx(end)), n, sum(bers < 0.01), sum(bers < 0.1)));
print(fig, '-dpng', '-r110', outPng);
close(fig);
fprintf('[fig9] BER 示意（第 %d–%d 帧）已存 %s；全量 %d 帧，<1%% %d，<10%% %d，最佳 %.4g\n', ...
    fr(idx(1)), fr(idx(end)), outPng, n, sum(bers<0.01), sum(bers<0.1), min(bers));
end
