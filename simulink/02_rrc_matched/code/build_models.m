% Build 3 observation models (RRC_case1/2/3) and 3 BER models (BER_case1/2/3)
% from the book reference RRC_matched.slx. All block-level operations.
wd = 'C:\Users\28624\sdr_work\rrc_lab';
refPath = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\digital\simulation\pulse\RRC_matched.slx';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library'); % satisfy model PreLoadFcn library check
cd(wd);
NL = char(10);  % newline inside block names (single quotes do not escape \n)
fs = 100e6; R = 10; Symbols = 10; roll = 0.25;   % base workspace, same as book

%% ---------- 1) observation models ----------
for c = 1:3
    m = sprintf('RRC_case%d', c);
    if bdIsLoaded(m), close_system(m, 0); end
    load_system(refPath);
    save_system('RRC_matched', fullfile(wd, [m '.slx']));   % now named RRC_caseN
    set_param(m, 'ReturnWorkspaceOutputs', 'off');

    % observation points: A = after TX shaping/Gain ; B = after RX matched (or bypass)
    add_block('simulink/Sinks/To Workspace', [m '/A_I'], 'VariableName', 'A_I', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [520 300 600 340]);
    add_block('simulink/Sinks/To Workspace', [m '/B_I'], 'VariableName', 'B_I', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [900 300 980 340]);

    if c == 1
        % case 1: keep both filters, just tap A and B
        connect(m, 'Gain', 1, 'A_I', 1);
        connect(m, 'Matched Filte r I', 1, 'B_I', 1);
    elseif c == 2
        % case 2: bypass TX pulse shaping filters (keep Gain), RX matched stays
        cut(m, 'Upsample5', 'Pulse Shaping Filter I');  cut(m, 'Pulse Shaping Filter I', 'Gain');
        cut(m, 'Upsample1', 'Pulse Shaping Filter Q');  cut(m, 'Pulse Shaping Filter Q', 'Gain1');
        delete_blk(m, 'Pulse Shaping Filter I');        delete_blk(m, 'Pulse Shaping Filter Q');
        connect(m, 'Upsample5', 1, 'Gain', 1);
        connect(m, 'Upsample1', 1, 'Gain1', 1);
        connect(m, 'Gain', 1, 'A_I', 1);
        connect(m, 'Matched Filte r I', 1, 'B_I', 1);
    else
        % case 3: bypass RX matched filters, TX shaping stays
        sc = findblk(m, 'Time');               % the Time Scope block (only name containing 'Time')
        scp = get_param(sc, 'PortHandles');
        for p = 1:numel(scp.Inport)
            ln = get_param(scp.Inport(p), 'Line');
            if ln > 0 && p ~= 2, delete_line(ln); end   % keep in2 = Delay TX reference
        end
        cut(m, 'Gain', 'Matched Filte r I');
        cut(m, 'Gain1', 'Matched Filter Q');
        delete_blk(m, 'Matched Filte r I');    delete_blk(m, 'Matched Filter Q');
        add_line(m, get_param([m '/Gain'], 'PortHandles').Outport(1), scp.Inport(1), 'autorouting', 'on');
        add_line(m, get_param([m '/Gain1'], 'PortHandles').Outport(1), scp.Inport(3), 'autorouting', 'on');
        connect(m, 'Gain', 1, 'A_I', 1);
        connect(m, 'Gain', 1, 'B_I', 1);
    end
    save_system(m);
    fprintf('built %s\n', m);
end

%% ---------- 2) BER models ----------
ERC = ['commsink2/Error Rate' NL 'Calculation'];
AWGN = ['commchan3/AWGN' NL 'Channel'];
DEMOD = ['commdigbbndpm3/QPSK' NL 'Demodulator' NL 'Baseband'];

