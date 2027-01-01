#!/usr/bin/env bash
# 自动录制调度器 v3.1: 对齐主办方官方日程
#  - flock 防重复实例 (看门狗可安全反复拉起)
#  - 每场开录时自动写 META.md (数据分类标注)
#  - jamx01_op 延长到 900s: 覆盖 81°过天顶全程, 抓 435.075M 信标
set -u
exec 9>/tmp/auto_record.lock
flock -n 9 || { echo "已有调度器实例在跑, 本次退出"; exit 0; }

EVENTS=(
  "2026-10-08 21:47:30 1560 435700000 asrtu1_e1"
  "2026-10-08 22:10:00  900 435700000 jamx01_op"
  "2026-10-08 23:22:00  900 435700000 asrtu1_e2"
  "2026-10-09 09:45:00  990 435700000 jamx01_m1"
  "2026-10-09 11:19:00  990 435700000 jamx01_m2"
  "2026-10-09 21:16:30  540 435700000 asrtu1_w1"
  "2026-10-09 22:03:30  570 435700000 jamx01_eve"
  "2026-10-10 09:36:00  990 435700000 jamx01_d2m1"
  "2026-10-10 11:13:00  990 435700000 jamx01_d2m2"
  "2026-10-10 20:44:00  420 435700000 asrtu1_d2e"
  "2026-10-10 21:56:00  480 435700000 jamx01_d2e"
)
BASE=~/captures
LOG=/tmp/auto_record.log
exec >>"$LOG" 2>&1
echo "=== 调度器v3.1启动 $(date '+%F %T') PID $$ ==="

meta_for() {  # $1=事件名 → 输出 META 内容
case "$1" in
  asrtu1_e1) echo "卫星: ASRTU-1 (NORAD 61781) | 官方场次#18 SSDV | 信道: 436.210M 9k6 BPSK | 官方窗口 21:48+23min | 本站预报过境见 tle/";;
  jamx01_op) echo "卫星: JAMX01 静安梦想星 | 官方今晚无发信, 机会采样信标 | 信道: 435.075M 信标/435.175M 中继下行/435.5M 遥测 | 本站过境 22:14-22:20 (81°过天顶)";;
  asrtu1_e2) echo "卫星: ASRTU-1 (NORAD 61781) | 官方场次#19 SSDV | 信道: 436.210M 9k6 BPSK | 官方窗口 23:23+13min | 本站预报低仰角";;
  jamx01_m1) echo "卫星: JAMX01 静安梦想星 | 官方 SSTV 场次 | 信道: 435.175M FM音频耦合 (SSTV, 主) / 435.075M (后备) | 官方窗口 09:46+15min 过境中国";;
  jamx01_m2) echo "卫星: JAMX01 静安梦想星 | 官方 SSTV 场次 | 信道: 435.175M FM音频耦合 (SSTV, 主) / 435.075M (后备) | 官方窗口 11:20+15min 过境中国";;
  asrtu1_w1) echo "卫星: ASRTU-1 | 机会采样 (官方10-09 ASRTU 待定) | 信道: 436.210M 9k6 BPSK | 本站过境 21:18-21:23 (68.4°) — 全活动期最高仰角场次";;
  jamx01_eve) echo "卫星: JAMX01 静安梦想星 | 机会采样 (官方今晚未排 JAMX01) | 信道: 435.075M/435.175M/435.5M | 本站过境 22:05-22:11 (63.4°)";;
  jamx01_d2m1) echo "卫星: JAMX01 静安梦想星 | 官方 SSTV 场次 (10-10) | 信道: 435.175M (主) / 435.075M (后备) | 官方窗口 09:38+15min (本站仰角低, 参考10-09同窗口~9°)";;
  jamx01_d2m2) echo "卫星: JAMX01 静安梦想星 | 官方 SSTV 场次 (10-10) | 信道: 435.175M (主) / 435.075M (后备) | 官方窗口 11:12+15min | 本站过境 11:15-11:20 (70.4°) — 最后的高仰角官方场";;
  asrtu1_d2e) echo "卫星: ASRTU-1 | 机会采样 (活动最后日) | 信道: 436.210M | 本站过境 20:45-20:49 (23.8°)";;
  jamx01_d2e) echo "卫星: JAMX01 静安梦想星 | 机会采样 (活动最后日) | 信道: 435.075M/435.175M | 本站过境 21:57-22:02 (49.7°)";;
  *) echo "未标注事件 $1";;
esac
}

for ev in "${EVENTS[@]}"; do
  read -r day start dur freq name <<<"$ev"
  dir="$BASE/$name"; mkdir -p "$dir"
  now=$(date +%s)
  tgt=$(date -d "$day $start" +%s)
  if [ "$tgt" -le "$((now - 30))" ]; then
    echo "[$name] 开始时间 $day $start 已过, 跳过"
    continue
  fi
  wait_s=$((tgt - now))
  echo "[$name] 等待 ${wait_s}s 后开录: $day $start, ${dur}s, ${freq}Hz"
  sleep "$wait_s"
  echo "[$name] === 开录 $(date '+%F %T') ==="
  cd "$dir" || continue
  {
    echo "# $name"
    echo "录制: $day $start +${dur}s (本地) | 中心 ${freq}Hz 2.4Msps complex uint8, 42.1dB增益, 30s/144MB分块"
    echo "设备: RTL-SDR R820T2 (SN 7777...05700) + 拉杆天线垂直极化, 玻璃窗后(2026-10-08 20:51定, 勿回铁纱窗) | 站址: 北邮 39.9636N 116.3571E"
    meta_for "$name"
    echo "状态: 待分析"
  } > META.md
  timeout "$dur" rtl_sdr -f "$freq" -s 2400000 -g 42 - 2>/dev/null \
    | split -b 144000000 -d -a 3 - rec_ --additional-suffix=.bin
  echo "[$name] === 结束 $(date '+%F %T'), 文件: $(ls rec_*.bin 2>/dev/null | wc -l) 个 ==="
done
echo "=== 全部事件完成 $(date '+%F %T') ==="
