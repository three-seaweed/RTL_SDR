%% FM 广播复基带信号（IQ 数据）时域、频域与对称性分析脚本
% 适用场景：RTL-SDR 中心频率 103.9 MHz 采集的 FM 复包络信号 x_L(t) = I(t) + j*Q(t)
% 说明：
%   1. 支持读取多种 IQ 文件格式（RTL-SDR 原始 uint8 交织、float32/int16 交织、.mat 文件）
%   2. 若暂未指定数据文件，自动生成带频偏与复合调制（L+R、19kHz导频、38kHz L-R）的
%      仿真 FM 复基带信号，确保脚本可直接运行验证流程。
%   3. 由于更换了新的 RTL-SDR 设备，脚本会自动估计当前数据的载波频偏（Hz 与 ppm），
%      不依赖旧设备的频偏标定值。

% 若工作区已存在 IQ_FILE / IQ_FS 变量（由采集-分析流水线运行器预置），保留它们不被清掉，
% 本脚本调用结束后自动改用实测数据；直接 F5 运行则仍是内置仿真模式。
clearvars -except IQ_FILE IQ_FS; clc; close all;

%% ==================== 1. 参数配置区（按实验实际情况修改） ====================
cfg.fc_Hz       = 103.9e6;      % 中心频率：103.9 MHz
cfg.Fs          = 300e3;        % 采样率 Fs（Hz），RTL-SDR 合法区间 (225k,300k] 或 (900k,3.2M]
cfg.data_file   = '';           % IQ 文件路径，留空 '' 则使用内置仿真 FM 数据
cfg.file_format = 'auto';       % 可选: 'auto' | 'uint8_iq' | 'int16_iq' | 'float32_iq' | 'mat'
cfg.max_samples = 600000;       % 最大读取点数（Fs=300kHz 时对应 2 秒，防止内存过大）

% 时域局部放大观察窗口（单位：秒）
cfg.zoom_start_s = 0.010;       % 局部起始时刻 10 ms
cfg.zoom_dur_s   = 0.0005;      % 局部窗口长度 0.5 ms（可看到清晰的包络与 I/Q 振荡）

% Welch PSD 估计参数
cfg.nfft        = 4096;         % FFT 点数（决定频率分辨率 df = Fs / nfft）
cfg.win_len     = 4096;         % 窗长（通常与 nfft 相同）
cfg.noverlap    = 2048;         % 50% 重叠

% 仿真模式参数（仅当 cfg.data_file 为空时生效）
cfg.sim_dur_s   = 1.0;          % 仿真时长 1 秒
cfg.sim_cfo_Hz  = +4.2e3;       % 模拟新 RTL-SDR 的载波频偏（例如 +4.2 kHz ≈ +40.4 ppm）
cfg.sim_snr_dB  = 25;           % 模拟信噪比（dB）

% 外部运行器覆盖接口：run 脚本先在基工作区放 IQ_FILE / IQ_FS，再调用本脚本
if exist('IQ_FILE', 'var') && ~isempty(IQ_FILE)
    cfg.data_file = char(IQ_FILE);      % 兼容字符串 cell 或 char
end
if exist('IQ_FS', 'var') && ~isempty(IQ_FS)
    cfg.Fs = double(IQ_FS);
end

% 图谱输出目录（-batch 无头运行时也把三张图存成 PNG，便于写实验报告）
cfg.fig_dir = 'figs_out';

%% ==================== 2. 读取 IQ 数据或生成仿真 FM 信号 ====================
if isempty(cfg.data_file)
    fprintf('[提示] 未指定数据文件，正在生成 103.9 MHz FM 复合立体声复基带仿真数据...\n');
    [xL, Fs] = generate_sim_fm_iq(cfg.Fs, cfg.sim_dur_s, cfg.sim_cfo_Hz, cfg.sim_snr_dB);
    data_source = '内置 FM 复合立体声仿真数据';
else
    [xL, Fs] = load_iq_data(cfg.data_file, cfg.file_format, cfg.Fs, cfg.max_samples);
    data_source = cfg.data_file;
end

