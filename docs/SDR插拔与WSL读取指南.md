# SDR 棒子插拔与 WSL 读取指南

> 适用环境: Windows + WSL2 (Ubuntu 24.04), 棒子 RTL2832U (PID 会在
> 0bda:2838 / 0bda:2832 之间漂移), usbipd-win 透传, 自动重连 daemon 已配置。
> 环境配置细节见 [环境配置-新机复刻指南.txt](环境配置-新机复刻指南.txt)

---

## 一、插上棒子后发生了什么 (全自动, 不用敲命令)

```
插上 USB
   │
   ▼
Windows 识别设备, usbipd list 里出现 0bda:28xx (bind 已做过, 状态 Shared)
   │
   ▼
WSL 里的监控 daemon (/usr/local/bin/sdr-attach.sh --daemon)
每 10 秒扫一次, 发现棒子不在 WSL 里
   │
   ▼
daemon 自动执行 usbipd attach --wsl --busid <busid>
(busid 按 VID:PID 动态查找, 换 USB 口也不用改任何东西)
   │
   ▼
WSL 的 lsusb 能看到 Realtek, /var/log/sdr-attach.log 记录 "attach 成功"
```

从插上到 WSL 可用，**最多等 10 秒 + 几秒 attach 时间**。

---

## 二、怎么确保 WSL 端代码能读到 (四层检查, 从外到内)

按顺序查，哪一层断了就在哪一层处理：

### 第 1 层: Windows 侧看得见吗

```powershell
# 在 WSL 里就能执行 (经 interop 调 Windows)
"/mnt/c/Program Files/usbipd-win/usbipd.exe" list
```

✅ 正常: `0bda:2838` 或 `0bda:2832` 的行存在，STATE 是 `Shared` 或 `Attached`
❌ 整个设备不在列表 → 棒子没插好/没被 Windows 识别，重插一次

### 第 2 层: WSL 侧枚举到了吗

```bash
lsusb | grep -i realtek
# 应看到: Bus 00x Device 00x: ID 0bda:2838 (或 2832) Realtek ...
```

❌ 第 1 层有、这层没有 → 还没透传进来:

```bash
sudo /usr/local/bin/sdr-attach.sh   # 手动立即 attach
tail -5 /var/log/sdr-attach.log     # 看发生了什么
```

### 第 3 层: 驱动库打得开吗

```bash
rtl_test -t
# 应打印: Found 1 device(s): ... RTL2838UHIDIR (或 Generic RTL2832U)
#         Found Rafael Micro R820T/2 tuner
# "lost at least XX ms" 大量出现属正常, 那是在测 USB 丢样
```

❌ 报 `No supported devices found` → 回第 2 层
❌ 报 `undefined symbol` → librtlsdr 库被换过，
   `ldconfig -p | grep rtlsdr` 必须命中 `/usr/local`

### 第 4 层: Python 能实际读到数据吗 (最终标准)

```bash
conda activate sdr
python -c "
from rtlsdr import RtlSdr
s = RtlSdr()
s.sample_rate = 2.4e6; s.center_freq = 98e6; s.gain = 20
n = len(s.read_samples(256*1024))
print(f'读到 {n} 个样点')
s.close()"
```

✅ 打印 `读到 262144 个样点` → 全链路通，可以写代码了

**一条命令跑完 2~4 层检查:**

```bash
lsusb | grep -i realtek && rtl_test -t 2>&1 | grep -E "Found|tuner" && \
python -c "from rtlsdr import RtlSdr; s=RtlSdr(); \
print('Python 读取 OK, 样点数:', len(s.read_samples(4096))); s.close()"
```

---

## 三、重新插之后会怎么样 (时间线)

### 拔出的瞬间

| 层面 | 现象 |
|---|---|
| WSL 设备树 | 棒子从 `/sys` 消失 |
| 正在跑的软件 | SDR++ 停止刷新报错 / `rtl_test` 卡死或退出 / python 报 `USB error` 或**卡在读样本上不动** |
| Windows | usbipd 里设备消失，几秒后 Windows 重新枚举 |

### 插回去之后 (不用做任何事)

1. Windows 重新枚举棒子——**注意 PID 可能变**（2838 ↔ 2832，
   同一根棒子会换身份，这是正常的，脚本两个都认）
2. daemon 在下一个 10 秒周期发现设备不在 WSL，自动 attach
3. `lsusb` 重新可见，日志追加一条 `attach 成功`

