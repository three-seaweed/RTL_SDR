function SimParams = exam_init(useCodegen)
% EXAM_INIT  崔楠版考核参数（基于 sdruqpskreceiver_init.m 的 cuinan 文件夹版本）
%   实测确认（2026-12-17 真实信号闭环）：Rsym=300 kBaud、Message='WSXRFVYHN'
%   （9 字符——考试当天按实际发射口令改！）、每帧 30 条、报文格式 '%s %03d\n'
%   （14 字符/条）→ 帧长 (26+30×14×7)/2 = 1483 符号。
%   成形为完整升余弦 RC（非 RRC），占用带宽 (1+β)×Rsym = 450 kHz。
%   中心频率 450 MHz、RTL 前端 2.4 MS/s（SDRFrontEndSampleRate×4）。
%   dongle ppm 校正 = 37（用户确认）。

%% General simulation parameters
if useCodegen
    SimParams.Rsym = 0.5e6;
else
    SimParams.Rsym = 0.3e6;      % 崔楠版实测 300 kBaud（占用 450 kHz/(1+0.5)）
end

SimParams.ModulationOrder = 4;
SimParams.Interpolation = 2;
SimParams.Decimation = 1;
SimParams.Tsym = 1/SimParams.Rsym;
SimParams.Fs   = SimParams.Rsym * SimParams.Interpolation;

%% Frame Specifications
SimParams.BarkerCode      = [+1 +1 +1 +1 +1 -1 -1 +1 +1 -1 +1 -1 +1];
SimParams.BarkerLength    = length(SimParams.BarkerCode);
SimParams.HeaderLength    = SimParams.BarkerLength * 2;
SimParams.Message         = 'WSXRFVYHN';             % 实测口令；考试当天按实际改
SimParams.MessageLength   = length(SimParams.Message) + 5;
SimParams.NumberOfMessage = 30;                      % 实测 30 条/帧
SimParams.PayloadLength   = SimParams.NumberOfMessage * SimParams.MessageLength * 7;
SimParams.FrameSize       = (SimParams.HeaderLength + SimParams.PayloadLength) ...
    / log2(SimParams.ModulationOrder);
SimParams.FrameTime       = SimParams.Tsym*SimParams.FrameSize;

%% Rx parameters
SimParams.RolloffFactor     = 0.5;
SimParams.ScramblerBase     = 2;
SimParams.ScramblerPolynomial           = [1 1 1 0 1];
SimParams.ScramblerInitialConditions    = [0 0 0 0];
SimParams.RaisedCosineFilterSpan = 10;
SimParams.DesiredPower                  = 1;
SimParams.AveragingLength               = 50;
SimParams.MaxPowerGain                  = 60;
SimParams.MaximumFrequencyOffset        = 6e3;
K = 1;
A = 1/sqrt(2);
SimParams.PhaseRecoveryLoopBandwidth    = 0.01;
SimParams.PhaseRecoveryDampingFactor    = 1;
SimParams.TimingRecoveryLoopBandwidth   = 0.01;
SimParams.TimingRecoveryDampingFactor   = 1;
SimParams.TimingErrorDetectorGain       = 2.7*2*K*A^2+2.7*2*K*A^2;
SimParams.PreambleDetectorThreshold     = 0.8;

%% Message generation and BER calculation parameters
msgSet = zeros(SimParams.NumberOfMessage * SimParams.MessageLength, 1);
for msgCnt = 0 : SimParams.NumberOfMessage-1
    msgSet(msgCnt * SimParams.MessageLength + (1 : SimParams.MessageLength)) = ...
        sprintf('%s %03d\n', SimParams.Message, msgCnt);
end
bits = de2bi(msgSet, 7, 'left-msb')';
SimParams.MessageBits = bits(:);

SimParams.BerMask = zeros(SimParams.NumberOfMessage * length(SimParams.Message) * 7, 1);
for i = 1 : SimParams.NumberOfMessage
    SimParams.BerMask( (i-1) * length(SimParams.Message) * 7 + ( 1: length(SimParams.Message) * 7) ) = ...
        (i-1) * SimParams.MessageLength * 7 + (1 : length(SimParams.Message) * 7);
end

%% SDR receiver parameters
SimParams.SDRCenterFrequency           = 450e6;   % 崔楠版实测 450 MHz
SimParams.SDRGain                      = 15;
SimParams.SDRFrontEndSampleRate        = SimParams.Rsym * 2;
SimParams.SDRFrameLength               = SimParams.Interpolation * SimParams.FrameSize;

SimParams.SDRFrameTime                 = SimParams.SDRFrameLength/SimParams.SDRFrontEndSampleRate;
SimParams.StopTime                      = 10;
end
