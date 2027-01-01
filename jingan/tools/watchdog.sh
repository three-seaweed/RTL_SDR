#!/usr/bin/env bash
# 看门狗: WSL cron 每 5 分钟调用
# 1) 调度器死了 → 拉起 (auto_record.sh 内部 flock 防重复)
# 2) RTL 不在 lsusb → usbipd.exe 自动 detach/attach 恢复
LOG=/tmp/watchdog.log
ts() { date '+%F %T'; }
echo "[$(ts)] 心跳" >>"$LOG"

# --- 1) 调度器存活 ---
if ! pgrep -f 'tools/auto_record.sh' >/dev/null; then
  # 调度器死了但锁被孤儿进程抱着 → 强制清锁 (2026-10-08 事故教训)
  if [ -e /tmp/auto_record.lock ]; then
    if fuser /tmp/auto_record.lock >/dev/null 2>&1; then
      echo "[$(ts)] !! 锁被孤儿进程持有, 强制释放" >>"$LOG"
      fuser -k /tmp/auto_record.lock >>"$LOG" 2>&1
      sleep 2
    fi
  fi
  echo "[$(ts)] !! 调度器不在, 重新拉起" >>"$LOG"
  nohup bash /home/shao/projects/SDR/jingan/tools/auto_record.sh >/dev/null 2>&1 &
fi

# --- 2) 设备存活 ---
if lsusb | grep -q '0bda:2832\|0bda:2838'; then
  exit 0
fi
echo "[$(ts)] !! RTL 不在 lsusb, 尝试 usbipd 恢复" >>"$LOG"
busid=$(timeout 15 usbipd.exe list 2>/dev/null | awk '/0bda:28(32|38)/{print $1; exit}')
if [ -z "$busid" ]; then
  echo "[$(ts)] usbipd list 中找不到 RTL, 需 Windows 侧人工检查/重插" >>"$LOG"
  exit 1
fi
echo "[$(ts)] busid=$busid, 先 detach" >>"$LOG"
timeout 15 usbipd.exe detach --busid "$busid" >>"$LOG" 2>&1
sleep 3
timeout 20 usbipd.exe attach --wsl --busid "$busid" >>"$LOG" 2>&1
sleep 8
if lsusb | grep -q '0bda:2832\|0bda:2838'; then
  echo "[$(ts)] usbipd 恢复成功" >>"$LOG"
else
  echo "[$(ts)] usbipd 恢复失败, 需人工 (Windows 重插 + usbipd attach)" >>"$LOG"
fi
