% brute_force_convention.m —— 暴力枚举判决/映射/加扰约定组合（明文攻击）
% 已知：帧同步成功、解出文本结构对（XXX 000 格式）但报文头乱
% 枚举：8 星座变形（4 旋转×±共轭）× 2 比特序 × 2 映射表 × 2 解扰开关 = 32 组合
% 打分：解码文本可打印 ASCII 比例（真实报文应为 100% 可打印）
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
fr = R.yCarr(m0 : m0 + R.frameSize - 1);
fprintf('帧 m0=%d，%d 符号\n', m0, numel(fr));

Lb = 13;  nPay = 30*13*7;  frameSize = R.frameSize;
rots   = [0, pi/2, pi, -pi/2];
conjs  = [1, -1];
orders = {'MSB', 'LSB'};                       % b0*2+b1 vs b1*2+b0
maps   = {'gray', 'bin'};                      % Gray 表 vs 自然二进制
desc   = {'on', 'off'};
results = struct('score', {}, 'desc', {}, 'rot', {}, 'cj', {}, 'ord', {}, 'map', {}, 'head', {});
n = 0;
for rr = 1:4
    for cj = conjs
        for orr = 1:2
            for mp = 1:2
                frT = fr * exp(1j*rots(rr)) * cj;
                ang = angle(frT);
                if mp == 1    % π/4 偏置假设
                    sIdx = mod(round((ang - pi/4)/(pi/2)), 4);
                else          % 0 偏置假设
                    sIdx = mod(round(ang/(pi/2)), 4);
                end
                if mp == 1 && strcmp(maps{mp}, 'gray'), gB = [0 0; 0 1; 1 1; 1 0];
                elseif mp == 2
                    gB = [0 0; 0 1; 1 0; 1 1];      % 自然二进制（0 偏置星座序）
                    sIdx = mod(round(ang/(pi/2)), 4);
                end
                if orr == 1
                    bits2 = gB(sIdx+1, :).';        % (b0,b1) 序
                else
                    bits2 = flipud(gB(sIdx+1, :).');% (b1,b0) 序
                end
                rxBits = reshape(bits2, [], 1);
                for dd = 1:2
                    if strcmp(desc{dd}, 'on')
                        dsc = comm.Descrambler('CalculationBase', 2, ...
                            'Polynomial', [1 1 1 0 1], 'InitialConditions', [0 0 0 0]);
                        pay = dsc(rxBits(2*Lb+1 : 2*Lb+nPay));
                    else
                        pay = rxBits(2*Lb+1 : 2*Lb+nPay);
                    end
                    txt = reshape(char(bi2de(reshape(pay, 7, []).', 'left-msb')), 1, []);
                    printable = sum(isstrprop(txt, 'print') | txt == ' ') / numel(txt);
                    n = n + 1;
                    results(n) = struct('score', printable, 'desc', desc{dd}, ...
                        'rot', rad2deg(rots(rr)), 'cj', cj, 'ord', orders{orr}, ...
                        'map', mp, 'head', txt(1:min(end, 40)));
                end
            end
        end
    end
end
[~, ord] = sort([results.score], 'descend');
fprintf('\n===== 可打印比例 TOP 8 =====\n');
for k = 1:min(8, numel(ord))
    r = results(ord(k));
    hd = r.head; hd(strfind(hd, sprintf('\n'))) = [];
    fprintf('score=%.2f  desc=%s rot=%+.0f° cj=%+d ord=%s map=%d\n  %s\n', ...
        r.score, r.desc, r.rot, r.cj, r.ord, r.map, hd);
end
disp('=== brute_force_convention done ===');
