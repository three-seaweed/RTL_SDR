% 重画 500 每帧 BER 示意（60 帧；标题带全量统计）
addpath('code');
CFG = config();
if ~exist('figs_custom', 'dir'), mkdir('figs_custom'); end
fig9_ber_snippet(fullfile('results', '500MHz', 'decoded.txt'), ...
    fullfile('figs_custom', 'fig9_ber_per_frame.png'), 10711, 60);
