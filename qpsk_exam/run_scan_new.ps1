# ===== 新考核信号扫描一键启动（310-320 找基础版 + 426 复核提高版）=====
# 用法（在本文件夹打开 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File run_scan_new.ps1
# 结果：logs\run_scan_new.log + logs\scan_new_band_<时间戳>.txt
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Get-CfgValue([string]$key) {
    $m = Select-String -Path "config.m" -Pattern ('CFG\.' + $key + '\s*=\s*''([^'']+)''')
    if (-not $m) { Write-Host "config.m 里找不到 CFG.$key"; exit 1 }
    return $m.Matches[0].Groups[1].Value
}

$MatlabPath = Get-CfgValue "MatlabPath"
if (-not (Test-Path $MatlabPath)) { Write-Host "MATLAB 路径无效：$MatlabPath"; exit 1 }

Write-Host "MATLAB：$MatlabPath"
Write-Host "任务 ：scan_new_band（310-320 扫描 + 426 复核）"
& $MatlabPath -wait -batch "addpath('code'); scan_new_band" -logfile "logs\run_scan_new.log"
Get-Content "logs\run_scan_new.log" -Encoding UTF8
exit $LASTEXITCODE
