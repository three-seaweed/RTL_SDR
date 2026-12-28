function run_stereo_separation
%RUN_STEREO_SEPARATION  运行声道分离模型并完成实验任务(5)的后处理（手册方案）
%
% 模型为手册图4方案：Discrete FIR Filter 块（自设计 Kaiser 线性相位系数）做
% ②低通/③导频带通/⑤38k载波带通/⑦低通，Product 倍频与相干乘积，⑧增益G，
% L/R -> Downsample(5) -> 归一Gain -> To Multimedia File(L.wav/R.wav) + 扬声器⑨。
% 两遍仿真：第一遍 G 为解析预标定值、归一增益用小占位值，测得 38k 载波锁相
% 复幅度 Ĉ 与相位误差 ψ 后精标 G = 1/(|Ĉ|·cosψ)，并测音频峰值定归一增益；
% 第二遍正式写 L.wav / R.wav 并实时播放。
%
% 输入：../data/rtl_data.mat；输出：../L.wav、../R.wav、results/fig4~fig9*.png

root = fileparts(mfilename('fullpath'));
cd(root);
fs = 240000;
GAIN0 = 1e-5;    % 第一遍的占位归一增益（防止扬声器/削波）

%% ---------- 1. 加载数据 ----------
S = load(fullfile(root, '..', 'data', 'rtl_data.mat'));
ts = S.rtlsdr_data;
iq = reshape(ts.Data.', [], 1);
assignin('base', 'rtlsdr_data', ts);

%% ---------- 2. 滤波器设计 + 相位相干校验（脚本侧解析） ----------
hp = fir_design('bpf', fs, 18700, 19300, 255, 5.0);   % ③ 导频带通，延时 127
hc = fir_design('bpf', fs, 36500, 39500, 227, 5.0);   % ⑤ 38k 载波带通，延时 113
hl = fir_design('lpf', fs, 15000, 18000, 255, 5.0);   % ②/⑦ 0-15k 低通，延时 127
tau_sum = (length(hp)-1)/2 + (length(hc)-1)/2;
coh = 38000*tau_sum/fs;
fprintf('相位相干条件: 38k*(127+113)/240k = %.6f (整数 => cos 相位误差 = +1)\n', coh);
assert(abs(coh - round(coh)) < 1e-9, '滤波器阶数不满足相位相干条件');
n1 = (0:numel(hp)-1)';
n2 = (0:numel(hc)-1)';
Hp = sum(hp .* exp(-2j*pi*19000/fs*n1));
Hc = sum(hc .* exp(-2j*pi*38000/fs*n2));
psi_design = angle(Hp^2 * Hc);
fprintf('解析预标定: |Hp(19k)|=%.4f, |Hc(38k)|=%.4f, ψ=%.2f°, cosψ=%.4f\n', ...
    abs(Hp), abs(Hc), psi_design*180/pi, cos(psi_design));

% 合成信号单元测试（验证相干链路增益与符号）
unit_test_carrier(fs, hp, hc, hl);

%% ---------- 3. 第一遍仿真（解析预标定 G + 占位归一增益） ----------
G1 = 4/(2882^2);   % 由导频典型幅度预标定（第二遍用实测精标）
fprintf('第一遍仿真（G=%.4g 预标定）...\n', G1);
make_stereo_separation_model(G1, GAIN0, GAIN0);
out = sim('fm_stereo_separation');
m  = frames_to_stream(out.get('m_log'), 2000);
pl = frames_to_stream(out.get('pilot_log'), 2000);
ca = frames_to_stream(out.get('carrier_log'), 2000);
Dw = frames_to_stream(out.get('D_raw_log'), 2000);
Sg = frames_to_stream(out.get('S_log'), 2000);
L48 = frames_to_stream(out.get('L48_log'), 400);
R48 = frames_to_stream(out.get('R48_log'), 400);
m = m - mean(m); Sg = Sg - mean(Sg); Dw = Dw - mean(Dw);

%% ---------- 4. 实测标定：载波幅度 C_a + 设计相位 -> 精确 G；音频峰值 -> 归一增益 ----------
% 真实相干相位误差 ψ_true = 2argHp + argHc 由滤波器设计保证（上式 psi_design，
% 合成信号单元测试已验证增益/符号），运行时只需实测载波峰值幅度 C_a：
%   D_raw = (C_a/2)·cosψ·(L-R)  =>  G = 2/(C_a·cosψ_design)
% 注：不能用 ca·conj(pa)^2 的相位来测 ψ——该比值会把导频 BPF 相位抵消，
% 只剩下 argHc（约 +45°），与真实相干相位是两个不同的量。
pa = analytic_sig(pl);
ca_sig = analytic_sig(ca);
C_a = median(abs(ca_sig));                % 载波峰值幅度（中位数抗噪）
A_p_est = median(abs(pa));                % 导频峰值幅度（BPF 输出）
Pc_th = A_p_est^2/2;                      % 理论载波峰值幅度（|Hp|=|Hc|≈1）
G2 = 2/(C_a * cos(psi_design));
fprintf(['实测标定: A_p(BPF输出)=%.0f Hz, C_a=%.4g (理论 %.4g, 偏差 %.1f%%)\n' ...
         'ψ_design=%.2f° (cos=%.4f) -> 精标增益 G = 2/(C_a·cosψ) = %.4g (预标定 %.4g)\n'], ...
        A_p_est, C_a, Pc_th, (C_a/Pc_th-1)*100, psi_design*180/pi, cos(psi_design), G2, G1);
scL = 0.9/max(abs(L48)) * GAIN0;
scR = 0.9/max(abs(R48)) * GAIN0;
fprintf('归一化增益: L=%.4g, R=%.4g\n', scL, scR);
write_meas({ ...
    '[分离] 相位相干条件 38k*240/240k', sprintf('%.1f (整数=相干)', coh);
    '[分离] 设计相位误差 ψ/cosψ', sprintf('%.2f° / %.4f', psi_design*180/pi, cos(psi_design));
    '[分离] 实测导频幅度(BPF输出)', sprintf('%.0f Hz', A_p_est);
    '[分离] 实测载波峰值幅度 C_a', sprintf('%.4g (理论 A_p^2/2 = %.4g, 偏差 %.1f%%)', C_a, Pc_th, (C_a/Pc_th-1)*100);
    '[分离] 精标增益 G = 2/(C_a·cosψ)', sprintf('%.4g', G2)});

%% ---------- 5. 第二遍仿真（写 L.wav/R.wav + 实时播放），必要时第三遍校正峰值 ----------
fprintf('第二遍仿真（扬声器实时播放 + 写 L.wav/R.wav）...\n');
make_stereo_separation_model(G2, scL, scR);
out = sim('fm_stereo_separation');
m  = frames_to_stream(out.get('m_log'), 2000);
Sg = frames_to_stream(out.get('S_log'), 2000);
Dw = frames_to_stream(out.get('D_raw_log'), 2000);
Ls = frames_to_stream(out.get('L_log_out'), 2000);
Rs = frames_to_stream(out.get('R_log_out'), 2000);
L48 = frames_to_stream(out.get('L48_log'), 400);
R48 = frames_to_stream(out.get('R48_log'), 400);
m = m - mean(m); Sg = Sg - mean(Sg); Ls = Ls - mean(Ls); Rs = Rs - mean(Rs);
D = G2*(Dw - mean(Dw));

% 峰值偏差 >2% 时做第三遍（wav 由模型内 To Multimedia File 写出，须在仿真时定准增益）
pkL = max(abs(L48)); pkR = max(abs(R48));
if abs(pkL - 0.9) > 0.02 || abs(pkR - 0.9) > 0.02
    scL = scL * (0.9/pkL);
    scR = scR * (0.9/pkR);
    fprintf('第三遍仿真（峰值校正: 归一L=%.4g, 归一R=%.4g）...\n', scL, scR);
    make_stereo_separation_model(G2, scL, scR);
    out = sim('fm_stereo_separation');
    m  = frames_to_stream(out.get('m_log'), 2000);
    Sg = frames_to_stream(out.get('S_log'), 2000);
    Dw = frames_to_stream(out.get('D_raw_log'), 2000);
    Ls = frames_to_stream(out.get('L_log_out'), 2000);
    Rs = frames_to_stream(out.get('R_log_out'), 2000);
    L48 = frames_to_stream(out.get('L48_log'), 400);
    R48 = frames_to_stream(out.get('R48_log'), 400);
    m = m - mean(m); Sg = Sg - mean(Sg); Ls = Ls - mean(Ls); Rs = Rs - mean(Rs);
    D = G2*(Dw - mean(Dw));
end

for f = {'L.wav', 'R.wav'}
    wf = fullfile(root, '..', f{1});
    if exist(wf, 'file')
        [yw, srw] = audioread(wf);
        fprintf('%s 已由模型内 To Multimedia File 写出: %d 样点 @%g Hz, 峰值 %.3f\n', ...
            f{1}, length(yw), srw, max(abs(yw)));
        write_meas({['[wav] ' f{1}], sprintf('%d 样点 @ %g Hz, 峰值 %.3f', length(yw), srw, max(abs(yw)))});
    else
        fprintf('%s 未产出!\n', f{1});
    end
end

%% ---------- 6. 校验 ----------
% 与模型1解调一致性（保证 wav 内容互相对应）
if exist(fullfile(root, 'demod_m.mat'), 'file')
    L1 = load(fullfile(root, 'demod_m.mat'), 'm');
    dmax = max(abs(m - L1.m));
    fprintf('模型2 与 模型1 解调信号最大偏差 = %.3e（应为0，证明两模型解调一致）\n', dmax);
    write_meas({'[校验] 模型2/模型1 解调信号最大偏差', sprintf('%.3e', dmax)});
end
S48 = Sg(1:5:end);
L48d = L48 - mean(L48); R48d = R48 - mean(R48);   % 去直流（S48 亦已去均值）
maxLR = max(abs((L48d/scL + R48d/scR)/2 - S48));  % 去归一后 (L+R)/2 = S
cSD = corrcoef(Sg, D); cSD = cSD(1, 2);
fprintf('校验: max|(L+R)/2 - S·归一| = %.3e（应为0）\n', maxLR);
fprintf('校验: corr(L+R, L-R) = %+.3f（真实立体声应接近0）\n', cSD);
fprintf('幅度: rms(S)=%.0f, rms(D)=%.0f, rms(L)=%.0f, rms(R)=%.0f Hz\n', ...
    std(Sg), std(D), std(Ls), std(Rs));
write_meas({ ...
    '[校验] max|(L+R)/2-S|', sprintf('%.3e', maxLR);
    '[校验] corr(S,D)', sprintf('%+.3f', cSD);
    '[幅度] rms(S)/rms(D)/rms(L)/rms(R) Hz', sprintf('%.0f / %.0f / %.0f / %.0f', std(Sg), std(D), std(Ls), std(Rs));
    '[wav] 归一化增益 L/R', sprintf('%.4g / %.4g', scL, scR)});

%% ---------- 7. 关键位置频谱图 ----------
[fH, PH] = filter_resp({hp, hc, hl}, fs);
[fM, PM] = psd_db(m,  fs, 16384, 24);
[fS, PS] = psd_db(Sg, fs, 16384, 24);
[fP, PP] = psd_db(pl, fs, 16384, 16);
[fC, PC] = psd_db(ca, fs, 16384, 16);
[fD, PD] = psd_db(D,  fs, 16384, 24);
[fL, PL] = psd_db(Ls, fs, 16384, 24);
fR = fL; [~, PR] = psd_db(Rs, fs, 16384, 24);

% fig4 滤波器响应
fig = figure('Visible', 'off', 'Position', [50 50 900 640]);
plot(fH/1e3, PH{1}, 'Color', [.2 .6 .3]); hold on; grid on;
plot(fH/1e3, PH{2}, 'Color', [.85 .3 .2]);
plot(fH/1e3, PH{3}, 'Color', [.3 .5 .9]);
xlim([0 60]); ylim([-100 5]);
legend('③导频带通 18.7-19.3k', '⑤38k载波带通 36.5-39.5k', '②/⑦低通 0-15k', 'Location', 'SouthEast');
title('装入 Discrete FIR Filter 块的自设计 FIR 滤波器幅频响应（Kaiser 窗线性相位）');
xlabel('频率 (kHz)'); ylabel('增益 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig4_filter_responses.png'), '-dpng', '-r110'); close(fig);

