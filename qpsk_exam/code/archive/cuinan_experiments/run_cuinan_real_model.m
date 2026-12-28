% run_cuinan_real_model.m —— 真实录制信号回放修复版崔楠模型（正统约定验证）
% 模型的 Data Decoding（相位模糊校正/解扰/映射）即老师发端约定——真实信号喂进去
% 能解出即大功告成。StopTime 按数据时长（回放空转会内存耗尽）。
% 用法：run_cuinan_real_model('qpsk450_g20_20261217_125537.mat', 12)
function run_cuinan_real_model(matFile, secLimit)
if nargin < 2, secLimit = 12; end
dir_ = 'D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\sdr_mat\final\Final_exam_QPSK_Rx_2023_cuinan';
addpath(dir_);
addpath(pwd);

mdl = 'sdruqpskrx_cuinan_fixed';
load_system(fullfile(pwd, [mdl '.slx']));

sp0 = sdruqpskreceiver_init(false);
frameTs = sprintf('%.16g', sp0.SDRFrameLength / sp0.SDRFrontEndSampleRate);

% From Workspace 已就位？
blks = find_system(mdl, 'SearchDepth', 1, 'Type', 'Block');
hasFW = false;
for j = 1:numel(blks)
    if strcmp(strrep(blks{j}, [mdl '/'], ''), 'dataFromMat'), hasFW = true; end
end
assert(hasFW, '模型未做 From Workspace 替换（先跑 scan_cuinan_bw 或 replay 流程）');

% 数据 → timeseries（限制时长）
S = load(matFile);
Fs = S.FsADC;
x  = double(S.x16(1:min(end, round(secLimit*Fs)))) / 32767;  x = x(:);
nFr = floor(numel(x) / (S.frameLen));
x  = x(1:nFr*S.frameLen);
d  = reshape(x, S.frameLen, nFr).';
ts = timeseries(complex(d), (0:nFr-1).' * str2double(frameTs));
assignin('base', 'rtlsdr_data', ts);
fprintf('回放 %d 帧（%.2f s）\n', nFr, nFr * str2double(frameTs));

stopT = (nFr + 2) * str2double(frameTs);
set_param(mdl, 'SimulationMode', 'normal', 'StopTime', sprintf('%.16g', stopT));
out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');

D = out.bitout.Data;
fprintf('bitout 尺寸: %s\n', mat2str(size(D)));
nShow = min(size(D,3), 3);
for k = 1:nShow
    txt = reshape(char(bi2de(reshape(squeeze(D(:,:,k)), 7, []).', 'left-msb')), 1, []);
    fprintf('--- 帧 %d 解码文本 ---\n%s\n', k, txt);
end
disp('=== run_cuinan_real_model done ===');
end
