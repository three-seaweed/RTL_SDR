% run_cuinan_replay.m —— 修复版崔楠模型离线回放测试信号，验证完整解调
% 流程：加载 sdruqpskrx_cuinan_fixed.slx 副本 → RTL 块换 From Workspace（显式
%       帧周期采样时间）→ 回放 cuinan_test.mat → 取 bitout 解出文本 + BER
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);            % FrameSynchronizer.m + sdruqpskreceiver_init.m（崔楠版）
addpath(pwd);             % 修复版 slx 在此

mdl = 'sdruqpskrx_cuinan_fixed';
load_system(fullfile(pwd, [mdl '.slx']));

% ---- RTL → From Workspace（幂等：已有 dataFromMat 则直接复用）----
sp0 = sdruqpskreceiver_init(false);
frameTs = sprintf('%.16g', sp0.SDRFrameLength / sp0.SDRFrontEndSampleRate);
% 注意：必须全精度（num2str 默认截成 0.0045933）——模型内 ERC 采样时间按精确值
% 0.00459333333 传播，截断值会让 Rate Transition 数据完整性检查报错终止仿真
blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
rtlBlk = '';  hasFW = false;
for j = 1:numel(blks)
    nm = strrep(blks{j}, [mdl '/'], '');
    if strcmp(nm, 'dataFromMat'), hasFW = true; end
    try
        rt = get_param(blks{j}, 'ReferenceBlock');
        if ~isempty(rt) && contains(rt, 'sdrrlib')
            rtlBlk = blks{j};
        end
    catch
    end
end
if hasFW && isempty(rtlBlk)
    fprintf('已存在 dataFromMat（上次已替换），直接复用\n');
elseif ~isempty(rtlBlk)
    rph = get_param(rtlBlk, 'PortHandles');
    ln  = get_param(rph.Outport(1), 'Line');
    dph = get_param(ln, 'DstPortHandle');
    dstBlk = get_param(dph(1), 'Parent');
    dstPort = get_param(dph(1), 'PortNumber');
    fprintf('RTL 下游: %s #%d\n', strrep(dstBlk, [mdl '/'], ''), dstPort);

    pos = get_param(rtlBlk, 'Position');
    delete_block(rtlBlk);
    fwName = [mdl '/dataFromMat'];
    add_block('simulink/Sources/From Workspace', fwName, ...
        'VariableName', 'rtlsdr_data', 'Position', pos, ...
        'Interpolate', 'off', 'SampleTime', frameTs, ...
        'OutputAfterFinalValue', 'Holding final value');
    ph = get_param(fwName, 'PortHandles');
    tgt = get_param(dstBlk, 'PortHandles');
    tgt = tgt.Inport(dstPort);
    oldLn = get_param(tgt, 'Line');
    if oldLn ~= -1, delete_line(oldLn); end
    add_line(mdl, ph.Outport(1), tgt);
else
    error('模型里既无 RTL 块也无 dataFromMat，状态异常');
end

set_param(mdl, 'SimulationMode', 'normal');
save_system(mdl);

% ---- 载入测试信号并仿真（StopTime 按数据时长，不是 init 的 10 s——
%      数据只有几帧时模型会空转数千帧周期直到内存耗尽）----
% 二分排查：batch 命令里先 run useClean=1 再调本函数即用零损伤信号
sigFile = 'cuinan_test.mat';
if exist('useClean', 'var') && useClean, sigFile = 'cuinan_clean.mat'; end
fprintf('使用信号文件: %s\n', sigFile);
S = load(sigFile);
assignin('base', 'rtlsdr_data', S.ts);
nData = numel(S.ts.Time);
stopT = S.ts.Time(end) + str2double(frameTs) * 2;   % 数据时长 + 2 个帧周期余量
set_param(mdl, 'StopTime', sprintf('%.16g', stopT));
% 自动处理速率转换 + 忽略定步长自动选择诊断（帧周期与内部采样时间非整倍数时防警告）
try
    set_param(mdl, 'AutomaticallyHandleRateTransition', 'on');
catch
end
try
    set_param(mdl, 'AutomaticSolverParameterSelection', 'none');
catch
end
fprintf('回放 %d 帧，帧周期 %s s，StopTime=%.6f\n', nData, frameTs, stopT);
out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');

% ---- 取结果：bitout 解文本，BER Display 值 ----
bitTS = out.bitout;
D = bitTS.Data;                              % [2730 × 1 × Nfr]
fprintf('\nbitout 尺寸: %s\n', mat2str(size(D)));
nFrR = size(D, 3);
for k = 1:nFrR
    b = squeeze(D(:,:,k));
    txt = char(bi2de(reshape(b, 7, []).', 'left-msb'));
    fprintf('--- 帧 %d 解码文本 ---\n%s', k, txt);
end
disp('=== run_cuinan_replay done ===');