% fig5 L+R 支路
fig = figure('Visible', 'off', 'Position', [50 50 1000 640]);
subplot(2, 1, 1);
plot(fM/1e3, PM, 'Color', [.6 .6 .6]); hold on; plot(fS/1e3, PS, 'Color', [.2 .6 .3]);
grid on; xlim([0 40]); legend('解调全带信号 m', '②FIR低通输出 = L+R');
title('② 低通输出：0-15 kHz 音频被保留，19k 导频与 23-53k 边带被滤除');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
subplot(2, 1, 2);
plot(fS/1e3, PS, 'Color', [.2 .6 .3]); grid on; xlim([0 20]);
title('② L+R 频谱细节（纯音频，无导频残留）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig5_LpR_spectrum.png'), '-dpng', '-r110'); close(fig);

% fig6 导频与38k载波
fig = figure('Visible', 'off', 'Position', [50 50 1000 640]);
subplot(2, 1, 1);
plot(fP/1e3, PP, 'Color', [.85 .3 .2]); grid on; xlim([18 20]);
xline(19000/1e3, 'k--');
title(sprintf('③ 导频带通输出：19 kHz 导频谱线（实测幅度 %.0f Hz）', A_p_est));
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
subplot(2, 1, 2);
plot(fC/1e3, PC, 'Color', [.85 .5 .1]); grid on; xlim([37 39]);
xline(38000/1e3, 'k--');
title('④倍频 + ⑤带通输出：38 kHz 相干载波谱线（频率精确等于 2 倍导频）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig6_pilot_carrier_spectra.png'), '-dpng', '-r110'); close(fig);