### ⚠️ 唯一不会自愈的: 应用层

重连恢复的只是**设备**，不是**程序**。拔插后：

- SDR++ → 关掉重开
- rtl_test / rtl_fm → Ctrl+C 后重跑
- python 脚本 → 重跑（如果 python 卡死不退出:
  `Ctrl+C` 无效就 `kill -9`，因为读样本的 C 层调用不响应信号）

### 想立即重连不想等 10 秒

```bash
sudo /usr/local/bin/sdr-attach.sh
```

---

## 四、故障速查表

| 现象 | 原因 | 处理 |
|---|---|---|
| `lsusb` 没有棒子，日志说"未找到 0bda:28xx" | 棒子没插好，Windows 没识别 | 重插，等 10 秒看日志 |
| usbipd list 状态是 `Not shared` | bind 丢了 (Windows 大更新后偶发) | 管理员 PowerShell: `usbipd bind --busid <busid>` |
| 日志刷"attach 失败" | usbipd 服务或 interop 异常 | Windows: `wsl --shutdown` 重开 WSL |
| python import 报 undefined symbol | librtlsdr 被 apt 版顶掉 | `ldconfig -p \| grep rtlsdr` 核对 /usr/local |
| 读样本全是 0 / 数值静止 | 被 DVB 驱动抢了 | 确认 `/etc/modprobe.d/blacklist-rtl2832.conf` 在，重开 WSL |
| 频谱正常但狂丢样 | 采样率超 2.4 MS/s 或 Windows 侧也开了 SDR 软件 | 降采样率；关掉 Windows 侧软件 |
| 读样本的 python 卡死 | 拔插时 C 层 read 调用挂起 | `kill -9` 后重跑 |
| `RtlSdr()` 报 `LIBUSB_ERROR_BUSY (-6)` | 设备被别的句柄占着: Jupyter kernel 里旧对象没关 / 别的终端跑着 rtl_test 等 | notebook: 先 `sdr.close()` 再重开, 或 Restart Kernel; 排查: `fuser -v /dev/bus/usb/001/003` 看占用 PID |

---

## 五、给日常代码加"设备掉线保护" (可选进阶)

写采集脚本时包一层，掉线自动重试:

```python
import time
from rtlsdr import RtlSdr

def open_sdr(retries=30, wait=5):
    for i in range(retries):
        try:
            s = RtlSdr()
            s.sample_rate = 2.4e6
            s.center_freq = 98e6
            return s
        except Exception as e:
            print(f'设备没就绪 ({e}), {wait}s 后重试 {i+1}/{retries}')
            time.sleep(wait)
    raise RuntimeError('设备始终打不开, 检查 lsusb')

sdr = open_sdr()          # 插上棒子后跑脚本也不怕 daemon 还没接完
samples = sdr.read_samples(256*1024)
sdr.close()
```

原理: daemon 负责把设备接回 WSL（系统层），这个重试循环负责等它
（应用层），两层各管各的。

---

## 六、设备独占规则 (为什么 RtlSdr() 第二遍报错)

棒子**同时只能被一个句柄打开**，第二遍 `RtlSdr()` 会报:

```
rtlsdr.rtlsdr.LibUSBError: <LIBUSB_ERROR_BUSY (-6): Resource busy>
```

占着句柄的常见情况:

1. **Jupyter/notebook**: 上次 `RtlSdr()` 的对象在 kernel 里一直活着
   → 固定用这个模式重建:
   ```python
   try:
       sdr.close()          # 旧对象还活着就关掉
   except NameError:
       pass                 # 第一次运行还没有 sdr
   sdr = RtlSdr()
   ```
   或者干脆 Restart Kernel (kernel 一死句柄自动释放)
2. **别的终端开着 rtl_test / rtl_fm / SDR++ / 采集脚本没退**
   → `ps aux | grep -E "rtl_|sdrpp"` 找到后关掉
3. 不知道谁占的:
   ```bash
   fuser -v /dev/bus/usb/001/003   # 打印占用进程 PID
   ```

写采集代码的良好习惯——异常也要放掉设备，否则句柄泄漏后
自己也开不了第二次:

```python
sdr = RtlSdr()
try:
    samples = sdr.read_samples(256*1024)
finally:
    sdr.close()   # 不管报不报错都释放设备
```

