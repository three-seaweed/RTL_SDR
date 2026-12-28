% 重画 420 眼图（8 样本/符号 + x^4 局部 CFO 精估；2sps 画法看不出眼睛）
addpath('code');
CFG = config();
if ~exist('figs_custom', 'dir'), mkdir('figs_custom'); end
fig7_eye_8sps(CFG.Mat420, fullfile('figs_custom', 'fig7_eye.png'), 12, 300, 2);