% fig7 DSB 边带与 L-R 对照
fig = figure('Visible', 'off', 'Position', [50 50 1000 640]);
subplot(2, 1, 1);
plot(fM/1e3, PM, 'Color', [.6 .6 .6]); grid on; xlim([22 54]);
title('解调信号中 23-53 kHz 的 DSB 边带（载波被抑制，形状即 L-R 的频谱）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
subplot(2, 1, 2);
plot(fD/1e3, PD, 'Color', [.3 .5 .9]); grid on; xlim([0 15]);
title('⑦ 低通输出（乘 G 后）= L-R：频谱形状与上方 DSB 边带一致');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig7_LR_spectrum.png'), '-dpng', '-r110'); close(fig);

% fig8 L/R 频谱
fig = figure('Visible', 'off', 'Position', [50 50 1000 420]);
plot(fL/1e3, PL, 'Color', [.2 .6 .3]); hold on; plot(fR/1e3, PR, 'Color', [.85 .3 .2]);
plot(fS/1e3, PS, 'Color', [.5 .5 .5], 'LineStyle', '--');
grid on; xlim([0 15]);
legend('L 声道', 'R 声道', 'L+R(对照)');
title('分离出的 L / R 声道频谱（0-15 kHz 音频）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig8_L_R_spectra.png'), '-dpng', '-r110'); close(fig);

