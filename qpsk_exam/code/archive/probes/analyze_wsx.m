% analyze_wsx.m —— 真实信号解码深度分析：码点 dump + 跨帧编号连续性 + 滑动对齐
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

S = load('qpsk450_g20_20261217_125537.mat');
Fs = S.FsADC;
x  = double(S.x16(1:round(4*Fs))) / 32767;  x = x(:);
P = struct('Rsym', 0.3e6, 'Message', 'SXRFVYHN', 'NMsg', 30, 'Verbose', false);
R = qpsk_rx_process(x, Fs, P);
assert(~isempty(R.frames), '帧同步失败');

fb = R.frames(R.bestFrameIdx);
t  = reshape(fb.text, 1, []);
fprintf('===== 最佳帧 text 码点 dump（前 60 字符）=====\n');
for k = 1:min(60, numel(t))
    fprintf('%2d:%c(%02X)  ', k, t(k), t(k));
    if mod(k,6)==0, fprintf('\n'); end
end
fprintf('\n\text 中 \\n 数量=%d，总字符=%d\n', sum(t==sprintf('\n')), numel(t));

% ===== 跨帧编号连续性：每帧解码文本的首个 'XXX' 编号 =====
fprintf('\n===== 前 20 帧首行编号（验证跨帧连续 000,030,060...）=====\n');
for k = 1:min(20, numel(R.frames))
    tk = reshape(R.frames(k).text, 1, []);
    seg = tk(1:min(13, numel(tk)));
    seg(seg==sprintf('\n')) = ' ';
    fprintf('帧%3d: %s\n', k, seg);
end

% ===== 滑动对齐攻击：解扰输出 bit 与理想明文 bit 的最佳偏移 =====
% 用当前解码约定的解扰前/后比特做 0~27 偏移扫描
theta = -3*pi/4;
ref = barker_ref();  %#ok<NASGU>
gBits = [0 0; 0 1; 1 1; 1 0];
m0 = R.frames(R.bestFrameIdx).start;
fr = R.yCarr(m0 : m0 + R.frameSize - 1);
phiHat = angle(sum(fr(1:13) .* conj(barker_ref())));
frRot  = fr .* exp(-1j*phiHat);
sIdx = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
rxBits = reshape(gBits(sIdx+1, :).', [], 1);
nPay = 30*13*7;
descram = comm.Descrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], ...
    'InitialConditions', [0 0 0 0]);
pay = descram(rxBits(27:27+nPay-1));

% 理想明文（两种候选报文头）
for cand = {'SXRFVYHN', 'WSXRFVYHN'}
    m = cand{1};
    for fmt = 1:2                                % 1: '%s %03d\n'  2: '%s %03d'
        if fmt==1
            msgSet = zeros(30*13,1);
            for kk=0:29, msgSet(kk*13+(1:13)) = sprintf('%s %03d\n', m, kk); end
        else
            msgSet = zeros(30*12,1);
            for kk=0:29, msgSet(kk*12+(1:12)) = sprintf('%s %03d', m, kk); end
        end
        txB = de2bi(msgSet, 7, 'left-msb')';  txB = txB(:);
        nCmp = min(numel(txB), numel(pay));
        fprintf('\n候选明文 %s（fmt=%d，%d bit vs 解出 %d bit）:\n', m, fmt, numel(txB), numel(pay));
        for off = 0:min(27, numel(pay)-nCmp)
            seg = pay(1+off : off+nCmp);
            err = sum(seg ~= txB);
            if err < nCmp*0.15
                fprintf('  偏移 %d bit：差错 %d/%d (%.2f%%)\n', off, err, nCmp, 100*err/nCmp);
            end
        end
        % 最小差错
        errs = zeros(1, 28);
        for off = 0:27
            if off+nCmp <= numel(pay)
                errs(off+1) = sum(pay(1+off:off+nCmp) ~= txB);
            else
                errs(off+1) = nCmp;
            end
        end
        [e0, i0] = min(errs);
        fprintf('  最小差错 %.0f/%d (%.1f%%) @偏移 %d\n', e0, nCmp, 100*e0/nCmp, i0-1);
    end
end
disp('=== analyze_wsx done ===');

function b = barker_ref()
b = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1].' .* exp(-1j*3*pi/4);
end
