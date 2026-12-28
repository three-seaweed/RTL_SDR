%DIAG_TONE  诊断：433.25 MHz 窗内所有强峰列表（±1.2 MHz 全谱）
% 用于判断测到的峰是单音还是别的（杂散/镜像/邻频）。
fs = 2.4e6; frmlen = 4096; nfft = 16384;
fax = ((0:nfft-1).' - nfft/2) * (fs/nfft);

rx = comm.SDRRTLReceiver('0', 'CenterFrequency', 433.25e6, ...
    'EnableTunerAGC', false, 'TunerGain', 40, 'SampleRate', fs, ...
    'SamplesPerFrame', frmlen, 'OutputDataType', 'single', ...
    'FrequencyCorrection', 0);
cleanup = onCleanup(@() release(rx));

P = zeros(nfft,1);
for k = 1:2000                       % ~3.4 s
    x = rx();  x = x - mean(x);
    P = P + abs(fftshift(fft(x, nfft))).^2;
end
floor_db = 10*log10(median(P));
Pdb = 10*log10(P);
fprintf('噪底 = %.1f dB (相对)\n', floor_db);
fprintf('%12s  %10s  %s\n', '偏移(kHz)', '高于噪底', '判定提示');
k = 3;
shown = 0;
while k < nfft-3 && shown < 12
    if Pdb(k) >= Pdb(k-1) && Pdb(k) >= Pdb(k+1) && Pdb(k)-floor_db > 6
        fprintf('%+12.3f  %8.1f dB', fax(k)/1e3, Pdb(k)-floor_db);
        if abs(fax(k)) < 10e3, fprintf('   ← DC 泄漏区'); end
        fprintf('\n');
        shown = shown + 1;
        k = k + 50;                  % 50 bin ≈ 5.9 kHz 非极大值抑制
    else
        k = k + 1;
    end
end
fprintf(['\n对照（FM 台标定 δ_r≈−37 ppm @87.6MHz）：\n' ...
  '  若单音真实 RF=433.250 MHz → 峰应在 %+.1f kHz\n' ...
  '  若峰在 −50.017 kHz       → 单音真实 RF≈433.184 MHz\n'], 433.25e6*37e-6);
