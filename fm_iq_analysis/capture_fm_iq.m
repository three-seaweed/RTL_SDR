%% capture_fm_iq.m —— RTL-SDR 实测采集脚本（新设备，ppm 未知，不做频偏预校正）
% 用 comm.SDRRTLReceiver 在 103.9 MHz 采集 FM 广播复基带 IQ，存 .mat 供 analyze_fm_iq.m 分析。
% 增益策略：手动增益（AGC 会带来幅度起伏且易顶满饱和），从 45 dB 起自动降档直到削顶率 < 0.5%。
% 设备台账（旧设备）见 repo docs/RTL-SDR设备参数与接收能力.md，新设备 ppm 以本次测量为准。

function [xL, fs_out, gain_used] = capture_fm_iq(fc, fs, gain_db, dur_s, out_mat)
    if nargin < 1 || isempty(fc),      fc      = 103.9e6; end  % 中心频率：FM 台 103.9 MHz
    if nargin < 2 || isempty(fs),      fs      = 300e3;   end  % 采样率：合法区间 (225k,300k]
    if nargin < 3 || isempty(gain_db), gain_db = 45;      end  % 起始手动增益 dB
    if nargin < 4 || isempty(dur_s),   dur_s   = 3;       end  % 采集时长（秒）
    if nargin < 5 || isempty(out_mat)
        out_mat = sprintf('fm_capture_%.1fMHz.mat', fc/1e6);
    end

    frameLen = 4096;
    gain_candidates = gain_db : -5 : max(gain_db - 25, 0);   % 45,40,35,... 自动降档
    xL = [];
    gain_used = gain_db;
    fs_out = fs;

    for g = gain_candidates
        fprintf('[采集] 打开 RTL-SDR：fc=%.1f MHz, fs=%.0f kHz, 手动增益=%g dB, 试采 %.1f s\n', ...
                fc/1e6, fs/1e3, g, min(dur_s, 1));
        % 注意：EnableTunerAGC 默认 true，开着时 TunerGain 无效（有警告）——必须显式关闭
        rx = comm.SDRRTLReceiver( ...
            'CenterFrequency',  fc, ...
            'SampleRate',       fs, ...
            'EnableTunerAGC',   false, ...
            'TunerGain',        g, ...
            'SamplesPerFrame',  frameLen, ...
            'OutputDataType',   'single');

        nFrames = ceil(min(dur_s, 1) * fs / frameLen);   % 先试采 1 s 检查削顶
        v = complex(zeros(nFrames * frameLen, 1, 'single'));
        ptr = 1;
        for k = 1:nFrames
            w = rx();
            v(ptr:ptr+numel(w)-1) = w;
            ptr = ptr + numel(w);
        end
        release(rx);
        v = v(1:ptr-1);
        vd = double(v);

        % 削顶检测：RTL 8-bit ADC 输出归一化到 [-1,1]，|I| 或 |Q| 顶到 0.98 即视为饱和
        clip_frac = mean(max(abs(real(vd)), abs(imag(vd))) > 0.98) * 100;
        pw = 10*log10(mean(abs(vd).^2) + eps);
        fprintf('[采集]   平均功率 %.2f dBFS, 削顶样本比例 %.3f%%\n', pw, clip_frac);

        if clip_frac < 0.5
            xL = v;
            gain_used = g;
            break;
        end
        fprintf('[采集]   削顶过多，增益降 5 dB 重试\n');
    end
    if isempty(xL)
        % 全部档位都削顶：取最低档最后一段数据（理论上不应走到这里）
        error('最低增益 %g dB 仍削顶 >0.5%%，请检查前端是否过载', gain_candidates(end));
    end

    % 用选定增益正式采集 dur_s 秒
    if dur_s > 1
        fprintf('[采集] 选定增益 %g dB，正式采集 %.1f s\n', gain_used, dur_s);
        rx = comm.SDRRTLReceiver( ...
            'CenterFrequency',  fc, ...
            'SampleRate',       fs, ...
            'EnableTunerAGC',   false, ...
            'TunerGain',        gain_used, ...
            'SamplesPerFrame',  frameLen, ...
            'OutputDataType',   'single');
        nFrames = ceil(dur_s * fs / frameLen);
        xL = complex(zeros(nFrames * frameLen, 1, 'single'));
        ptr = 1;
        for k = 1:nFrames
            w = rx();
            xL(ptr:ptr+numel(w)-1) = w;
            ptr = ptr + numel(w);
        end
        release(rx);
        xL = xL(1:ptr-1);
    end

    vd = double(xL);
    fprintf('[采集] 实际点数 N=%d, 时长 %.3f s, 平均功率 %.2f dBFS, 削顶 %.3f%%\n', ...
            numel(xL), numel(xL)/fs, 10*log10(mean(abs(vd).^2) + eps), ...
            mean(max(abs(real(vd)), abs(imag(vd))) > 0.98) * 100);
    m = mean(vd);
    fprintf('[采集] 均值(直流偏置) = %.4e + j*(%.4e)\n', real(m), imag(m));

    save(out_mat, 'xL', 'fs', 'fc', 'gain_db', '-v7');
    fprintf('[采集] 已保存：%s\n', out_mat);
end
