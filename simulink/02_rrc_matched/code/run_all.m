% Run observation sims (A/B logging), BER sweeps, and generate all report figures.
wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd);
fs = 100e6; R = 10; Symbols = 10; roll = 0.25;
NL = char(10);

%% ---------- 1) observation runs ----------
for c = 1:3
    f = fullfile(wd, sprintf('obs%d.mat', c));
    if exist(f, 'file'), fprintf('obs%d.mat exists, skip\n', c); continue; end
    m = sprintf('RRC_case%d', c);
    load_system(fullfile(wd, [m '.slx']));
    set_param(m, 'StopTime', '5e-4');   % 50000 samples = 5000 symbols
    t0 = tic; sim(m); fprintf('obs %s: %.1f s\n', m, toc(t0));
    save(fullfile(wd, sprintf('obs%d.mat', c)), 'A_I', 'B_I');
end

%% ---------- 3) BER sweeps (offline bit comparison after noise-free lag calibration) ----------
eblist = [0 2 4 6 8 10];
sp     = [1 10 1];                      % measured A-point average power per case
res = zeros(numel(eblist), 4, 3);       % [ebno ber err nbits] x case
L = load(fullfile(wd, 'lags.mat'));
for c = 1:3
    m = sprintf('BER_case%d', c);
    load_system(fullfile(wd, [m '.slx']));
    aw = [m '/AWGN'];
    lag = L.(sprintf('LAG%d', c));
    nskip = 200;                        % skip initial transient bits
    if c == 1, nbits = [1.5e5 1.5e5 1.5e5 1.5e5 6e5 1.5e6]; else, nbits = [1.5e5 1.5e5 1.5e5 1.5e5 6e5 6e5]; end
    for k = 1:numel(eblist)
        set_param(aw, 'NoiseMethod', 'Signal to noise ratio  (Eb/No)', 'EbNo', num2str(eblist(k)), ...
            'SignalPower', num2str(sp(c), '%.6g'));
        st = nbits(k) * (R/2) / fs;     % bits * bit period
        set_param(m, 'StopTime', num2str(st, '%.6g'));
        t0 = tic; sim(m); el = toc(t0);
        tx = flatbits(txbits); rx = flatbits(rxbits);
        n = min(numel(tx), numel(rx) - lag) - nskip;
        txu = double(tx(1+nskip : n+nskip));
        rxu = double(rx(1+nskip+lag : n+nskip+lag));
        err = sum(txu ~= rxu);
        ber = err / n;
        res(k, :, c) = [eblist(k), ber, err, n];
        fprintf('BER case%d EbN0=%2d dB: ber=%.4g err=%d bits=%d lag=%d  (%.1f s)\n', c, eblist(k), ber, err, n, lag, el);
    end
    save_system(m);   % persist SignalPower value in the model
end
save(fullfile(wd, 'ber_results.mat'), 'res', 'eblist');

%% ---------- 4) figures ----------
getvec = @(w) reshape(squeeze(w), [], 1);   % frame log 1x20xM -> time series
cs = {'k', 'r', 'b'};
names = {'情况1：发端成形+收端匹配（匹配滤波）', '情况2：跨过发端成形滤波器', '情况3：跨过收端匹配滤波器'};

% --- 4a) A-point PSD, one per case + overlay ---
for c = 1:3
    L = load(fullfile(wd, sprintf('obs%d.mat', c)));
    a = getvec(L.A_I);
    [P, f] = pwelch(a(round(numel(a)/10):end), hann(4096), 2048, 8192, fs, 'centered');
    Pd = 10*log10(P / max(P));
    fh = figure('Visible', 'off', 'Position', [100 100 860 420]);
    plot(f/1e6, Pd, 'b', 'LineWidth', 1);
    hold on;
    xline(6.25, 'k--'); xline(-0, 'k:');
    grid on; xlim([-50 50]);
    xlabel('频率 (MHz)'); ylabel('功率谱密度 (dB, 归一化峰值)');
    title(sprintf('A 点功率谱（%s）', names{c}));
    if c ~= 2, text(7, -25, '带宽边缘 (1+\beta)R_s/2=6.25 MHz', 'FontSize', 9); end
    saveas(fh, fullfile(wd, sprintf('spec_case%d.png', c)));
    close(fh);
end
% overlay comparison
fh = figure('Visible', 'off', 'Position', [100 100 860 420]); hold on;
leg = {};
for c = 1:3
    L = load(fullfile(wd, sprintf('obs%d.mat', c)));
    a = getvec(L.A_I);
    [P, f] = pwelch(a(round(numel(a)/10):end), hann(4096), 2048, 8192, fs, 'centered');
    plot(f/1e6, 10*log10(P/max(P)), cs{c}, 'LineWidth', 1);
    leg{end+1} = names{c}; %#ok<SAGROW>
end
grid on; xlim([-50 50]); legend(leg, 'Location', 'south', 'FontSize', 8);
xlabel('频率 (MHz)'); ylabel('功率谱密度 (dB, 归一化峰值)');
title('A 点功率谱对比：情况1/3（成形后） vs 情况2（未成形脉冲串）');
saveas(fh, fullfile(wd, 'spec_overlay.png')); close(fh);

% --- 4b) B-point eye diagrams ---
for c = 1:3
    L = load(fullfile(wd, sprintf('obs%d.mat', c)));
    b = getvec(L.B_I);
    off = 300; nseg = min(floor((numel(b) - off) / R) - 2, 300);
    E = zeros(2*R, nseg);
    for k = 1:nseg
        E(:, k) = b(off + (k-1)*R : off + (k-1)*R + 2*R - 1);
    end
    tt = ((0:2*R-1) - R) / R;   % time in symbol periods, sampling instant at t=0
    fh = figure('Visible', 'off', 'Position', [100 100 860 420]);
    plot(tt, E, 'b');
    grid on; xlim([-1 1]);
    xlabel('时间 (符号周期 T_s)'); ylabel('幅度');
    title(sprintf('B 点眼图（%s，300 条迹线叠加）', names{c}));
    saveas(fh, fullfile(wd, sprintf('eye_case%d.png', c)));
    close(fh);
end

% --- 4c) BER curves ---
fh = figure('Visible', 'off', 'Position', [100 100 860 460]); hold on;
berth = qfunc(sqrt(2 * 10 .^ (eblist / 10)));
semilogy(eblist, berth, 'k--', 'LineWidth', 1.2);
mk = {'o', 's', '^'};
leg = {'QPSK 理论值 P_b=Q(\surd2E_b/N_0)（Gray 映射）'};
for c = 1:3
    semilogy(res(:,1,c), res(:,2,c), ['-' cs{c}], mk{c}, 'LineWidth', 1, 'MarkerFaceColor', 'w');
    leg{end+1} = names{c}; %#ok<SAGROW>
end
grid on; xlabel('E_b/N_0 (dB)'); ylabel('误比特率 BER');
legend(leg, 'Location', 'southwest', 'FontSize', 8);
title('误码率性能：三种滤波器配置 vs QPSK 理论曲线');
saveas(fh, fullfile(wd, 'ber_curves.png')); close(fh);

fprintf('RUN_ALL_DONE\n');

function v = flatbits(w)
    a = squeeze(w);
    if size(a,1)==2 && size(a,2)~=2, a = a'; end
    v = reshape(a', 1, []);
end
