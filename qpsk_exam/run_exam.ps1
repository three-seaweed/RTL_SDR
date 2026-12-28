# ===== QPSK 考核一键启动（PowerShell）=====
# 用法（在本文件夹打开 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1              # 默认解调 420 普通信号
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target 500  # 解调 500 提升信号
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target live420   # 实时采集 420
# MATLAB 路径等所有参数统一在 config.m 里修改（本脚本自动读取）。

param(
    [string]$Target = "420"    # 420 / 500 / live420 / live500 / capture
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
    "420"     { $Cmd = "addpath('code'); CFG = config(); R = exam_offline(CFG.Mat420, CFG.SecLimit, CFG.MsgHead)";  $Log = "run_420_offline.log" }
    "500"     { $Cmd = "addpath('code'); CFG = config(); R = exam_offline(CFG.Mat500, CFG.SecLimit, CFG.MsgHead)";  $Log = "run_500_offline.log" }
    "live420" { $Cmd = "addpath('code'); CFG = config(); R = exam_live(CFG.fc420, CFG.gainDb, CFG.ppm, CFG.durS, CFG.MsgHead, CFG.Fs420)"; $Log = "run_420_live.log" }
    "live500" { $Cmd = "addpath('code'); CFG = config(); R = exam_live(CFG.fc500, CFG.gainDb, CFG.ppm, CFG.durS, CFG.MsgHead, CFG.Fs500)"; $Log = "run_500_live.log" }
    "capture" { $Cmd = "addpath('code'); CFG = config(); capture_cuinan_60s(CFG.gainDb, CFG.ppm, CFG.fc420, CFG.Fs420)"; $Log = "run_capture.log" }
    default   { Write-Host "未知 Target：$Target（可用 420 / 500 / live420 / live500 / capture）"; exit 1 }
}

Write-Host "MATLAB：$MatlabPath"
Write-Host "任务 ：$Target（日志 → $Log）"
& $MatlabPath -wait -batch $Cmd -logfile $Log
Get-Content $Log -Encoding UTF8