%% ---------- 8. 问题(4)对比实验：本地 38k 载波 vs 导频倍频 ----------
fp_gv = 19000;                                   % 默认（模型1 的 g_value.mat 有实测值）
if exist(fullfile(root, 'g_value.mat'), 'file')
    gv = load(fullfile(root, 'g_value.mat'), 'fp');
    fp_gv = gv.fp;
end
tvec = (0:length(m)-1)'/fs;
c_local = C_a*cos(2*pi*38000*tvec);                 % 理想倍频幅度，但频率取标称 38000
D_local = G2*filter(hl, 1, m.*c_local);
nw = round(0.1*fs); nseg = floor(length(m)/nw);
env_p = zeros(nseg, 1); env_l = zeros(nseg, 1);
for k = 1:nseg
    env_p(k) = std(D((k-1)*nw+1:k*nw));
    env_l(k) = std(D_local((k-1)*nw+1:k*nw));
end
tv = ((1:nseg)' - 0.5)*nw/fs;
fig = figure('Visible', 'off', 'Position', [50 50 1000 430]);
plot(tv, env_p/1e3, 'Color', [.2 .6 .3], 'LineWidth', 1); hold on;
plot(tv, env_l/1e3, 'Color', [.85 .3 .2], 'LineWidth', 1);
grid on; xlim([5 10]); ylim([2.8 7.8]);
legend('导频倍频恢复载波（相干，稳定）', ...
    sprintf('本地标称 38k 载波（与实际 %.2f Hz 相差 %.2f Hz，信号分量被 cos 拍频调制）', 2*fp_gv, 38000 - 2*fp_gv), ...
    'Location', 'NorthEast');
title('问题(4)对比实验：L-R 包络（10ms 短时 rms），本地载波方案信号分量周期性衰减');
xlabel('时间 (s)'); ylabel('L-R 包络 (kHz 频偏)');
print(fig, fullfile(root, '..', 'results', 'fig9_local_carrier_beat.png'), '-dpng', '-r110'); close(fig);
fprintf('对比实验: 本地38k与倍频导频频差 %.2f Hz (拍频, 见fig9)\n', 38000 - 2*fp_gv);
write_meas({'[问题4对比] 本地38k与倍频导频频差', sprintf('%.2f Hz (拍频, 见fig9)', 38000 - 2*fp_gv)});

fprintf('run_stereo_separation 完成。\n');
end

%% ================= 局部函数 =================
function xa = analytic_sig(x)
% 解析信号（FFT 相移法）：正频率×2、负频率置零
X = fft(x(:));
n = numel(X);
h = zeros(n, 1);
h(1) = 1;
if mod(n, 2) == 0
    h(2:n/2) = 2;
    h(n/2+1) = 1;          % Nyquist 不加倍
else
    h(2:(n+1)/2) = 2;
end
xa = ifft(X .* h);
end

function x = frames_to_stream(X, flen)
X = squeeze(X);
if size(X, 1) == flen && size(X, 2) ~= flen
    X = X.';
end
assert(size(X, 2) == flen, '帧长与预期不符: %s', mat2str(size(X)));
x = reshape(X.', [], 1);
end

function [f, H] = filter_resp(hs, fs)
nfft = 32768;
f = (0:nfft/2-1)'*fs/nfft;
H = cell(numel(hs), 1);
for k = 1:numel(hs)
    h = hs{k};
    HH = fftshift(fft(h, nfft));
    half = HH(nfft/2+1:end);
    H{k} = 20*log10(abs(half)/max(abs(half)) + eps);
end
end

function [f, PdB] = psd_db(x, fs, nfft, nseg)
x = x(:);
nuse = nseg*nfft;
xs = x(end-nuse+1:end);
X = reshape(xs, nfft, []);
w = 0.5*(1 - cos(2*pi*(0:nfft-1)'/(nfft-1)));
X = fft(X .* w, [], 1);
P = mean(abs(X).^2, 2);
nh = floor(nfft/2) + 1;
f = (0:nh-1)'*fs/nfft;
PdB = 10*log10(P(1:nh)/max(P(1:nh)) + eps);
end

function unit_test_carrier(fs, hp, hc, hl)
% 合成导频+DSB 信号，验证"倍频相干解调"链路的增益与符号
rng(0);
N = round(3*fs); t = (0:N-1)'/fs;
hD = fir_design('lpf', fs, 4000, 5500, 101, 5);
D = filter(hD, 1, randn(N, 1)); D = D/max(abs(D));
phi = 0.7;
m_syn = D.*cos(2*pi*38000*t + 2*phi) + cos(2*pi*19000*t + phi) + 0.05*randn(N, 1);
p  = filter(hp, 1, m_syn);
c  = filter(hc, 1, p.*p);
Dh = filter(hl, 1, m_syn.*c);
lag = (length(hl)-1)/2;
ref = 0.25*D;
i1 = 5000:(N - 5000 - lag);
r = corrcoef(Dh(i1+lag), ref(i1)); r = r(1, 2);
gain = sum(Dh(i1+lag).*ref(i1)) / sum(ref(i1).^2);
fprintf('单元测试(合成信号): corr=%.4f @lag=%d, 增益=%.3f (期望≈1, 符号为正)\n', r, lag, gain);
assert(r > 0.9 && gain > 0.8 && gain < 1.2, '载波相干链路单元测试未通过!');
end

function write_meas(rows)
fname = fullfile(fileparts(mfilename('fullpath')), '..', 'results', 'measurements.txt');
fid = fopen(fname, 'a');
for k = 1:size(rows, 1)
    fprintf(fid, '%s: %s\n', rows{k, 1}, rows{k, 2});
end
fclose(fid);
end
