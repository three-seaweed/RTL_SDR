% scan_cuinan_imp.m —— 单项损伤二分：定位模型链解不出的致命损伤
% 四个单项（cfo/timing/dc/noise）各生成一段信号喂修复版模型回放，
% 打印帧 1-2 文本头。哪个单项乱码，致命损伤就是它。
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

mdl = 'sdruqpskrx_cuinan_fixed';
load_system(fullfile(pwd, [mdl '.slx']));

% From Workspace 已就位？没有则替换 RTL
blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
hasFW = false;
for j = 1:numel(blks)
    if strcmp(strrep(blks{j}, [mdl '/'], ''), 'dataFromMat'), hasFW = true; end
end
sp0 = sdruqpskreceiver_init(false);
frameTs = sprintf('%.16g', sp0.SDRFrameLength / sp0.SDRFrontEndSampleRate);
if ~hasFW
    rtlBlk = '';
    for j = 1:numel(blks)
        try
            rt = get_param(blks{j}, 'ReferenceBlock');
            if ~isempty(rt) && contains(rt, 'sdrrlib'), rtlBlk = blks{j}; end
        catch
        end
    end
    rph = get_param(rtlBlk, 'PortHandles');
    ln  = get_param(rph.Outport(1), 'Line');
    dph = get_param(ln, 'DstPortHandle');
    dstBlk = get_param(dph(1), 'Parent');
    dstPort = get_param(dph(1), 'PortNumber');
    pos = get_param(rtlBlk, 'Position');
    delete_block(rtlBlk);
    add_block('simulink/Sources/From Workspace', [mdl '/dataFromMat'], ...
        'VariableName', 'rtlsdr_data', 'Position', pos, ...
        'Interpolate', 'off', 'SampleTime', frameTs, ...
        'OutputAfterFinalValue', 'Holding final value');
    ph = get_param([mdl '/dataFromMat'], 'PortHandles');
    tgt = get_param(dstBlk, 'PortHandles');
    tgt = tgt.Inport(dstPort);
    oldLn = get_param(tgt, 'Line');
    if oldLn ~= -1, delete_line(oldLn); end
    add_line(mdl, ph.Outport(1), tgt);
end
try set_param(mdl, 'AutomaticallyHandleRateTransition', 'on'); catch, end
try set_param(mdl, 'AutomaticSolverParameterSelection', 'none'); catch, end

% 当前两个环的带宽（带宽扫描脚本最后设的 0.1）——单项测试前恢复参考值 0.01
hits = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
tBlk = '';  fBlk = '';
for j = 1:numel(hits)
    nmFlat = strrep(strrep(hits{j}, [mdl '/'], ''), newline, ' ');
    if endsWith(nmFlat, 'Timing Recovery'),    tBlk = hits{j}; end
    if endsWith(nmFlat, 'Fine Frequency Compensation'), fBlk = hits{j}; end
end
set_param(tBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', '0.01');
set_param(fBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', '0.01');

impList = {'cfo', 'timing', 'dc', 'noise'};
for q = 1:numel(impList)
    gen_cuinan_test_signal(false, impList{q});
    sigFile = sprintf('cuinan_imp_%s.mat', impList{q});
    S = load(sigFile);
    assignin('base', 'rtlsdr_data', S.ts);
    stopT = S.ts.Time(end) + str2double(frameTs) * 2;
    set_param(mdl, 'SimulationMode', 'normal', 'StopTime', sprintf('%.16g', stopT));
    fprintf('\n########## 单项损伤: %s ##########\n', impList{q});
    out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    D = out.bitout.Data;
    nFr = min(size(D,3), 2);
    for k = 1:nFr
        txt = reshape(char(bi2de(reshape(squeeze(D(:,:,k)), 7, []).', 'left-msb')), 1, []);
        head = strrep(txt(1:min(end,60)), newline, ' | ');
        fprintf('帧%d: %s\n', k, head);
    end
end
disp('=== scan_cuinan_imp done ===');