% 统一转为列向量（double 复数），便于后续矩阵与 DSP 函数处理
xL = double(xL(:));
N  = length(xL);                % 总采样点数
T_total = N / Fs;               % 总采样时长（秒）
t  = (0:N-1).' / Fs;            % 时间轴（列向量，.' 表示非共轭转置）

% 去除微小的直流偏置（RTL-SDR 常见零频泄漏），保留原始副本用于对比
xL_mean = mean(xL);
xL_dc_removed = xL - xL_mean;

% 提取 I(t), Q(t), A(t)
I_t = real(xL_dc_removed);      % 同相分量 I(t) = Re{x_L(t)}
Q_t = imag(xL_dc_removed);      % 正交分量 Q(t) = Im{x_L(t)}
A_t = abs(xL_dc_removed);       % 瞬时包络 A(t) = |x_L(t)|

%% ==================== 3. 计算功率谱密度（Welch 法） ====================
win = hann(cfg.win_len);        % 汉宁窗，抑制频谱泄漏

% 注意：
%   - 对复信号 xL，使用 'centered' 使频率轴位于 [-Fs/2, +Fs/2)
%   - 对实信号 I(t)、Q(t)，MATLAB 的 pwelch 默认输出单边谱 [0, Fs/2]；
%     为了与复信号 x_L(t) 在同一 [-Fs/2, +Fs/2) 双边频率轴下直观对比，
%     必须显式指定 'centered'（双边居中谱）！
[P_xL, f_Hz] = pwelch(xL_dc_removed, win, cfg.noverlap, cfg.nfft, Fs, 'centered');
[P_I,  ~   ] = pwelch(I_t,           win, cfg.noverlap, cfg.nfft, Fs, 'centered');
[P_Q,  ~   ] = pwelch(Q_t,           win, cfg.noverlap, cfg.nfft, Fs, 'centered');

% 构造三种对称/镜像变换信号
xL_rev      = flipud(xL_dc_removed);       % x_L(-t)  ：时间反转（列向量上下翻转）
xL_conj     = conj(xL_dc_removed);         % x_L*(t)  ：复共轭（Q 路取反）
xL_conj_rev = flipud(conj(xL_dc_removed)); % x_L*(-t) ：共轭 + 时间反转

[P_rev,      ~] = pwelch(xL_rev,      win, cfg.noverlap, cfg.nfft, Fs, 'centered');
[P_conj,     ~] = pwelch(xL_conj,     win, cfg.noverlap, cfg.nfft, Fs, 'centered');
[P_conj_rev, ~] = pwelch(xL_conj_rev, win, cfg.noverlap, cfg.nfft, Fs, 'centered');

% 转换为 dB/Hz（加 eps 防止 log10(0) 产生 -Inf）
to_dB = @(P) 10 * log10(P + eps);
f_kHz = f_Hz / 1e3;             % 频率轴换算为 kHz

%% ==================== 4. 自动计算关键实验指标 ====================
df_Hz = Fs / cfg.nfft;          % Welch 频率分辨率（Hz）

% 4.1 峰值频率与质心频偏估计（针对宽带 FM，质心法比单点峰值更稳健）
[pk_val, pk_idx] = max(P_xL);
f_peak_Hz = f_Hz(pk_idx);

% 在峰值附近 ±120 kHz 窗口内计算功率加权质心作为载波频偏估计。
% 注意两点（实测教训）：
%   a) 必须限制 blob 宽度，否则邻台谱肩会混入拉偏质心几十 kHz；
%   b) 必须挖掉 |f|<3 kHz 的零频泄漏（RTL 本振直流尖峰），否则尖峰会把质心往 0 Hz 拉。
in_band = (abs(f_Hz - f_peak_Hz) <= min(120e3, Fs/2 * 0.9)) & (abs(f_Hz) > 3e3);
f_centroid_Hz = sum(f_Hz(in_band) .* P_xL(in_band)) / sum(P_xL(in_band));
est_ppm = (f_centroid_Hz / cfg.fc_Hz) * 1e6;

