% run_cuinan_selftest.m —— 自写接收机跑崔楠协议测试信号（交叉验证）
% 协议：300 kBaud、报文 '20161217'、30 条/帧（帧长自动定标应给出 1378 符号）
S = load('cuinan_test.mat');
ts = S.ts;
d  = ts.Data;
dt = ts.Time(2) - ts.Time(1);
x  = reshape(d.', [], 1);
Fs = size(d,2) / dt;
fprintf('数据：%d 帧 × %d 采样，Fs=%.6g Hz\n', size(d,1), size(d,2), Fs);

P = struct('Rsym', 0.3e6, 'Message', '20161217', 'NMsg', 30);
R = qpsk_rx_process(x, Fs, P);

if ~isempty(R.frames)
    fb = R.frames(R.bestFrameIdx);
    fprintf('\n===== 自写接收机结果 =====\n');
    fprintf('帧符号数=%d（期望 1378），每帧 %d 条，起始编号 %03d\n', ...
        R.frameSize, R.NMsg, fb.cnt);
    fprintf('最佳帧 BER=%.4g（报文体 %.4g），解码文本：\n%s', fb.ber, fb.berMask, fb.text);
else
    fprintf('未解出帧！粗频偏=%.2f kHz\n', R.cOffEst/1e3);
end
disp('=== run_cuinan_selftest done ===');
