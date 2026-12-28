function scan_fm_stations(gain_db)
%SCAN_FM_STATIONS  快速扫描 FM 频段（87~108 MHz），列出本地最强、最孤立的电台
%
%   scan_fm_stations        % 默认增益 45 dB（室内弱信号）
%   scan_fm_stations(49.6)  % R820T 最大 49.6 dB
%
% 输出一张表：频率 / 高于噪底的 dB 数 / 与最近邻台的间距 / 是否适合做
% 频偏标定参考（够强且 400 kHz 内无邻台）。选一个 "OK" 的台，把它交给
% measure_ppm_fm(fc, gain_db) 测 ppm。
%
% 也顺带把全频段平均谱存成 PNG（fm_band_scan.png）。

if nargin < 1 || isempty(gain_db), gain_db = 45; end

fs   = 2.4e6;
nfft = 4096;
band = [87.0e6 108.0e6];                 % 中国大陆 FM 频段
centers = 88e6:2.4e6:107.2e6;            % 10 跳，每跳覆盖 ±1.2 MHz

rx = comm.SDRRTLReceiver('0', ...
    'CenterFrequency', centers(1), ...
    'EnableTunerAGC',  false, ...
    'TunerGain',       gain_db, ...
    'SampleRate',      fs, ...
    'SamplesPerFrame', 4096, ...
    'OutputDataType',  'single', ...
    'FrequencyCorrection', 0);
cleanupObj = onCleanup(@() release(rx));

fax = ((0:nfft-1).' - nfft/2) * (fs/nfft);
allf = [];  allP = [];
fprintf('扫描 87~108 MHz（增益 %.1f dB），每跳 %d ms...\n', ...
    gain_db, round(14*4096/fs*1000));
for c = centers
    try
        rx.CenterFrequency = c;
        rx(); rx();                       % 丢 2 帧：重调谐瞬态
        P = zeros(nfft,1);
        for k = 1:12
            x = rx();
            P = P + abs(fftshift(fft(x, nfft))).^2;
        end
        f = c + fax;
        m = f >= band(1) & f <= band(2);
        allf = [allf; f(m)]; %#ok<AGROW>
        allP = [allP; P(m)]; %#ok<AGROW>
    catch ME
        warning('中心频率 %.1f MHz 采集失败：%s', c/1e6, ME.message);
    end
end

% 排序成统一频率轴
[allf, ix] = sort(allf);
Pdb = 10*log10(allP(ix));
floor_db = median(Pdb);                  % 噪底估计

% 局部极大 + 高于噪底 8 dB 的候选台
cand = find(Pdb(2:end-1) > Pdb(1:end-2) & ...
             Pdb(2:end-1) >= Pdb(3:end) & ...
             Pdb(2:end-1) > floor_db + 8) + 1;
% 按强度降序做 200 kHz 非极大值抑制
cand = cand(:);
[~, order] = sort(Pdb(cand), 'descend');
order = order(:);                 % 强制列向量，for 循环逐元素取标量
fprintf('诊断: Pdb=%dx%d, cand=%dx%d, order=%dx%d\n', ...
    size(Pdb,1), size(Pdb,2), size(cand,1), size(cand,2), ...
    size(order,1), size(order,2));
sel = zeros(0,1);
for kk = 1:numel(order)
    idx = cand(order(kk));        % 保证是标量索引
    if isempty(sel) || all(abs(allf(idx) - allf(sel)) >= 200e3)
        sel(end+1,1) = idx;       %#ok<AGROW>
    end
end
sel = sort(sel);

fprintf('\n  频率(MHz)   高于噪底(dB)   最近邻台(kHz)   适合标定?\n');
fprintf('  ------------------------------------------------------\n');
selF = allf(sel);  selP = Pdb(sel);
for k = 1:min(10, numel(sel))
    if numel(selF) > 1
        d = selF;  d(k) = [];
        nearest = min(abs(selF(k)-d))/1e3;
    else
        nearest = Inf;
    end
    ok = (nearest >= 400) && (selP(k) > floor_db + 15);
    fprintf('  %8.3f     %6.1f        %7.0f       %s\n', ...
        selF(k)/1e6, selP(k)-floor_db, nearest, ternary(ok,'OK ← 推荐','-'));
end
fprintf('  ------------------------------------------------------\n');
fprintf('噪底 %.1f dB。把"OK"的台频交给 measure_ppm_fm(fc_MHz*1e6, %.1f)\n', ...
    floor_db, gain_db);

% 存一张全频段谱图
try
    fig = figure('Visible','off','Color','w');
    plot(allf/1e6, Pdb - floor_db); grid on;
    xlabel('频率 (MHz)'); ylabel('相对噪底功率 (dB)');
    title(sprintf('FM 频段扫描（增益 %.1f dB，红线=候选台）', gain_db));
    hold on; xline(selF/1e6, 'r:');
    png = fullfile(fileparts(mfilename('fullpath')), 'fm_band_scan.png');
    exportgraphics(fig, png, 'Resolution', 130);
    fprintf('谱图已保存：%s\n', png);
catch
end
end

function out = ternary(cond, a, b)
if cond, out = a; else, out = b; end
end
