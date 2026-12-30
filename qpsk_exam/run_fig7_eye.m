% 重画眼图（原始样本/符号 + x^4 局部 CFO 精估；2sps 画法看不出眼睛）——默认用基础版录制
addpath('code');
CFG = config();
if ~exist('figs_custom', 'dir'), mkdir('figs_custom'); end
if isempty(CFG.MatBasic) || ~exist(CFG.MatBasic, 'file')
    error('找不到基础版录制文件——先运行 run_basic_live 采集');
end
fig7_eye_8sps(CFG.MatBasic, fullfile('figs_custom', 'fig7_eye.png'), 12, 300, 2);
