function run_fm_demod
%RUN_FM_DEMOD  运行 FM 解调模型并完成实验任务(2)(3)的后处理（手册方案：块内下采样与播放）
%
% 模型为手册图1方案：From Workspace回放 -> MATLAB Function(FM解调, 内含10Hz直流阻断)
%   -> Downsample(5) -> 音量归一 Gain -> Audio Device Writer(扬声器实时播放)
%                                                     -> To Multimedia File(stereo.wav)
% 两遍仿真：第一遍测 48kHz 音频峰值定归一化增益，第二遍正式播放/写 wav。
%
% 输入：../data/rtl_data.mat（240 kHz，20 s）
% 输出：../stereo.wav、../results/fig1~fig3*.png、demod_m.mat、g_value.mat

root = fileparts(mfilename('fullpath'));
cd(root);
fs = 240000;
GAIN0 = 1e-5;    % 第一遍的占位归一增益（st48_log 在增益之后采集，计算时需除回）

%% ---------- 1. 加载数据 ----------
S = load(fullfile(root, '..', 'data', 'rtl_data.mat'));
ts = S.rtlsdr_data;
fprintf('数据: %d 帧 x %d 采样点, 时长 %.2f s, fs=%g Hz\n', ...
    size(ts.Data, 1), size(ts.Data, 2), ts.Time(end) - ts.Time(1), fs);
assignin('base', 'rtlsdr_data', ts);

%% ---------- 2. 第一遍仿真（占位归一化增益） ----------
make_fm_demod_model(1e-5);
fprintf('第一遍仿真（定归一化增益）...\n');
out = sim('fm_demod');
m_log = out.get('m_log');
st48_log = out.get('st48_log');
m = frames_to_stream(m_log, 2000);
st48 = frames_to_stream(st48_log, 400);
fprintf('解调完成: %d 样点 (%.2f s), 48k 音频 %d 样点\n', length(m), length(m)/fs, length(st48));
dc0 = mean(m);
fprintf('解调信号残余 DC = %.2f Hz（模型内已做 10Hz 直流阻断）\n', dc0);
norm_gain = 0.9 / max(abs(st48)) * GAIN0;
fprintf('48kHz 峰值 %.0f Hz -> 音量归一化增益 %.4g\n', max(abs(st48))/GAIN0, norm_gain);

%% ---------- 3. 第二遍仿真（正式播放 + 写 stereo.wav） ----------
make_fm_demod_model(norm_gain);
fprintf('第二遍仿真（扬声器实时播放 + 写 stereo.wav）...\n');
out = sim('fm_demod');
m = frames_to_stream(out.get('m_log'), 2000);
st48 = frames_to_stream(out.get('st48_log'), 400);
m = m - mean(m);

wavfile = fullfile(root, '..', 'stereo.wav');
if exist(wavfile, 'file')
    [yw, srw] = audioread(wavfile);
    fprintf('stereo.wav 已由模型内 To Multimedia File 写出: %d 样点 @%g Hz, 峰值 %.3f\n', ...
        length(yw), srw, max(abs(yw)));
    write_meas({'[stereo.wav] 由模型内 To Multimedia File 写出', sprintf('%d 样点 @ %g Hz, 峰值 %.3f', length(yw), srw, max(abs(yw)))});
else
    fprintf('模型未产出 stereo.wav，用离线 audiowrite 兜底\n');
    audiowrite(wavfile, st48 * (0.9/max(abs(st48))), 48000, 'BitsPerSample', 16);
end

%% ---------- 4. 任务(3)：基带频谱 ----------
[f1, P1] = psd_db(m, fs, 8192, 30);
[iqf, iqP] = psd_db(complex2vec(ts.Data), fs, 8192, 30);
[f2, P2] = psd_db(m, fs, 16384, 24);

fig = figure('Visible', 'off', 'Position', [50 50 1150 780]);
subplot(2, 1, 1);
plot(iqf/1e3, iqP, 'Color', [.3 .5 .9]); grid on; xlim([0 120]);
title('图(a) RF IQ 频谱（240 kHz 中频采样，即手册频谱仪⑤所见）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
subplot(2, 1, 2);
plot(f2/1e3, P2, 'Color', [.85 .3 .2]); grid on; xlim([0 60]);
hold on;
yv = ylim;
annotate_band(15, 'L+R 0~15k', yv);
annotate_line(19, '19k 导频', yv);
annotate_band(38, 'L-R DSB 23~53k', yv);
title('图(b) FM 解调后的基带复合信号频谱（任务(3)，5 倍下采样之前）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig2_baseband_spectrum.png'), '-dpng', '-r110');
close(fig);