for c = 1:3
    m = sprintf('BER_case%d', c);
    if bdIsLoaded(m), close_system(m, 0); end
    new_system(m);
    % same parameter definitions as the book model
    set_param(m, 'PreLoadFcn', sprintf('MHz = 100;\nfs = MHz * 1e6;\nR = 10;\nSymbols = 10;\nroll = 0.25;'));

    add_block(['RRC_case1/Bernoulli Binary' NL 'Generator'], [m '/TxBits'], 'Position', [30 95 110 145]);
    add_block('RRC_case1/QPSK_mapper', [m '/QPSK_mapper'], 'Position', [150 90 230 160]);
    add_block('simulink/Math Operations/Real-Imag to Complex', [m '/RIC'], 'Position', [270 100 320 150]);
    add_block('RRC_case1/Upsample5', [m '/Upsample'], 'Position', [350 105 410 145]);
    add_block('RRC_case1/Pulse Shaping Filter I', [m '/Pulse Shaping Filter'], 'Position', [440 100 560 150]);
    add_block('RRC_case1/Gain', [m '/Gain'], 'Position', [590 105 640 145]);
    add_block(AWGN, [m '/AWGN'], 'Position', [670 100 750 150]);
    add_block('RRC_case1/Matched Filte r I', [m '/Matched Filter'], 'Position', [790 100 910 150]);
    add_block('dspsigops/Downsample', [m '/Downsample'], 'Position', [940 105 1000 145]);
    add_block(DEMOD, [m '/QPSK Demod'], 'Position', [1030 95 1120 155]);
    add_block(ERC, [m '/Error Rate Calculation'], 'Position', [1160 95 1270 155]);
    try, set_param([m '/Error Rate Calculation'], 'PMode', 'Port'); catch, end
    add_block('simulink/Sinks/To Workspace', [m '/BER_out'], 'VariableName', 'BER_data', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [1310 105 1390 145]);

    set_param([m '/QPSK_mapper'], 'Position', [150 90 230 160]);

    % chain wiring
    connect(m, 'TxBits', 1, 'QPSK_mapper', 1);
    connect(m, 'QPSK_mapper', 1, 'RIC', 1);   % in_phase -> Re
    connect(m, 'QPSK_mapper', 2, 'RIC', 2);   % quadrature -> Im
    connect(m, 'RIC', 1, 'Upsample', 1);
    connect(m, 'Upsample', 1, 'Pulse Shaping Filter', 1);
    connect(m, 'Pulse Shaping Filter', 1, 'Gain', 1);
    connect(m, 'Gain', 1, 'AWGN', 1);
    connect(m, 'AWGN', 1, 'Matched Filter', 1); % default: via RX filter (rewired below for case3)
    connect(m, 'Matched Filter', 1, 'Downsample', 1);
    connect(m, 'Downsample', 1, 'QPSK Demod', 1);
    connect(m, 'QPSK Demod', 1, 'Error Rate Calculation', 2);  % Recd
    % boolean -> double for the Trans input of the error calculator
    add_block('simulink/Signal Attributes/Data Type Conversion', [m '/DTC'], ...
        'Position', [1160 170 1200 200]);
    connect(m, 'TxBits', 1, 'DTC', 1);
    connect(m, 'DTC', 1, 'Error Rate Calculation', 1);         % Trans
    connect(m, 'Error Rate Calculation', 1, 'BER_out', 1);

    % case variants
    if c == 2
        cut(m, 'Upsample', 'Pulse Shaping Filter');
        cut(m, 'Pulse Shaping Filter', 'Gain');
        connect(m, 'Upsample', 1, 'Gain', 1);
        delete_blk(m, 'Pulse Shaping Filter');
    elseif c == 3
        cut(m, 'AWGN', 'Matched Filter'); cut(m, 'Matched Filter', 'Downsample');
        delete_blk(m, 'Matched Filter');
        connect(m, 'AWGN', 1, 'Downsample', 1);
    end

    % configure parameters
    set_param([m '/AWGN'], 'NoiseMethod', 'Signal to noise ratio  (Eb/No)', 'EbNo', '10', ...
        'BitsPerSymbol', '2', 'SymbolPeriod', 'R/fs', 'SignalPower', 'Measured');
    set_param([m '/Downsample'], 'N', 'R', 'phase', '0', ...
        'InputProcessing', 'Columns as channels (frame based)', 'RateOptions', 'Allow multirate processing');
    ph = 'pi/4';
    try
        mm = find_system([m '/QPSK_mapper'], 'LookUnderMasks', 'all', 'SearchDepth', 2, 'Type', 'Block');
        for i = 1:numel(mm)
            dp = get_param(mm{i}, 'DialogParameters');
            if isstruct(dp) && isfield(dp, 'Ph'), ph = get_param(mm{i}, 'Ph'); break; end
        end
    catch, end
    try, set_param([m '/QPSK Demod'], 'OutType', 'Bit', 'Ph', ph); catch
        try, set_param([m '/QPSK Demod'], 'OutType', 'Bit'); catch, end
    end
    try, set_param([m '/QPSK Demod'], 'SimulateUsing', 'Interpreted execution'); catch, end
    try, set_param([m '/AWGN'], 'SimulateUsing', 'Interpreted execution'); catch, end
    try, set_param([m '/Error Rate Calculation'], 'N', '100', 'maxBits', 'inf'); catch, end

    % discrete fixed-step solver + stop time
    set_param(m, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
        'FixedStep', 'auto', 'StopTime', '800/fs', 'ReturnWorkspaceOutputs', 'off');

    % ---- receive delay calibration: no-noise short run, measure bit lag ----
    set_param([m '/AWGN'], 'NoiseMethod', 'Variance', 'Variance', '1e-20');
    add_block('simulink/Sinks/To Workspace', [m '/txlog'], 'VariableName', 'txbits', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [30 200 110 240]);
    add_block('simulink/Sinks/To Workspace', [m '/rxlog'], 'VariableName', 'rxbits', ...
        'SaveFormat', 'Array', 'MaxDataPoints', 'inf', 'Position', [1030 200 1110 240]);
    connect(m, 'TxBits', 1, 'txlog', 1);
    connect(m, 'QPSK Demod', 1, 'rxlog', 1);
    old = get_param(m, 'StopTime');
    set_param(m, 'StopTime', '4000/fs');
    sim(m);
    tx = flattenbits(txbits); rx = flattenbits(rxbits);
    lag = -1;
    for lg = 0:100
        n = min(numel(tx), numel(rx) - lg);
        if n < 300, continue; end
        if mean(tx(1:n) ~= rx(1+lg:1+lg+n-1)) < 0.02, lag = lg; break; end
    end
    assert(lag >= 0, 'delay calibration failed for %s', m);
    set_param([m '/Error Rate Calculation'], 'st_delay', num2str(lag));
    fprintf('built %s: receive delay = %d bits, check BER = %g\n', m, lag, lastBER());
    % remove temp logs, restore noise mode & stop time
    cut(m, 'TxBits', 'txlog'); cut(m, 'QPSK Demod', 'rxlog');
    delete_blk(m, 'txlog'); delete_blk(m, 'rxlog');
    set_param([m '/AWGN'], 'NoiseMethod', 'Signal to noise ratio  (Eb/No)');
    set_param(m, 'StopTime', old);
    save_system(m);
