%PROBE_TONE2  伪影判别：多个 LO 调谐点采样，折算绝对 RF 频率是否一致
% 真实外部单音：RF_implied = LO + f_offset 在不同 LO 下应相同
% 内部伪影（带边尖峰/镜像/USB杂散）：折算值会漂移或跳变
function probe_tone2(center)
%PROBE_TONE2(center)  多 LO 折算绝对 RF，判别峰真伪并定位单音真实频率
%   probe_tone2(433.65e6)
fs = 2.4e6; frmlen = 4096; nfft = 8192;
if nargin < 1, center = 433.65e6; end
fax = ((0:nfft-1).' - nfft/2) * (fs/nfft);
mask = abs(fax) >= 10e3;                 % 屏蔽 DC 邻域

LOs = center + [0, -50e3, 50e3, -150e3, 150e3];
fprintf('%12s  %14s  %10s  %16s\n', 'LO(MHz)', '峰偏移(kHz)', 'SNR(dB)', '折算RF(MHz)');
for i = 1:numel(LOs)
    rx = comm.SDRRTLReceiver('0', 'CenterFrequency', LOs(i), ...
        'EnableTunerAGC', false, 'TunerGain', 40, 'SampleRate', fs, ...
        'SamplesPerFrame', frmlen, 'OutputDataType', 'single', ...
        'FrequencyCorrection', 0);
    cln = onCleanup(@() release(rx));
    rx(); rx();                          % 丢 2 帧重调谐瞬态
    P = zeros(nfft,1);
    for k = 1:300                        % ~0.5 s
        x = rx();  x = x - mean(x);
        P = P + abs(fftshift(fft(x, nfft))).^2;
    end
    Pm = P;  Pm(~mask) = 0;
    [~, k0] = max(Pm);
    snr = 10*log10(P(k0)/median(P));
    fprintf('%12.3f  %+14.3f  %10.1f  %16.6f\n', LOs(i)/1e6, ...
        fax(k0)/1e3, snr, (LOs(i)+fax(k0))/1e6);
    clear rx cln;
    pause(0.2);
end
fprintf(['\n判读：折算 RF 一致(%s) = 真实外部信号；不一致 = 内部伪影。\n' ...
    '若一致，该 RF 就是你单音的真实频率——检查 PLUTO 配置（LO、\n' ...
    '基带音频率、TX 采样率缩放）与 433.25e6 的差从哪来。\n'], '');
