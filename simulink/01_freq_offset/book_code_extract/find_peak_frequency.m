function freq_offset = find_peak_frequency(sig)
%FIND PEAK FREQUENCY —— desktopSDR 书原版"单音找峰"算法（逐字抓取）
%
% 来源（书附录 A.3，RTL-SDR 频偏/PPM 测量）：
%   D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\synch\rtlsdr_ppm\rtlsdr_rx_ppm.slx
%   内 "Frequency Offset Calculation / Find Peak Frequency" MATLAB Function 块
%   （.slx 解包后位于 simulink/stateflow/chart_14.xml 的 <script> 字段）
%
% 注：原函数名为 fcn（MATLAB Function 块内部默认名），此处改名 find_peak_frequency
%     使本文件可直接保存后调用；算法主体逐字未动，仅保留原作者英文注释。
%
% 输入 sig : RTL-SDR 一帧复基带采样（书链路：2.4 MHz 采集 → 6 倍 FIR 抽取
%            → 400 kHz → 每帧 4096 采样，FFT 时补零到 8192 点）
% 输出     : 单音谱峰相对 0 Hz 的位置 (Hz) —— 即收发两机的频偏之差
%
% 出处许可：R. W. Stewart, K. W. Barlee, D. S. W. Atkinson, L. H. Crockett,
%   & A. G. Broadhurst, "Software Defined Radio using MATLAB & Simulink and
%   the RTL-SDR", 2nd Ed., Strathclyde Academic Media, 2022。
%   书许可允许注明出处后复制（书 PDF 第 ii 页）。

nfft = 8192;                        % length of FFT
fs = 400e3;                         % sampling frequency
delta_f = fs/nfft;                  % frequency resolution of FFT // width of fft bin

fft_sig = fft(sig,nfft);            % find fft of signal [ +ve freqs , -ve freqs ]
fft_sig = fftshift(fft_sig);        % rearrange to be [ -ve freqs , +ve freqs ]

[~, max_idx] = max(fft_sig);        % find index of max component in fft
offset_idx = max_idx-1-nfft/2;      % convert to index symmetric with 0
freq_offset = offset_idx*delta_f;   % map offset index back to frequency

end
