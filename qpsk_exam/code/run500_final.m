% run500_final.m —— 500 提高难度信号最终验证一条龙
% 1) 500 全量解调 + fig9 每帧 BER 图（模板第三问"误码率截图"）
% 2) 420 12 s 回归快验（确认新定标/口令推断逻辑不破坏旧场景）
R = exam_offline('data\exam_live_500MHz_g20_20261224_103031.mat');
outDir = fullfile('figs_real', 'exam_live_500MHz_g20_20261224_103031');
fig9_ber_snippet(fullfile(outDir,'decoded.txt'), fullfile(outDir,'fig9_ber_per_frame.png'), 10711, 60);

R2 = exam_offline('exam_live_420MHz_g20_20261224_100935.mat', 12);
disp('=== run500_final ALL DONE ===');
