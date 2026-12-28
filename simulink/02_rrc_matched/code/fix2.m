% Fix demod framing: 1 symbol per frame into demod -> 2-bit frames at symbol rate out.
wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd); fs = 100e6; R = 10;
for c = 1:3
    m = sprintf('BER_case%d', c);
    load_system(fullfile(wd, [m '.slx']));
    e = [m '/Error Rate Calculation'];
    % undo possible leftover buffers (not expected on disk)
    add_block('dspbuff3/Unbuffer', [m '/Unbuf'], 'Position', [1060 95 1120 125]);
    add_block('dspbuff3/Buffer', [m '/Buf2'], 'N', '2', 'V', '0', 'Position', [1090 160 1130 190]);
    cut(m, 'QPSK Demod', 'Error Rate Calculation');
    connect(m, 'QPSK Demod', 1, 'Unbuf', 1);
    connect(m, 'Unbuf', 1, 'Buf2', 1);
    connect(m, 'Buf2', 1, 'Error Rate Calculation', 2);
    % noise-free delay scan (frames)
    set_param([m '/AWGN'], 'NoiseMethod', 'Variance', 'Variance', '1e-20');
    set_param(m, 'StopTime', '0.0015');
    found = -1;
    for sd = 5:25
        set_param(e, 'st_delay', num2str(sd));
        sim(m);
        d = BER_data(end, :);
        fprintf('%s st=%d ber=%.4f err=%d cnt=%d\n', m, sd, d(1), d(2), d(3));
        if d(2) == 0 && d(3) > 5000
            found = sd; break;
        end
    end
    assert(found > 0, 'no aligned st_delay for %s', m);
    set_param([m '/AWGN'], 'NoiseMethod', 'Signal to noise ratio  (Eb/No)');
    set_param(m, 'StopTime', '800/fs');
    save_system(m);
    fprintf('%s FIXED: st_delay=%d\n', m, found);
end
fprintf('FIX2_DONE\n');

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
    error('line not found: %s -> %s', srcBlk, dstBlk);
end