% 4.2 占用带宽估计（99% 能量带宽 OBW 与 -20 dB 带宽）
P_band = P_xL(in_band);
f_band = f_Hz(in_band);
cumP = cumsum(P_band) / sum(P_band);
f_low_99  = f_band(find(cumP >= 0.005, 1, 'first'));
f_high_99 = f_band(find(cumP >= 0.995, 1, 'first'));
obw99_kHz = (f_high_99 - f_low_99) / 1e3;

P_dB_xL = to_dB(P_xL);
above_20dB = f_Hz(P_dB_xL >= (max(P_dB_xL) - 20));
bw20_kHz = (max(above_20dB) - min(above_20dB)) / 1e3;

% 4.3 包络恒定性指标（FM 信号理论上为恒包络，A(t) 相对起伏应较小）
A_mean = mean(A_t);
A_std  = std(A_t);
env_cv = (A_std / A_mean) * 100; % 变异系数（%）

% 4.4 对称性数值验证（计算变换后 PSD 与理论预期的差异）
% 理论：S_{x(-t)}(f) = S_x(-f)，S_{x*(t)}(f) = S_x(-f)，S_{x*(-t)}(f) = S_x(f)
% 注意：当 nfft 为偶数时，centered 频率轴包含 -Fs/2 但不含 +Fs/2，
% 翻转后需对齐 0 Hz 索引，这里对比排除最左端 -Fs/2 点的对称区间 (2:end)
% 指标用 RMS 误差（全带逐 bin 的 dB 差方均根）比 max 更稳健：
% max 会被个别深谱陷 bin 放大（小绝对差经 log 放大成几 dB），RMS 反映整体重合程度
diff_rev_vs_flip  = sqrt(mean((to_dB(P_rev(2:end))      - to_dB(flipud(P_xL(2:end)))).^2));
diff_conj_vs_flip = sqrt(mean((to_dB(P_conj(2:end))     - to_dB(flipud(P_xL(2:end)))).^2));
diff_cr_vs_orig   = sqrt(mean((to_dB(P_conj_rev(2:end)) - to_dB(P_xL(2:end))).^2));

%% ==================== 5. 打印实验记录汇总表 ====================
fprintf('\n==================== 实验记录关键指标汇总 ====================\n');
fprintf('数据来源           : %s\n', data_source);
fprintf('中心频率 fc        : %.3f MHz\n', cfg.fc_Hz / 1e6);
fprintf('采样率 Fs          : %.3f kHz (%.3f MHz)\n', Fs / 1e3, Fs / 1e6);
fprintf('采样点数 N         : %d 点\n', N);
fprintf('总采样时长 T       : %.4f s\n', T_total);
fprintf('PSD 频率分辨率 df  : %.2f Hz (NFFT = %d)\n', df_Hz, cfg.nfft);
fprintf('--------------------------------------------------------------\n');
fprintf('原始均值 (直流偏置): %.4e + j*(%.4e)\n', real(xL_mean), imag(xL_mean));
fprintf('I(t) 均值 / 方差   : %.4e / %.4e\n', mean(I_t), var(I_t));
fprintf('Q(t) 均值 / 方差   : %.4e / %.4e\n', mean(Q_t), var(Q_t));
fprintf('包络 A(t) 均值/标准差: %.4f / %.4f (相对起伏 CV = %.2f%%)\n', A_mean, A_std, env_cv);
fprintf('--------------------------------------------------------------\n');
fprintf('频谱峰值位置       : %+.2f kHz\n', f_peak_Hz / 1e3);
fprintf('功率质心频偏估计   : %+.2f kHz (约 %+.2f ppm @ %.1f MHz)\n', ...
        f_centroid_Hz / 1e3, est_ppm, cfg.fc_Hz / 1e6);
fprintf('99%% 占用带宽 OBW   : %.2f kHz\n', obw99_kHz);
fprintf('-20 dB 估计带宽    : %.2f kHz\n', bw20_kHz);
fprintf('--------------------------------------------------------------\n');
fprintf('对称性数值验证（全带逐 bin dB 差的 RMS，越接近 0 越好）：\n');
fprintf('  |PSD[x_L(-t)]  - PSD[x_L](-f)|_rms = %.4f dB\n', diff_rev_vs_flip);
fprintf('  |PSD[x_L*(t)]  - PSD[x_L](-f)|_rms = %.4f dB\n', diff_conj_vs_flip);
fprintf('  |PSD[x_L*(-t)] - PSD[x_L](+f)|_rms = %.4f dB\n', diff_cr_vs_orig);
fprintf('==============================================================\n\n');

