function h = fir_design(kind, fs, f1, f2, N, beta)
%FIR_DESIGN  无工具箱的 Kaiser 窗线性相位 FIR 设计（基带滤波器统一入口）
%
%   h = fir_design('lpf', fs, fpass, fstop, N, beta)   低通：通带边缘 fpass、
%                                                      阻带起点 fstop，截止取中点
%   h = fir_design('bpf', fs, fp1,  fp2,  N, beta)     带通：通带 fp1~fp2，
%                                                      中心频率处增益归一为 1
%
% 说明：本实验机没有 Signal Processing Toolbox（fir1/kaiser 不可用），
% 这里用手写 Kaiser 窗 + 截断 sinc 实现，与 fir1(..., kaiser(N,beta)) 等价。
% 线性相位 FIR 的群延时为严格常数 (N-1)/2 个样点——本实验靠这一点保证
% 38 kHz 相干载波的相位对齐（见 make_stereo_separation_model.m 注释）。

n = (0:N-1)' - (N-1)/2;                 % 以中点为原点 => 冲激响应对称（线性相位）
w = kaiser_win(N, beta);                % Kaiser 窗
switch lower(kind)
    case 'lpf'
        fc = (f1 + f2)/2 / fs;          % 截止频率（归一化到 fs）
        h = 2*fc*sinc_(2*fc*n) .* w;
        h = h / sum(h);                 % DC 增益归一
    case 'bpf'
        c1 = f1/fs; c2 = f2/fs;         % 两个低通原型之差 => 带通
        h = (2*c2*sinc_(2*c2*n) - 2*c1*sinc_(2*c1*n)) .* w;
        fc = (f1 + f2)/2;               % 中心频率处增益归一为 1
        Hc = abs(sum(h .* exp(-2j*pi*fc/fs*(0:N-1)')));
        h = h / Hc;
    otherwise
        error('kind 必须是 lpf 或 bpf');
end
end

function w = kaiser_win(N, beta)
% Kaiser 窗：w(n) = I0(beta*sqrt(1-((n-m)/m)^2)) / I0(beta)
if beta == 0
    w = ones(N,1);
    return
end
m = (N-1)/2;
x = max(1 - (((0:N-1)' - m)/m).^2, 0);
w = besseli(0, beta*sqrt(x)) / besseli(0, beta);
end

function y = sinc_(x)
% 归一化 sinc：sinc(0)=1，其余 sin(pi*x)/(pi*x)
y = ones(size(x));
idx = abs(x) > 1e-12;
y(idx) = sin(pi*x(idx))./(pi*x(idx));
end
