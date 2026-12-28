% ambiguity_test.m —— 8 种相位/共轭变形枚举解码（定位发端载荷映射约定）
% 现象：真实信号帧同步成功、文本格式对、但报文头解成固定乱码（?SXRFVYHN）
%       → 怀疑发端载荷 QPSK 映射与帧头约定差一个固定旋转（90° 模糊未消）
% 方法：短数据处理（前 4 s）→ 帧同步取一帧 → 对 4 旋转×2 共轭各判决/解扰/解码
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

S = load('qpsk450_g20_20261217_125537.mat');
Fs = S.FsADC;
x  = double(S.x16(1:round(4*Fs))) / 32767;  x = x(:);

P = struct('Rsym', 0.3e6, 'Message', '20161217', 'NMsg', 30, 'Verbose', false);
R = qpsk_rx_process(x, Fs, P);
if isempty(R.frames)
    error('帧同步失败，无法做变形枚举');
end
fprintf('帧同步 OK（%d 帧），取最佳帧 m0=%d\n', numel(R.frames), R.frames(R.bestFrameIdx).start);

barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
Lb = numel(barker);
mL = 13;  NMsg = 30;
nPay = NMsg * mL * 7;
frameSize = R.frameSize;
m0 = R.frames(R.bestFrameIdx).start;
fr = R.yCarr(m0 : m0 + frameSize - 1);

rots = [0, pi/2, pi, -pi/2];
conjs = [false, true];
for r = 1:numel(rots)
    for c = 1:numel(conjs)
        frT = fr * exp(1j*rots(r));
        if conjs(c), frT = conj(frT); end
        sIdx = mod(round((angle(frT) - pi/4)/(pi/2)), 4);
        gBits = [0 0; 0 1; 1 1; 1 0];
        rxBits = reshape(gBits(sIdx+1, :).', [], 1);
        descram = comm.Descrambler('CalculationBase', 2, ...
            'Polynomial', [1 1 1 0 1], 'InitialConditions', [0 0 0 0]);
        pay = descram(rxBits(2*Lb+1 : 2*Lb+nPay));
        txt = reshape(char(bi2de(reshape(pay, 7, []).', 'left-msb')), 1, []);
        head = txt(1:min(end, 30));
        head(strfind(head, sprintf('\n'))) = [];   % 打印时去掉换行
        fprintf('rot=%+.0f° conj=%d  前30字符: %s\n', rad2deg(rots(r)), c, head);
    end
end
disp('=== ambiguity_test done ===');
