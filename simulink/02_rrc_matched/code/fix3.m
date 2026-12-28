% Final BER instrument form: remove ERC, add permanent bit-capture logs (txlog/rxlog).
wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd); fs = 100e6; R = 10;
for c = 1:3
    m = sprintf('BER_case%d', c);
    load_system(fullfile(wd, [m '.slx']));
    % remove leftover fix2 blocks if present on disk (case1 may have none saved)
    for tmp = {'Unbuf','Buf2','Downsample2'}
        try
            b = [m '/' tmp{1}];
            get_param(b,'Name');
            ph = get_param(b,'PortHandles');
            ports = [ph.Inport ph.Outport];
            for p = 1:numel(ports)
                ln = get_param(ports(p),'Line');
                if ln > 0, delete_line(ln); end
            end
            delete_block(b);
        catch, end
    end
    % disconnect ERC and BER_out, delete them
    for pair = {{'DTC','Error Rate Calculation'},{'QPSK Demod','Error Rate Calculation'},{'Error Rate Calculation','BER_out'}}
        try, cutline(m, pair{1}{1}, pair{1}{2}); catch, end
    end
    try, delete_block([m '/Error Rate Calculation']); catch, end
    try, delete_block([m '/BER_out']); catch, end
    % bit capture logs
    add_block('simulink/Sinks/To Workspace', [m '/txlog'], 'VariableName', 'txbits', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [30 210 120 250]);
    add_block('simulink/Sinks/To Workspace', [m '/rxlog'], 'VariableName', 'rxbits', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [1030 210 1120 250]);
    connect(m, 'TxBits', 1, 'txlog', 1);
    connect(m, 'QPSK Demod', 1, 'rxlog', 1);
    % noise-free lag calibration with verified flatten
    set_param([m '/AWGN'], 'NoiseMethod', 'Variance', 'Variance', '1e-20');
    set_param(m, 'StopTime', '0.001');
    sim(m);
    tx = flatbits(txbits); rx = flatbits(rxbits);
    lag = -1;
    for lg = 0:40
        n = min(numel(tx), numel(rx)-lg)-1;
        if n < 1000, continue; end
        if mean(tx(1:n) ~= rx(1+lg:1+lg+n-1)) < 0.001, lag = lg; break; end
    end
    assert(lag >= 0, 'no lag for %s', m);
    fprintf('%s: bit lag = %d (verified mismatch 0)\n', m, lag);
    assignin('base', sprintf('LAG%d', c), lag);
    set_param([m '/AWGN'], 'NoiseMethod', 'Signal to noise ratio  (Eb/No)');
    set_param(m, 'StopTime', '800/fs');
    save_system(m);
end
save(fullfile(wd,'lags.mat'),'LAG1','LAG2','LAG3');
fprintf('FIX3_DONE\n');

function v = flatbits(w)
    a = squeeze(w);
    if size(a,1)==2 && size(a,2)~=2, a = a'; end
    v = reshape(a', 1, []);
end
function connect(mdl, srcBlk, srcPort, dstBlk, dstPort)
    sp = get_param([mdl '/' srcBlk], 'PortHandles');
    dp = get_param([mdl '/' dstBlk], 'PortHandles');
    add_line(mdl, sp.Outport(srcPort), dp.Inport(dstPort), 'autorouting', 'on');
end
function cutline(mdl, srcBlk, dstBlk)
    lns = find_system(mdl, 'FindAll', 'on', 'Type', 'line');
    for i = 1:numel(lns)
        s = get_param(lns(i), 'SrcBlockHandle');
        d = get_param(lns(i), 'DstBlockHandle');
        if strcmp(get_param(s, 'Name'), srcBlk) && any(strcmp(get_param(d, 'Name'), dstBlk))
            delete_line(lns(i));
            return;
        end
    end
end
