function opt = qpsk_opts(opt, varargin)
%QPSK_OPTS 名称-值参数解析：qpsk_opts(初始结构体, 'gain', 20, 'sec', 12, ...)
% 未给出的字段取 config.m 全局默认（fc 永远是显式入参，不在默认里）。
% 未知字段名直接报错（防止把 'secs'/'gains' 这类笔误静默吞掉）。
CFG = config();
def = struct();
def.gain     = CFG.gainDb;    % RTL 手动增益 dB
def.ppm      = CFG.ppm;       % dongle 晶振频偏校正
def.dur      = CFG.durS;      % 实时采集时长 s
def.fs       = CFG.Fs;        % 采集采样率 Hz（须为符号率偶数倍）
def.msg      = CFG.MsgHead;   % 口令；'' = 自动推断
def.sec      = CFG.SecLimit;  % 离线解调取前多少 s；[] = 全时长
def.beta     = 0.5;           % 发端滚降系数
def.span     = 10;            % RRC 滤波器跨度（符号）
def.out      = '';            % 产出目录；'' = 默认规则
def.which    = {{'spectrum','const','eye','cfo'}};  % 出图集合（corr/ber 需要时显式给）
def.traces   = 300;           % 眼图轨迹数
def.eyespan  = 2;             % 眼图每条轨迹跨几个符号
def.alpha    = 0.10;          % 眼图轨迹透明度
def.nscat    = 2000;          % 星座图点数
def.berstart = [];            % BER 图起始帧号；[] = 全量
def.bershow  = 60;            % BER 图画多少帧（berstart 给定时生效）
def.f1       = 310e6;         % 扫描起点
def.f2       = 320e6;         % 扫描终点
def.extra    = [];            % 扫描附加复核频点
if nargin < 1, opt = struct(); end
if mod(numel(varargin), 2) ~= 0
    error('qpsk_opts: 参数必须成对（名称, 值）；收到 %d 个', numel(varargin));
end
for k = 1:2:numel(varargin)
    key = lower(varargin{k});
    if ~isfield(def, key)
        error('qpsk_opts: 未知参数 ''%s''（可用：%s）', varargin{k}, strjoin(fieldnames(def), ', '));
    end
    opt.(key) = varargin{k+1};
end
fn = fieldnames(def);
for k = 1:numel(fn)
    if ~isfield(opt, fn{k})
        opt.(fn{k}) = def.(fn{k});
    end
end
% struct() 里存 cell 的标准技巧会多包一层：'which' 默认值解包成 1x6 cell
if isfield(opt, 'which') && numel(opt.which) == 1 && iscell(opt.which{1})
    opt.which = opt.which{1};
end
end
