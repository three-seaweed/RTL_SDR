% known_plaintext_attack.m —— 已知明文攻击（口令=20161217 已确认）
% 明文：'20161217 %03d\n' ×30（13 字符/条 ×7bit = 91 bit/条，载荷 2730 bit）
% 穷举维度：
%   载荷起点偏移 24~32 bit（帧头长度假设 26±k）
%   解扰初相：[0 0 0 0] + 15 种非零 4bit 初相（发端 Scrambler 初相可能非零）
%   处理：解扰 / 不解扰（发端可能根本没加扰）
% 输出：每组合的比特差错率排序，最低者即真实发端配置
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

S = load('qpsk450_g20_20261217_125537.mat');
Fs = S.FsADC;
x  = double(S.x16(1:round(4*Fs))) / 32767;  x = x(:);
P = struct('Rsym', 0.3e6, 'Message', '20161217', 'NMsg', 30, 'Verbose', false);
R = qpsk_rx_process(x, Fs, P);
assert(~isempty(R.frames), '帧同步失败');

m0 = R.frames(R.bestFrameIdx).start;
barker = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
ref = barker(:) .* exp(-1j*3*pi/4);
fr  = R.yCarr(m0 : m0 + R.frameSize - 1);
phiHat = angle(sum(fr(1:13) .* conj(ref)));
frRot  = fr .* exp(-1j*phiHat);
sIdx   = mod(round((angle(frRot) - pi/4)/(pi/2)), 4);
gBits  = [0 0; 0 1; 1 1; 1 0];
rxAll  = reshape(gBits(sIdx+1, :).', [], 1);     % 解调原始比特（含帧头）
nPay   = 30*13*7;

% 理想明文 bit
msgSet = zeros(30*13, 1);
for kk = 0:29
    msgSet(kk*13 + (1:13)) = sprintf('20161217 %03d\n', kk);
end
txB = de2bi(msgSet, 7, 'left-msb')';  txB = txB(:);

% 穷举
inits = [0 0 0 0];
for a = 0:15
    inits = [inits; de2bi(a, 4, 'left-msb')]; %#ok<AGROW>
end
results = struct('err', {}, 'off', {}, 'init', {}, 'desc', {});
n = 0;
for off = 22:34                                  % 载荷起点（帧头 26±k bit）
    if off + nPay > numel(rxAll), continue; end  % 越界保护
    for ip = 1:size(inits,1)
        for dd = 1:2
            seg = rxAll(off+1 : off+nPay);
            if dd == 1
                dsc = comm.Descrambler('CalculationBase', 2, ...
                    'Polynomial', [1 1 1 0 1], 'InitialConditions', inits(ip,:));
                pay = dsc(seg);
            else
                pay = seg;
            end
            err = sum(pay ~= txB);
            n = n + 1;
            results(n) = struct('err', err, 'off', off, ...
                'init', sprintf('%d%d%d%d', inits(ip,:)), 'desc', dd); %#ok<AGROW>
        end
    end
end
[~, ord] = sort([results.err]);
fprintf('===== 最低差错组合 TOP 10（载荷 %d bit）=====\n', nPay);
for k = 1:min(10, numel(ord))
    r = results(ord(k));
    fprintf('差错 %4d/%d (%.1f%%)  起点=%d  初相=%s  解扰=%s\n', ...
        r.err, nPay, 100*r.err/nPay, r.off, r.init, ...
        iif(r.desc==1, '是', '否'));
end
% 差错最小组合的差错序列自相关（判断是否周期 LFSR 模式）
best = results(ord(1));
seg = rxAll(best.off+1 : best.off+nPay);
if best.desc == 1
    dsc = comm.Descrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], ...
        'InitialConditions', sscanf(sprintf('%d', 0), '%d')); %#ok<NASGU>
    dsc = comm.Descrambler('CalculationBase', 2, 'Polynomial', [1 1 1 0 1], ...
        'InitialConditions', de2bi(0, 4, 'left-msb'));
    pay = dsc(seg);
else
    pay = seg;
end
xorSeq = double(pay ~= txB);
ac = real(ifft(abs(fft(xorSeq - mean(xorSeq))).^2)) / numel(xorSeq);
[~, pk] = max(ac(16:200));
fprintf('\n最小差错组合的差错序列自相关：峰值 %.3f @滞后 %d（>0.3 提示周期结构）\n', ...
    ac(15+pk)/max(ac(2:end)), 15+pk);
disp('=== known_plaintext_attack done ===');

function s = iif(c, a, b)
if c, s = a; else, s = b; end
end