%% ==================== 6. 绘图 1：时域波形（全段 + 局部细节） ====================
idx_start = max(1, round(cfg.zoom_start_s * Fs) + 1);
idx_end   = min(N, idx_start + round(cfg.zoom_dur_s * Fs) - 1);
t_zoom_ms = t(idx_start:idx_end) * 1e3;  % 局部时间轴（ms）

figure('Name', '图1：I(t), Q(t), A(t) 时域波形', 'Position', [80, 80, 1100, 720]);

% 左列：全段波形（若点数过多，绘图时降采样显示以防卡顿）
step_plot = max(1, floor(N / 20000));
idx_all = 1:step_plot:N;

subplot(3, 2, 1);
plot(t(idx_all), I_t(idx_all), 'b'); grid on;
title('同相分量 I(t) = Re\{x_L(t)\}（全段）');
xlabel('时间 t (s)'); ylabel('幅度');

subplot(3, 2, 3);
plot(t(idx_all), Q_t(idx_all), 'r'); grid on;
title('正交分量 Q(t) = Im\{x_L(t)\}（全段）');
xlabel('时间 t (s)'); ylabel('幅度');

subplot(3, 2, 5);
plot(t(idx_all), A_t(idx_all), 'k'); grid on;
title(sprintf('瞬时包络 A(t) = |x_L(t)|（全段，CV = %.1f%%）', env_cv));
xlabel('时间 t (s)'); ylabel('幅度');
ylim([0, max(A_t)*1.2]);

% 右列：局部细节波形
subplot(3, 2, 2);
plot(t_zoom_ms, I_t(idx_start:idx_end), 'b', 'LineWidth', 1.1); grid on;
title(sprintf('I(t) 局部细节 (%.2f ~ %.2f ms)', t_zoom_ms(1), t_zoom_ms(end)));
xlabel('时间 t (ms)'); ylabel('幅度');

subplot(3, 2, 4);
plot(t_zoom_ms, Q_t(idx_start:idx_end), 'r', 'LineWidth', 1.1); grid on;
title(sprintf('Q(t) 局部细节 (%.2f ~ %.2f ms)', t_zoom_ms(1), t_zoom_ms(end)));
xlabel('时间 t (ms)'); ylabel('幅度');

subplot(3, 2, 6);
plot(t_zoom_ms, A_t(idx_start:idx_end), 'k', 'LineWidth', 1.1); grid on;
title('A(t) = |x_L(t)| 局部细节（观察恒包络特性）');
xlabel('时间 t (ms)'); ylabel('幅度');
ylim([0, max(A_t)*1.2]);

sgtitle(sprintf('103.9 MHz FM 复基带信号时域波形（Fs = %.1f kHz）', Fs/1e3));

%% ==================== 7. 绘图 2：I(t)、Q(t)、x_L(t) 的 PSD ====================
figure('Name', '图2：I(t), Q(t), x_L(t) 功率谱密度', 'Position', [140, 100, 1000, 680]);

