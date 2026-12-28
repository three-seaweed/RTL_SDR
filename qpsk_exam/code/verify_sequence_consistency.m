% verify_sequence_consistency.m —— 发端参考序列 vs 我的重建序列 码点级一致性核对
% 检查三件事：
%   A. MATLAB sprintf('\n') 的真实码值（是否自动加 CR=13？）
%   B. cuinan init 的 MessageBits 前 30 条解码字符 vs 我按同口令重建的字符——逐码点比对
%   C. 真实信号解出的载荷流码点（客观第三方）vs 两种口令假设的重建流
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

%% A. MATLAB sprintf 换行行为实证
v1 = sprintf('\n');
v2 = sprintf('%s %03d\n', '20161217', 0);
fprintf('[A] sprintf(''\\n'')  长度=%d  码值=%d  （13=CR, 10=LF；若被自动加 CR 则长度=2）\n', numel(v1), double(v1));
fprintf('[A] sprintf 一条报文：');
fprintf('%d ', double(v2));
fprintf('  ← 长度 %d（8 口令+1 空格+3 编号+1 换行），末位=%d 即纯 LF（无 CR）\n\n', ...
    numel(v2), double(v2(end)));

%% B. cuinan init 参考流 vs 我的重建（同口令 20161217，13 字符/条）
sp = sdruqpskreceiver_init(false);               % 跑 cuinan 原版 init
bitsInit = sp.MessageBits;                        % init 生成的参考比特（写死 100 条）
n30 = 30*13*7;                                    % 前 30 条 = 2730 bit
b1 = bitsInit(1:n30);
txtInit = reshape(char(bi2de(reshape(b1, 7, []).', 'left-msb')), 1, []);

msgSet2 = zeros(30*13, 1);
for k = 0:29
    msgSet2(k*13 + (1:13)) = sprintf('20161217 %03d\n', k);
end
b2 = de2bi(msgSet2, 7, 'left-msb')';  b2 = b2(:);
txtMine = reshape(char(bi2de(reshape(b2, 7, []).', 'left-msb')), 1, []);

fprintf('[B1] init 前 40 码点：');
fprintf('%d ', double(txtInit(1:40)));
fprintf('\n[B2] 我的重建前 40 码点：');
fprintf('%d ', double(txtMine(1:40)));
fprintf('\n[B3] init vs 我的重建（20161217，13 字符/条）：差异数 = %d / %d\n', ...
    sum(double(txtInit(1:numel(txtMine))) ~= txtMine), numel(txtMine));

%% C. 真实信号解出载荷流 vs 两种口令假设的重建流
S = load('qpsk450_g20_20261217_125537.mat');
Fs = S.FsADC;
x  = double(S.x16(1:round(4*Fs))) / 32767;  x = x(:);
P = struct('Rsym', 0.3e6, 'Message', 'WSXRFVYHN', 'NMsg', 30, 'Verbose', false);
R = qpsk_rx_process(x, Fs, P);
assert(~isempty(R.frames), '帧同步失败');
m0 = R.frames(R.bestFrameIdx).start;
barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
ref = barker(:) .* exp(-1j*3*pi/4);
fr = R.yCarr(m0 : m0 + R.frameSize - 1);
phiHat = angle(sum(fr(1:13) .* conj(ref)));
frRot  = fr .* exp(-1j*phiHat);
sIdx = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
gBits = [0 0; 0 1; 1 1; 1 0];
rxBits = reshape(gBits(sIdx+1, :).', [], 1);
dsc = comm.Descrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], ...
    'InitialConditions', [0 0 0 0]);
payBits = dsc(rxBits(27 : 27+2*(R.frameSize-13)-1));
txtReal = reshape(char(bi2de(reshape(payBits, 7, []).', 'left-msb')), 1, []);

fprintf('\n[C1] 真实解出流前 42 码点：\n');
for k = 1:min(42, numel(txtReal))
    c = txtReal(k);
    if c == 10, nm='\\n'; elseif c==13, nm='\\r'; elseif c==32, nm='SP'; else, nm=c; end
    fprintf('%2d:%02X(%s)  ', k, double(c), nm);
    if mod(k,6)==0, fprintf('\n'); end
end
fprintf('\n[C2] \\n 数量=%d，\\r 数量=%d，总字符=%d（=帧长%d符号×2-26头 /7=%d ✓）\n', ...
    sum(txtReal==10), sum(txtReal==13), numel(txtReal), R.frameSize, 2*(R.frameSize-13)/7);

% 与两种口令假设的重建流比对（等长段）
for cand = {'20161217', 'WSXRFVYHN'}
    m = cand{1};
    mL = numel(m) + 5;
    nPay = 30 * mL * 7;
    msgSet3 = zeros(30*mL, 1);
    for kk = 0:29
        msgSet3(kk*mL + (1:mL)) = sprintf('%s %03d\n', m, kk);
    end
    b3 = de2bi(msgSet3, 7, 'left-msb')';  b3 = b3(:);
    txt3 = reshape(char(bi2de(reshape(b3, 7, []).', 'left-msb')), 1, []);
    nC = min(numel(txt3), numel(txtReal));
    err = sum(double(txtReal(1:nC)) ~= double(txt3(1:nC)));
    fprintf('[C3] 假设口令 ''%s''（%d 字符/条，帧长应为 %d 符号）：与解出流前 %d 字符比对，差异 %d/%d (%.1f%%)\n', ...
        m, mL, 13+ (mL-5)*15, nC, err, nC, 100*err/nC);
end
disp('=== verify_sequence_consistency done ===');
