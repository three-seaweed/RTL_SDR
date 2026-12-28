% scan_cuinan_bw.m —— 载波环带宽扫描：验证带宽扩大后带损伤信号能同步
% 背景：模型无粗频偏块，载波环捕获范围约 ±(1~2)×Bn×Rsym。
%       0.01×300k=3 kHz 环路带宽 → 捕获 ~±1.5 kHz，锁不住 +3 kHz 频偏测试信号；
%       带宽调大到 0.05（捕获 ±7.5 kHz）/0.1（±15 kHz）应能捕获。
% 方法：对每档带宽 set_param 两个环 → 回放 cuinan_test.mat（CFO+3k）→ 打解码文本
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

mdl = 'sdruqpskrx_cuinan_fixed';
load_system(fullfile(pwd, [mdl '.slx']));

% 定位同步块
hits = find_system(mdl, 'LookUnderMasks', 'all', 'Type', 'Block');
tBlk = '';  fBlk = '';
for j = 1:numel(hits)
    nmFlat = strrep(strrep(hits{j}, [mdl '/'], ''), newline, ' ');
    if endsWith(nmFlat, 'Timing Recovery'),    tBlk = hits{j}; end
    if endsWith(nmFlat, 'Fine Frequency Compensation'), fBlk = hits{j}; end
end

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

S = load('cuinan_test.mat');
assignin('base', 'rtlsdr_data', S.ts);
stopT = S.ts.Time(end) + str2double(frameTs) * 2;

bwList = [0.05, 0.1];
for b = 1:numel(bwList)
    bw = bwList(b);
    set_param(tBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', sprintf('%.4g', bw));
    set_param(fBlk, 'DampingFactor', '1', 'NormalizedLoopBandwidth', sprintf('%.4g', bw));
    set_param(mdl, 'SimulationMode', 'normal', 'StopTime', sprintf('%.16g', stopT));
    fprintf('\n########## 载波环带宽 %.3g（阻尼 1）##########\n', bw);
    out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    D = out.bitout.Data;
    nFr = min(size(D,3), 3);
    for k = 1:nFr
        txt = reshape(char(bi2de(reshape(squeeze(D(:,:,k)), 7, []).', 'left-msb')), 1, []);
        head = strrep(txt(1:min(end,60)), newline, ' | ');
        fprintf('帧%d 前60字符: %s\n', k, head);
    end
end
disp('=== scan_cuinan_bw done ===');