subplot(3, 1, 1);
plot(f_kHz, to_dB(P_I), 'b', 'LineWidth', 1.1); grid on;
title('实信号 I(t) 的双边功率谱密度 S_I(f)（必关于 f=0 偶对称）');
xlabel('基带频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

subplot(3, 1, 2);
plot(f_kHz, to_dB(P_Q), 'r', 'LineWidth', 1.1); grid on;
title('实信号 Q(t) 的双边功率谱密度 S_Q(f)（必关于 f=0 偶对称）');
xlabel('基带频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

subplot(3, 1, 3);
plot(f_kHz, to_dB(P_xL), 'k', 'LineWidth', 1.2); hold on;
xline(f_centroid_Hz/1e3, '--m', sprintf('质心频偏 %+.2f kHz', f_centroid_Hz/1e3), ...
      'LabelVerticalAlignment', 'bottom');
grid on;
title('复包络信号 x_L(t) = I(t)+jQ(t) 的功率谱密度 S_{x_L}(f)（一般不对称，可分辨正负频偏）');
xlabel('基带频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

sgtitle(sprintf('I(t)、Q(t) 与复包络 x_L(t) 的 PSD 对比（NFFT=%d, df=%.1f Hz）', cfg.nfft, df_Hz));

%% ==================== 8. 绘图 3：时间反转、共轭与共轭反转的 PSD 对比 ====================
figure('Name', '图3：x_L(t) 及其时间反转/共轭变换的 PSD 对比', 'Position', [200, 120, 1100, 720]);

subplot(2, 2, 1);
plot(f_kHz, to_dB(P_xL), 'k', 'LineWidth', 1.2); grid on;
xline(0, ':r');
title('原始复信号 x_L(t) 的 PSD：S_{x_L}(f)');
xlabel('频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

subplot(2, 2, 2);
plot(f_kHz, to_dB(P_rev), 'b', 'LineWidth', 1.2); grid on;
xline(0, ':r');
title('时间反转 x_L(-t) 的 PSD：S_{x_L}(-f)（关于零频镜像翻转）');
xlabel('频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

subplot(2, 2, 3);
plot(f_kHz, to_dB(P_conj), 'g', 'LineWidth', 1.2); grid on;
xline(0, ':r');
title('复共轭 x_L^*(t) 的 PSD：S_{x_L}(-f)（关于零频镜像翻转）');
xlabel('频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

subplot(2, 2, 4);
plot(f_kHz, to_dB(P_conj_rev), 'm', 'LineWidth', 1.2); hold on;
plot(f_kHz, to_dB(P_xL), '--k', 'LineWidth', 0.9);
grid on; xline(0, ':r');
legend('x_L^*(-t)', 'x_L(t) 原始参考', 'Location', 'best');
title('共轭+时间反转 x_L^*(-t) 的 PSD：S_{x_L}(f)（与原谱完全重合）');
xlabel('频率 f (kHz)'); ylabel('PSD (dB/Hz)');
xlim([-Fs/2e3, Fs/2e3]);

sgtitle('复信号时域变换对功率谱密度（PSD）对称性与镜像关系的影响');

%% ==================== 8.5 自动保存图谱 PNG（便于整理实验报告） ====================
if ~exist(cfg.fig_dir, 'dir')
    mkdir(cfg.fig_dir);
end
% findobj 返回句柄数组；[f.Number] 取出各图编号，sort 按图号升序排列后再逐张打印
name_map = {'time_domain', 'psd_iq_xL', 'psd_symmetry'};
ord = [findobj('Type', 'figure').Number];
[~, si] = sort(ord);
fig_list = findobj('Type', 'figure');
fig_list = fig_list(si);
for k = 1:numel(fig_list)
    kname = 'extra_fig';
    if k <= numel(name_map), kname = name_map{k}; end
    out_png = fullfile(cfg.fig_dir, sprintf('fig%d_%s.png', k, kname));
    print(fig_list(k), out_png, '-dpng', '-r150');
    fprintf('[存图] %s\n', out_png);
end

%% ==================== 9. 局部函数定义区 ====================

function [xL, Fs] = generate_sim_fm_iq(Fs, dur_s, cfo_Hz, snr_dB)
    % 生成接近真实 FM 立体声广播的复基带信号 x_L(t)
    N = round(Fs * dur_s);
    t = (0:N-1).' / Fs;

    % 构造立体声复合基带信号 m(t)：
    %   1) L+R 单声道音频分量 (0~15 kHz)：用多音模拟语音/音乐
    L_sig = 0.45*cos(2*pi*1000*t) + 0.30*cos(2*pi*2600*t);
    R_sig = 0.45*cos(2*pi*1000*t) - 0.25*cos(2*pi*3800*t);
    m_mono = 0.45 * (L_sig + R_sig);

    %   2) 19 kHz 立体声导频（占约 10% 频偏）
    m_pilot = 0.10 * cos(2*pi*19e3*t);

    %   3) 38 kHz DSB-SC 调制的 L-R 差分信号 (23~53 kHz)
    m_diff = 0.45 * (L_sig - R_sig) .* cos(2*pi*38e3*t);

    % 复合调制信号归一化
    m_t = m_mono + m_pilot + m_diff;
    m_t = m_t / max(abs(m_t));

    % FM 频率调制：最大频偏 kf = 75 kHz（我国/国际广播 FM 标准）
    kf = 75e3;
    phi_t = 2 * pi * kf * cumsum(m_t) / Fs;

    % 复包络信号，并叠加模拟的 RTL-SDR 载波频偏 cfo_Hz
    x_clean = exp(1j * (phi_t + 2*pi*cfo_Hz*t));

    % 叠加复高斯白噪声（AWGN）
    sig_pow = mean(abs(x_clean).^2);
    noise_pow = sig_pow / (10^(snr_dB / 10));
    noise = sqrt(noise_pow / 2) * (randn(N, 1) + 1j * randn(N, 1));
    xL = x_clean + noise;
end

function [xL, Fs] = load_iq_data(filepath, fmt, Fs_default, max_samples)
    % 兼容读取 RTL-SDR 常见 IQ 文件格式
    if ~isfile(filepath)
        error('找不到指定的 IQ 文件：%s', filepath);
    end
    [~, ~, ext] = fileparts(filepath);
    Fs = Fs_default;

    if strcmpi(fmt, 'auto')
        if strcmpi(ext, '.mat')
            fmt = 'mat';
        elseif strcmpi(ext, '.dat') || strcmpi(ext, '.bin') || strcmpi(ext, '.u8')
            fmt = 'uint8_iq';
        elseif strcmpi(ext, '.cfile') || strcmpi(ext, '.fc32') || strcmpi(ext, '.raw')
            fmt = 'float32_iq';
        else
            fmt = 'uint8_iq';
        end
    end

    switch lower(fmt)
        case 'uint8_iq'
            % RTL-SDR 原始 8-bit 无符号交织格式：I0, Q0, I1, Q1, ... 范围 [0, 255]
            fid = fopen(filepath, 'rb');
            raw = fread(fid, 2 * max_samples, 'uint8=>double');
            fclose(fid);
            raw = (raw - 127.5) / 127.5; % 归一化到 [-1, 1]
            xL = raw(1:2:end) + 1j * raw(2:2:end);

        case 'int16_iq'
            fid = fopen(filepath, 'rb');
            raw = fread(fid, 2 * max_samples, 'int16=>double');
            fclose(fid);
            raw = raw / 32768;
            xL = raw(1:2:end) + 1j * raw(2:2:end);

        case 'float32_iq'
            fid = fopen(filepath, 'rb');
            raw = fread(fid, 2 * max_samples, 'float32=>double');
            fclose(fid);
            xL = raw(1:2:end) + 1j * raw(2:2:end);

        case 'mat'
            S = load(filepath);
            fn = fieldnames(S);
            xL = [];
            for k = 1:numel(fn)
                val = S.(fn{k});
                if isa(val, 'timeseries')
                    % 兼容 Simulink To Workspace 导出的 timeseries（如 rtlsdr_data）
                    d = squeeze(val.Data);
                    if size(d, 1) > 1 && size(d, 2) > 1
                        xL = d(:);
                    else
                        xL = d(:);
                    end
                    break;
                elseif isnumeric(val) && ~isreal(val) && numel(val) > 100
                    xL = val(:);
                    break;
                end
            end
            if isempty(xL)
                error('MAT 文件中未找到复数 IQ 变量或 timeseries 对象。');
            end
            if isfield(S, 'Fs') && isnumeric(S.Fs)
                Fs = double(S.Fs(1));
            elseif isfield(S, 'fs') && isnumeric(S.fs)
                Fs = double(S.fs(1));
            end
            if numel(xL) > max_samples
                xL = xL(1:max_samples);
            end

        otherwise
            error('不支持的文件格式：%s', fmt);
    end
end
