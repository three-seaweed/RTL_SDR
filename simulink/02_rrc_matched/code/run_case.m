% Fix AWGN scaling (SamplesPerSymbol=R for interpreted execution), then sweep one case.
% Called as: run_case(c)   e.g.  -batch "run_case(1)"
function run_case(c)
wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd); fs = 100e6; R = 10;
m = sprintf('BER_case%d', c);
load_system(fullfile(wd, [m '.slx']));
aw = [m '/AWGN'];
set_param(aw, 'NoiseMethod', 'Signal to noise ratio  (Eb/No)', 'SamplesPerSymbol', 'R');
fprintf('case%d: AWGN SamplesPerSymbol set to R\n', c);

eblist = [0 2 4 6 8 10];
sp     = [1 10 1];
if c == 1, nbits = [1.5e5 1.5e5 1.5e5 1.5e5 6e5 1.5e6]; else, nbits = [1.5e5 1.5e5 1.5e5 1.5e5 6e5 6e5]; end
L = load(fullfile(wd, 'lags.mat'));
lag = L.(sprintf('LAG%d', c));
nskip = 200;
res = zeros(numel(eblist), 4);
for k = 1:numel(eblist)
    set_param(aw, 'EbNo', num2str(eblist(k)), 'SignalPower', num2str(sp(c), '%.6g'));
    st = nbits(k) * (R/2) / fs;
    set_param(m, 'StopTime', num2str(st, '%.6g'));
    t0 = tic;
    out = sim(m, 'ReturnWorkspaceOutputs', 'on');  % function ws: capture outputs
    el = toc(t0);
    tx = flatbits(out.txbits); rx = flatbits(out.rxbits);
    n = min(numel(tx), numel(rx) - lag) - nskip;
    txu = double(tx(1+nskip : n+nskip));
    rxu = double(rx(1+nskip+lag : n+nskip+lag));
    err = sum(txu ~= rxu);
    ber = err / n;
    res(k, :) = [eblist(k), ber, err, n];
    fprintf('BER case%d EbN0=%2d dB: ber=%.4g err=%d bits=%d lag=%d (%.1f s)\n', c, eblist(k), ber, err, n, lag, el);
end
set_param(m, 'StopTime', '800/fs');
save_system(m, [], 'OverwriteIfChangedOnDisk', true);
save(fullfile(wd, sprintf('ber_case%d.mat', c)), 'res', 'eblist');
fprintf('CASE%d_DONE\n', c);

function v = flatbits(w)
    a = squeeze(w);
    if size(a,1)==2 && size(a,2)~=2, a = a'; end
    v = reshape(a', 1, []);
end
end
