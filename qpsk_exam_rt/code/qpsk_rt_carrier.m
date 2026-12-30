function [v, rx] = qpsk_rt_carrier(rx, s)
%QPSK_RT_CARRIER 判决引导载波相位轨迹恢复（前馈、按块向量化，无环路）
%
%   [v, rx] = qpsk_rt_carrier(rx, s)     s：定时恢复后的符号（1 样本/符号）
%
% 思路：先用上一块末端线性预测 θ_pred(k) 把符号转到理想 QPSK 点附近，逐符号判决并取
% 有界相位误差 e ∈ (−45°,45°]（它 = 真实残差相位 mod 90°）。把符号按 C 个一组（约 0.1 ms）
% 求四重圆周均值 ψ（对 90° 模糊免疫），相邻组相位变化极小 → 直接解卷绕得到残差相位轨迹，
% 三角窗平滑（约 ±1 ms）后回插到每个符号，二次修正。块末对轨迹末端 20 ms 做线性拟合，作为下一块的预测。
% 预测只用线性（不用二次曲率外推：10 ms 窗估的曲率外推 100 ms 会把噪声放大百倍并反馈发散，
% 单元测试实测）；块内真实弯曲由逐块测得的轨迹本身跟上。
% 约束：组间相位变化 < 45°，即预测频偏偏差 < Rsym/(8C)；C 取约 0.02 ms 时容限约 6 kHz，
% 足以承受 12 kHz/s 量级的频偏摆动（仿真 hard500k 用例），组内 4~10 个符号的四重圆周均值在
% 10 dB 信噪比下仍不会误解卷绕。
% 残余 90°·M 常量模糊由每帧的 Barker 前导相位校正消除。
C = rx.car.C;  Wa = rx.car.Wa;  car = rx.car;
v = complex(zeros(0,1));
if isempty(s), return, end
if any(~isfinite(s)), s(~isfinite(s)) = 0; end    % 非有限样本（异常输入）置零，不污染轨迹
if ~isempty(car.carry) && rx.kOut ~= car.kCar + numel(car.carry)
    % 符号流断号（理论上不该发生）：丢弃缓存从新位置重来，不中断整场接收
    warning('qpsk_rt: 载波级输入不连续（期望 %d 得到 %d），重置缓存', ...
        car.kCar + numel(car.carry), rx.kOut);
    car.carry = complex(zeros(0,1));  car.ok = false;
    car.thTail = zeros(0, 1);  car.kTail = zeros(0, 1);
end
if isempty(car.carry)
    car.kCar = rx.kOut;
end
sAll = [car.carry; s(:)];
nC = floor(numel(sAll)/C);
if nC < 4*Wa + 2                                  % 不足一个平滑窗：先攒着
    car.carry = sAll;  rx.car = car;  return
end
nUse = nC*C;
u0 = sAll(1:nUse);  car.carry = sAll(nUse+1:end);
k = (car.kCar : car.kCar + nUse - 1).';
car.kOut = car.kCar;  car.kCar = car.kCar + nUse;

% ---- 预测轨迹 ----
if car.ok
    thP = car.theta + car.w*(k - car.kEnd);        % 上一块末端线性外推
else
    thP = zeros(size(k));                          % 首块：残差即真实相位（mod 90°）
end
u = u0 .* exp(-1j*thP);

% ---- 有界相位误差 + 分组四重圆周均值 + 解卷绕 ----
idx = mod(round((angle(u) - pi/4)/(pi/2)), 4);
e = angle(u .* exp(-1j*(pi/4 + idx*pi/2)));
E = reshape(e, C, nC);
S4 = sum(exp(4j*E), 1);                           % 1×nC
Psi = unwrap(angle(S4))/4;                        % 相对预测的残差轨迹（起点落在 ±45° 内）
kc = k(1) + ((0:nC-1) + 0.5)*C;                   % 组中心绝对符号序号
thC = thP(round(kc - k(1)) + 1);  thC = thC(:) + Psi(:);   % 总轨迹 = 预测 + 残差（列）

% ---- 居中平滑（带上一块末尾 2Wa 个组，块边界处窗口仍是完整居中窗，无单边偏差）----
if car.ok && numel(car.thTail) >= 2*Wa
    thAll = [car.thTail; thC];  kAll = [car.kTail; kc(:)];
else
    thAll = thC;  kAll = kc(:);
end
Ps = movmean(movmean(thAll, [Wa Wa]), [Wa Wa]);
Ps = Ps(end-nC+1:end);  kAll = kAll(end-nC+1:end);
r = interp1(kAll, Ps, k, 'linear', 'extrap');     % 平滑后总轨迹回插到每个符号
v = u0 .* exp(-1j*r);
car.thTail = thC(max(1, end-2*Wa+1):end);  car.kTail = kc(max(1, end-2*Wa+1):end).';

% ---- 块末线性拟合 → 下一块预测状态（末端相位 theta、斜率 w [rad/符号]）----
nF = min(nC, car.nFit);
kk = kAll(end-nF+1:end);  tt = Ps(end-nF+1:end);  dkf = kk - k(end);
A = [ones(nF, 1), dkf];
c = A \ tt;
car.theta = c(1);  car.w = c(2);
car.kEnd = k(end);  car.ok = true;
car.fRes = rx.cfo + car.w*rx.P.Rsym/(2*pi);       % 残余频偏估计（粗 + 细）[Hz]
rx.car = car;
end
