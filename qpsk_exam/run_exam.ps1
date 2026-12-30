# ===== QPSK 考核一键启动（PowerShell）=====
# 顶层接口是 qpsk_exam.m；本脚本只负责拼 MATLAB 命令并启动。所有模式都要显式给频点——
# 频点不写死在代码里。用法（在本文件夹打开 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target live -Fc 316e6
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target live -Fc 426e6 -Fs 2.4e6 -Msg '口令'
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target offline -Mat latest -Sec 12
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target offline -Mat data\exam_live_316MHz_g20_20261230_090000.mat
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target capture -Fc 316e6 -Dur 30   # 只采集+静态分析
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target plots -Mat latest -Which eye,ber
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target scan -F1 310e6 -F2 320e6 -Extra 426e6
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target simcheck                    # 无硬件自检
#   powershell -ExecutionPolicy Bypass -File run_exam.ps1 -Target reg420                      # 上一场录制回归
# 可选参数：-Gain 20 -Ppm 34 -Dur 60 -Sec 12 -Msg 'xxx' -Out 目录名 -Beta 0.5
# MATLAB 路径等本机参数在 config.m 里改（本脚本自动读取）。
# 注意：本文件须保持 UTF-8 BOM 保存，否则 Windows PowerShell 5.1 会按 ANSI 读中文导致解析错误。

param(
    [string]$Target = "live",
    [double]$Fc = 0,
    [double]$Fs = 0,
    [double]$F1 = 0,
    [double]$F2 = 0,
    [double]$Extra = 0,
    [int]$Gain = 0,
    [int]$Ppm = 0,
    [double]$Dur = 0,
    [double]$Sec = -1,
    [string]$Msg = "",
    [string]$Mat = "",
    [string]$Out = "",
    [double]$Beta = 0,
    [string]$Which = ""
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

# ---- 拼名称-值参数段（只拼用户显式给出的）----
function OptNV([string]$k, $v) { return ", '$k', $v" }
$opts = ""
if ($Gain -gt 0)   { $opts += OptNV "gain" $Gain }
if ($Ppm -gt 0)    { $opts += OptNV "ppm" $Ppm }
if ($Dur -gt 0)    { $opts += OptNV "dur" $Dur }
if ($Fs -gt 0)     { $opts += OptNV "fs" $Fs }
if ($Sec -ge 0)    { if ($Sec -eq 0) { $opts += OptNV "sec" "[]" } else { $opts += OptNV "sec" $Sec } }
if ($Beta -gt 0)   { $opts += OptNV "beta" $Beta }
if ($Out -ne "")   { $opts += OptNV "out" ("'" + $Out + "'") }
if ($Msg -ne "")   { $m2 = $Msg -replace "'", "''"; $opts += OptNV "msg" ("'" + $m2 + "'") }
if ($Which -ne "") { $wl = ($Which -split "," | ForEach-Object { "'" + $_.Trim() + "'" }) -join ","; $opts += ", 'which', {" + $wl + "}" }

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"

switch ($Target) {
    "live" {
        if ($Fc -le 0) { Write-Host "实收需要频点：-Fc 316e6（频点是参数，不写死在代码里）"; exit 1 }
        $Cmd = "R = qpsk_exam('live', $Fc$opts);"
        $Log = "run_live_$stamp.log"
    }
    "offline" {
        if ($Mat -eq "") { Write-Host "离线解调需要录制：-Mat latest 或 -Mat data\xxx.mat"; exit 1 }
        if ($Mat -eq "latest") { $mExp = "'latest'" } else { $mExp = "'" + $Mat + "'" }
        $Cmd = "R = qpsk_exam('offline', $mExp$opts);"
        $Log = "run_offline_$stamp.log"
    }
    "capture" {
        if ($Fc -le 0) { Write-Host "采集需要频点：-Fc 316e6"; exit 1 }
        $Cmd = "out = qpsk_exam('capture', $Fc$opts);"
        $Log = "run_capture_$stamp.log"
    }
    "plots" {
        if ($Mat -eq "") { Write-Host "出图需要录制：-Mat latest 或 -Mat data\xxx.mat"; exit 1 }
        if ($Mat -eq "latest") { $mExp = "'latest'" } else { $mExp = "'" + $Mat + "'" }
        $Cmd = "R = qpsk_exam('plots', $mExp$opts);"
        $Log = "run_plots_$stamp.log"
    }
    "scan" {
        if ($F1 -le 0 -or $F2 -le 0) { Write-Host "扫描需要频段：-F1 310e6 -F2 320e6（可加 -Extra 426e6）"; exit 1 }
        $scanOpts = ""
        if ($Extra -gt 0) { $scanOpts += OptNV "extra" $Extra }
        $Cmd = "out = qpsk_exam('scan', $F1, $F2$scanOpts$opts);"
        $Log = "run_scan_$stamp.log"
    }
    "simcheck" {
        $Cmd = "out = qpsk_exam('simcheck'); assert(out.ok, 'sim_check 未通过');"
        $Log = "run_simcheck.log"
    }
    "reg420" {
        $mat = Get-CfgValue "MatReg420"
        $Cmd = "R = qpsk_exam('offline', '$mat'$opts);"
        $Log = "run_reg420_$stamp.log"
    }
    "reg500" {
        $mat = Get-CfgValue "MatReg500"
        $Cmd = "R = qpsk_exam('offline', '$mat'$opts);"
        $Log = "run_reg500_$stamp.log"
    }
    default {
        Write-Host "未知 Target：$Target（可用 live / offline / capture / plots / scan / simcheck / reg420 / reg500）"
        exit 1
    }
}

Write-Host "MATLAB：$MatlabPath"
Write-Host "命令 ：$Cmd"
Write-Host "日志 ：$Log"
& $MatlabPath -wait -batch $Cmd -logfile $Log
Get-Content $Log -Encoding UTF8