end
fprintf('BUILD_ALL_DONE\n');

%% ---------- local helpers ----------
function b = findblk(mdl, key)
    blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
    b = '';
    for i = 1:numel(blks)
        if contains(get_param(blks{i}, 'Name'), key), b = blks{i}; return; end
    end
    error('block not found: %s in %s', key, mdl);
end

function connect(mdl, srcBlk, srcPort, dstBlk, dstPort)
    sp = get_param([mdl '/' srcBlk], 'PortHandles');
    dp = get_param([mdl '/' dstBlk], 'PortHandles');
    add_line(mdl, sp.Outport(srcPort), dp.Inport(dstPort), 'autorouting', 'on');
end

function cut(mdl, srcBlk, dstBlk)
    lns = find_system(mdl, 'FindAll', 'on', 'Type', 'line');
    for i = 1:numel(lns)
        s = get_param(lns(i), 'SrcBlockHandle');
        d = get_param(lns(i), 'DstBlockHandle');
        if strcmp(get_param(s, 'Name'), srcBlk) && any(strcmp(get_param(d, 'Name'), dstBlk))
            delete_line(lns(i));
            return;
        end
    end
    warning('line not found: %s -> %s', srcBlk, dstBlk);
end

function delete_blk(mdl, key)
    b = findblk(mdl, key);
    ph = get_param(b, 'PortHandles');
    ports = [ph.Inport, ph.Outport];
    for p = 1:numel(ports)
        ln = get_param(ports(p), 'Line');
        if ln > 0, delete_line(ln); end
    end
    delete_block(b);
end

function v = flattenbits(w)   % To Workspace Array 1x2xN -> bit row vector
    a = squeeze(w);
    if size(a, 1) == 2 && size(a, 2) ~= 2, a = a'; end
    v = reshape(a', 1, []);
end

function ber = lastBER()  % BER_data in base ws after sim: 3xT [ber;err;cnt]
    b = evalin('base', 'BER_data');
    ber = b(1, end);
end