fig = figure('Visible', 'off', 'Position', [50 50 1150 420]);
plot(f1/1e3, P1, 'Color', [.3 .5 .9]); grid on; xlim([0 120]);
title('图(c) RF IQ 频谱全景（对照：看不到基带结构）');
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig1_rf_spectrum.png'), '-dpng', '-r110');
close(fig);

%% ---------- 5. 锁相法测量导频 ----------
[fp, Ap] = measure_pilot(m, fs);
G = 4/Ap^2;
fig = figure('Visible', 'off', 'Position', [50 50 900 380]);
msk = f2 >= 18000 & f2 <= 20000;
plot(f2(msk)/1e3, P2(msk), 'Color', [.85 .3 .2]); grid on;
xline(fp/1e3, '--', sprintf('实测导频 %.1f Hz', fp));
title(sprintf('导频细节：锁相实测 f_p = %.2f Hz，幅度 A_p = %.0f Hz 频偏', fp, Ap));
xlabel('频率 (kHz)'); ylabel('归一化功率 (dB)');
print(fig, fullfile(root, '..', 'results', 'fig3_pilot_zoom.png'), '-dpng', '-r110');
close(fig);

fprintf(['\n===== 导频测量结果 =====\n' ...
    '导频频率  f_p = %.2f Hz (相对标称 19kHz 偏 %.2f Hz, 约 %.1f ppm)\n' ...
    '导频幅度  A_p = %.0f Hz 频偏\n' ...
    '建议增益  G = 4/A_p^2 = %.4g\n'], fp, fp - 19000, (fp - 19000)/19000*1e6, Ap, G);

save(fullfile(root, 'g_value.mat'), 'fp', 'Ap', 'G');
save(fullfile(root, 'demod_m.mat'), 'm', 'fs');
write_meas({ ...
    '[FM解调] 导频频率', sprintf('%.2f Hz (偏移 %.2f Hz ≈ %.1f ppm)', fp, fp - 19000, (fp - 19000)/19000*1e6);
    '[FM解调] 导频幅度 A_p', sprintf('%.0f Hz 频偏', Ap);
    '[FM解调] 解调增益标定 G = 4/A_p^2', sprintf('%.4g', G);
    '[FM解调] 模型内 10Hz 直流阻断后残余 DC', sprintf('%.2f Hz', dc0);
    '[FM解调] 音量归一化增益(两遍仿真标定)', sprintf('%.4g', norm_gain)});

fprintf('run_fm_demod 完成。\n');
end

%% ================= 局部函数 =================
function x = frames_to_stream(X, flen)
X = squeeze(X);
if size(X, 1) == flen && size(X, 2) ~= flen
    X = X.';
end
assert(size(X, 2) == flen, '帧长与预期不符: %s', mat2str(size(X)));
x = reshape(X.', [], 1);
end

function x = complex2vec(D)
x = reshape(D.', [], 1);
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

function annotate_band(fc, txt, yv)
plot(fc*[1 1], [yv(1) yv(2)], 'k--');
text(fc+0.7, yv(2)*0.92, txt, 'FontSize', 8);
end

function annotate_line(fc, txt, yv)
plot(fc*[1 1], [yv(1) yv(2)], 'k:', 'LineWidth', 1.2);
text(fc+0.7, yv(2)*0.80, txt, 'FontSize', 8);
end

function [fp, Ap] = measure_pilot(m, fs)
W = round(2*fs);
nW = floor(length(m)/W);
fgrid = 18995:0.1:19005;
tall = (0:W-1)'/fs;
fps = zeros(nW, 1); Aps = zeros(nW, 1);
for k = 1:nW
    x = m((k-1)*W+1 : k*W);
    best = [0 0];
    for f = fgrid
        A = 2*abs(mean(x .* exp(-2j*pi*f*tall)));
        if A > best(2), best = [f, A]; end
    end
    fps(k) = best(1); Aps(k) = best(2);
end
fp = median(fps); Ap = median(Aps);
end

function write_meas(rows)
fname = fullfile(fileparts(mfilename('fullpath')), '..', 'results', 'measurements.txt');
fid = fopen(fname, 'a');
for k = 1:size(rows, 1)
    fprintf(fid, '%s: %s\n', rows{k, 1}, rows{k, 2});
end
fclose(fid);
end
