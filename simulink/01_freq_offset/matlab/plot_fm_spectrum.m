function plot_fm_spectrum
%PLOT_FM_SPECTRUM  freq_offset_fm 模型停止后画离线频谱（无需 DSP System Toolbox）
%
% 用法：模型点 Stop 停止后，在命令行输入 plot_fm_spectrum
%
% 原理：读取模型里 "IQ to Workspace" 块写入 base 工作区的变量 iq_frames
% （timeseries，复数 IQ，只保留了最后 3 帧），每帧做 8192 点 FFT，取平均
% 幅度谱画图，标出峰频偏。等价于 Spectrum Analyzer 的"眼看电台是否居中"。
%
% 参数必须与 make_freq_offset_model.m 一致：fs=2.4 MHz、每帧 8192 采样。

fs   = 2.4e6;    % 与 RTL-SDR Receiver 的 ADCRate 一致
nfft = 8192;     % 与 FrameLength、模型里 MATLAB Function 的 nfft 一致

% ---- 取数据：To Workspace 块把结果写进 base 工作区 ----
S = evalin('base', 'iq_frames');
z = S.Data;                      % timeseries 的 .Data 字段：复数 IQ
if ~iscolumn(z), z = z(:); end   % 统一成列向量（(:) 表示按列拉直）

% ---- 按整帧截取（最多 3 帧）----
n   = numel(z);
nfr = min(3, floor(n/nfft));     % 能凑出几个完整帧
if nfr < 1
    error('iq_frames 里不足一帧（只有 %d 点），先把模型多跑几秒再停止。', n);
end
z = z(n - nfr*nfft + 1 : end);   % 丢掉开头不足整帧的尾巴，取最后 nfr 帧

% ---- 逐帧 FFT，平均幅度谱（平均让谱形更干净）----
P = zeros(nfft, 1);
for k = 1:nfr
    seg = z((k-1)*nfft+1 : k*nfft);
    seg = seg - mean(seg);                       % 去 DC，与模型内 MATLAB Function 一致
    P = P + abs(fftshift(fft(seg, nfft)));       % fftshift 把 0 Hz 挪到谱中央
end
P = 20*log10(P/nfr + eps);                       % 转 dB；eps 防止 log10(0)
f = (-nfft/2 : nfft/2-1) * (fs/nfft);            % 每个点相对中心 fc 的频偏 (Hz)

% ---- 画图并标峰 ----
[~, im] = max(P);
figure('Name', 'FM 频谱（freq_offset_fm 离线画图）');
plot(f/1e3, P, 'LineWidth', 1); grid on; hold on
plot(f(im)/1e3, P(im), 'rs', 'MarkerSize', 8, 'LineWidth', 1.5);
xlabel('频偏 Δf (kHz)'); ylabel('幅度 (dB)');
try
    fc = str2double(get_param('freq_offset_fm/Centre Frequency (Hz)', 'Value'));
catch
    fc = NaN;
end
if isnan(fc)
    title(sprintf('FM 台频谱：峰频偏 %+.1f kHz', f(im)/1e3));
else
    title(sprintf('FM 台频谱：峰频偏 %+.1f kHz ≈ %+.0f ppm @ %.4f MHz', ...
        f(im)/1e3, f(im)/fc*1e6, fc/1e6));
end

% ---- 存图：优先存到课程的 results/ 目录，失败就存当前目录 ----
out = fullfile(fileparts(mfilename('fullpath')), '..', 'results', 'fm_spectrum_sim.png');
try
    saveas(gcf, out);
    fprintf('频谱图已保存：%s\n', out);
catch
    saveas(gcf, 'fm_spectrum_sim.png');
    fprintf('频谱图已保存：fm_spectrum_sim.png（当前目录）\n');
end
fprintf('峰值频偏 %+.1f kHz —— 应与模型 Display1 显示的频偏一致。\n', f(im)/1e3);
end
