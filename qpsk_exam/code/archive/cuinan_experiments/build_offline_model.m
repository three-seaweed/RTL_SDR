function build_offline_model()
% BUILD_OFFLINE_MODEL  官方模型离线回放版：sdruqpskrx_R2017b → sdruqpskrx_offline
%   步骤：读 RTL 下游 → 删 RTL → From Workspace 接原端口 → 改回调/StopTime
%         → 另存 sdruqpskrx_offline.slx（内存模型随之改名，故另存放最后）
%
% 考试在线接收用原始模型的 RTL-SDR 块，本脚本产物仅用于离线回放复现。

examDir = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023';
addpath(examDir);                 % 加载时回调/FrameSynchronizer 要在路径上
addpath(pwd);                     % exam_init.m
outFile = fullfile(pwd, 'sdruqpskrx_offline.slx');
mdl     = 'sdruqpskrx_R2017b';

load_system(fullfile(examDir, [mdl '.slx']));

% ---- 1. 找 RTL 库块，读它输出的真实下游 ----
blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
rtlBlk = '';
for j = 1:numel(blks)
    try
        rt = get_param(blks{j}, 'ReferenceBlock');
        if contains(rt, 'sdrrlib')
            rtlBlk = blks{j};  break;
        end
    catch
    end
end
assert(~isempty(rtlBlk), '顶层未找到 RTL-SDR 库块');
rph = get_param(rtlBlk, 'PortHandles');
dstInfo = struct('blk', {}, 'port', {});
for p = 1:numel(rph.Outport)
    ln = get_param(rph.Outport(p), 'Line');
    if ln ~= -1
        dph = get_param(ln, 'DstPortHandle');
        for q = 1:numel(dph)
            dstInfo(end+1) = struct('blk', get_param(dph(q), 'Parent'), ...
                'port', get_param(dph(q), 'PortNumber')); %#ok<AGROW>
        end
    end
end
fprintf('RTL-SDR 下游：');
for p = 1:numel(dstInfo)
    fprintf(' [%s #%d]', strrep(dstInfo(p).blk, [mdl '/'], ''), dstInfo(p).port);
end
fprintf('\n');

% ---- 2. 删 RTL（连线随之断），From Workspace 接到原下游端口 ----
% 采样时间必须显式给帧周期（RTL 原为 0.016852 s 离散）——默认 0 是连续采样，
% 会触发"变尺寸信号采样时间非离散"错误
sp0 = exam_init(false);
frameTs = num2str(sp0.SDRFrameLength / sp0.SDRFrontEndSampleRate);
pos = get_param(rtlBlk, 'Position');
delete_block(rtlBlk);

fwName = [mdl '/dataFromMat'];
add_block('simulink/Sources/From Workspace', fwName, ...
    'VariableName', 'rtlsdr_data', ...
    'Position', pos, ...
    'Interpolate', 'off', ...
    'SampleTime', frameTs, ...
    'OutputAfterFinalValue', 'Holding final value');
ph = get_param(fwName, 'PortHandles');
for p = 1:min(numel(dstInfo), numel(ph.Outport))
    dph = get_param(dstInfo(p).blk, 'PortHandles');
    tgt = dph.Inport(dstInfo(p).port);
    oldLn = get_param(tgt, 'Line');           % delete_block 可能留下残线
    if oldLn ~= -1
        delete_line(oldLn);
    end
    add_line(mdl, ph.Outport(p), tgt);
end

% ---- 3. 回调换考核参数、StopTime 定 10 s（模式保持原 accelerator）----
set_param(mdl, 'InitFcn',     'sdrqpskrx = exam_init(false);');
set_param(mdl, 'PreLoadFcn',  'sdrqpskrx = exam_init(false);');
set_param(mdl, 'StopTime', '10');

% ---- 3b. 全部 MATLAB System 块切解释执行（默认 Code generation 需 C 编译器，
%         考场机器没有 MinGW；解释执行无需编译，慢但能跑）----
msBlks = find_system(mdl, 'LookUnderMasks', 'all', 'BlockType', 'MATLABSystem');
for j = 1:numel(msBlks)
    try
        set_param(msBlks{j}, 'SimulateUsing', 'Interpreted execution');
    catch
    end
end
fprintf('已切换 %d 个 System 块为解释执行\n', numel(msBlks));

% ---- 4. 另存为 sdruqpskrx_offline.slx ----
save_system(mdl, outFile);
close_system('sdruqpskrx_offline', 0);

% 打印 To Workspace 变量名（运行脚本要用）
load_system('sdruqpskrx_offline');
tw = find_system('sdruqpskrx_offline', 'LookUnderMasks', 'all', 'BlockType', 'ToWorkspace');
for j = 1:numel(tw)
    fprintf('ToWorkspace "%s" → 变量 %s\n', strrep(tw{j}, 'sdruqpskrx_offline/', ''), ...
        get_param(tw{j}, 'VariableName'));
end
close_system('sdruqpskrx_offline', 0);
fprintf('已生成 %s\n', outFile);
end
