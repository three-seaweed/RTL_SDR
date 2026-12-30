# ===== QPSK 考核一键启动（PowerShell）=====
# 用法（在本文件夹打开 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1                        # 默认：实收基础版 316 MHz / 200 kBaud
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target adv            # 实收提高版 426 MHz / 300 kBaud
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target basic_offline  # 离线解调基础版录制（自动取最新）
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target adv_offline    # 离线解调提高版录制（自动取最新）
#   -Target capture / capture_adv  只采集 + 静态分析（不解调）
#   -Target simcheck               无硬件回归：合成 RRC-QPSK 过一遍接收链
#   -Target reg420 / reg500        上次考核录制回归
# MATLAB 路径等所有参数统一在 config.m 里修改（本脚本自动读取）。
# 注意：本文件须保持 UTF-8 BOM 保存，否则 Windows PowerShell 5.1 会按 ANSI 读中文导致解析错误。

param(
    [string]$Target = "basic"    # basic / adv / basic_offline / adv_offline / capture / capture_adv / simcheck / reg420 / reg500
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# ---- 从 config.m 提取参数（含 MATLAB 路径）----
function Get-CfgValue([string]$key) {
    $m = Select-String -Path "config.m" -Pattern ('CFG\.' + $key + '\s*=\s*''([^'']+)''')
    if (-not $m) { Write-Host "config.m 里找不到 CFG.$key"; exit 1 }
    return $m.Matches[0].Groups[1].Value
}

$MatlabPath = Get-CfgValue "MatlabPath"
if (-not (Test-Path $MatlabPath)) {
    Write-Host "MATLAB 路径无效：$MatlabPath"
    Write-Host "请打开 config.m 修改 CFG.MatlabPath 为本机 MATLAB 路径"
    exit 1
}

switch ($Target) {
    "basic"         { $Cmd = "run_basic_live";     $Log = "run_basic_live.log" }
    "adv"           { $Cmd = "run_adv_live";       $Log = "run_adv_live.log" }
    "basic_offline" { $Cmd = "run_basic_offline";  $Log = "run_basic_offline.log" }
    "adv_offline"   { $Cmd = "run_adv_offline";    $Log = "run_adv_offline.log" }
    "capture"       { $Cmd = "run_capture";        $Log = "run_capture.log" }
    "capture_adv"   { $Cmd = "addpath('code'); CFG = config(); capture_cuinan_60s(CFG.gainDb, CFG.ppm, CFG.fcAdv, CFG.FsAdv)"; $Log = "run_capture_adv.log" }
    "simcheck"      { $Cmd = "addpath('code'); out = sim_check; assert(out.ok, 'sim_check 未通过');"; $Log = "run_simcheck.log" }
    "reg420"        { $Cmd = "run_420_offline";    $Log = "run_420_offline.log" }
    "reg500"        { $Cmd = "run_500_offline";    $Log = "run_500_offline.log" }
    default         { Write-Host "未知 Target：$Target（可用 basic / adv / basic_offline / adv_offline / capture / capture_adv / simcheck / reg420 / reg500）"; exit 1 }
}

Write-Host "MATLAB：$MatlabPath"
Write-Host "任务 ：$Target（日志 → $Log）"
& $MatlabPath -wait -batch $Cmd -logfile $Log
Get-Content $Log -Encoding UTF8
