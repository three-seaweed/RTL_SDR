#!/usr/bin/env bash
# 一键解码一个过境的宽录目录: ./decode_pass.sh <capture_dir>
# 自动: ASRTU-1 SSDV (if12k→Demod_CQt) + JAMX01 SSTV (audio→python sstv) + 可选NOAA APT
set -uo pipefail
DIR=${1:?用法: decode_pass.sh <capture_dir>}
OUT="$DIR/decode"
mkdir -p "$OUT"
source ~/miniconda3/etc/profile.d/conda.sh && conda activate sdr
DEMOD=/home/shao/projects/SDR/jingan/build-linux/ASRTU1_Demod_CQt
export LD_LIBRARY_PATH="$HOME/.local/lib/x86_64-linux-gnu"

for bin in "$DIR"/*.bin; do
  base=$(basename "$bin" .bin)
  # JAMX01 SSTV: 官方日程明确下行 435.175MHz (中继下行, FM音频耦合)
  # 2026-10-08 仿真: ±8.5kHz 多普勒下 doppler-auto 提升解码质量 (色分离 1.90 vs 1.67)
  [ -e "$OUT/${base}_jamx175.wav" ] || python -I /home/shao/projects/SDR/jingan/tools/chan_extract.py "$bin" \
      --center 435700000 --target 435175000 --mode audio --doppler-auto --out "$OUT/${base}_jamx175.wav" --lpf-khz 40 || true
  # 435.075M 信标作后备 (早期资料称 SSTV 在此, 两路都留)
  [ -e "$OUT/${base}_jamx075.wav" ] || python -I /home/shao/projects/SDR/jingan/tools/chan_extract.py "$bin" \
      --center 435700000 --target 435075000 --mode audio --out "$OUT/${base}_jamx075.wav" --lpf-khz 40 || true
  [ -e "$OUT/${base}_asrtu.wav" ] || python -I /home/shao/projects/SDR/jingan/tools/chan_extract.py "$bin" \
      --center 435700000 --target 436210000 --mode if12k --out "$OUT/${base}_asrtu.wav" --lpf-khz 16 || true
done

# ASRTU-1 SSDV 解码 (每个 chunk 一次, 解码器界面会依次弹; 或串成大 wav 再一次)
cd "$OUT"
python - <<'EOF'
import wave, glob
out = wave.open('asrtu_all.wav', 'wb')
params = None
for f in sorted(glob.glob('*_asrtu.wav')):
    w = wave.open(f)
    if params is None:
        params = w.getparams(); out.setparams(params)
    out.writeframes(w.readframes(w.getnframes()))
out.close()
print('合并 asrtu_all.wav 完成')
EOF
"$DEMOD" --wav "$OUT/asrtu_all.wav" --real-if-12k &

# JAMX01 SSTV 解码: 优先 435.175M (官方), 失败再试 435.075M (后备)
# 2026-10-08 仿真结论: FM 鉴频噪声集中在音频带外, python-sstv 必须先 2.6kHz 低通
python - <<'EOF'
import wave, glob, sstv, numpy as np
from scipy.signal import butter, sosfiltfilt
def merge(pat, out):
    params = None
    with wave.open(out, 'wb') as o:
        for f in sorted(glob.glob(pat)):
            with wave.open(f) as w:
                if params is None:
                    params = w.getparams(); o.setparams(params)
                o.writeframes(w.readframes(w.getnframes()))
    return len(glob.glob(pat))
def lpf(src, dst, cut=2600):
    with wave.open(src) as w:
        p = w.getparams(); x = np.frombuffer(w.readframes(w.getnframes()), '<i2') / 32768.0
    y = sosfiltfilt(butter(6, cut, 'lp', fs=48000, output='sos'), x)
    y = y / (np.abs(y).max() + 1e-9) * 0.9
    with wave.open(dst, 'wb') as o:
        o.setparams(p); o.writeframes((y * 32767).astype('<i2').tobytes())
def decode_and_save(path, tag):
    res = []
    for f in (path, path.replace('.wav', '_lpf.wav')):
        try:
            res = sstv.decode_from_wav(f)
        except Exception as e:
            print(tag, f, '异常:', e); res = []
        if res:
            for i, im in enumerate(res):
                np.asarray(im).tofile(f'{tag}_{i}.npy') if isinstance(im, np.ndarray) else im.save(f'{tag}_{i}.png')
                print(f'SSTV 图像 {tag}_{i} 已保存 (源 {f})')
            break
    return res
n = merge('*_jamx175.wav', 'jamx_all.wav')
lpf('jamx_all.wav', 'jamx_all_lpf.wav')
print(f'合并 jamx_all.wav ({n} 段, 435.175M) + 低通版')
if not decode_and_save('jamx_all.wav', 'jamx_sstv'):
    print('435.175M 无图像 → 尝试 435.075M 后备')
    merge('*_jamx075.wav', 'jamx_all075.wav')
    lpf('jamx_all075.wav', 'jamx_all075_lpf.wav')
    decode_and_save('jamx_all075.wav', 'jamx075_sstv')
EOF
wait
echo "全部完成: $OUT"
