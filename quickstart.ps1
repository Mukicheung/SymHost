Param(
    [string]$Choice = ""
)
$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "=========================================================="
Write-Host "  SymHost · 个人 AI 系统一键体验与快速启动向导 (Windows)"
Write-Host "=========================================================="

$PythonCmd = $null
foreach ($cand in @("python", "py", "python3")) {
    $cmd = Get-Command $cand -ErrorAction SilentlyContinue
    if ($cmd) {
        try {
            & $cmd.Source -c "import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)" 2>$null
            if ($LASTEXITCODE -eq 0) {
                $PythonCmd = $cmd.Source
                break
            }
        } catch {}
    }
}

$NodeCmd = $null
$n = Get-Command "node" -ErrorAction SilentlyContinue
if ($n) { $NodeCmd = $n.Source }

Write-Host ""
Write-Host "环境检测："
Write-Host ("  - Python : " + $(if ($PythonCmd) { $PythonCmd } else { "未检测到 Python 3.9+ (可从 python.org 安装)" }))
Write-Host ("  - Node.js: " + $(if ($NodeCmd) { $NodeCmd } else { "未检测到 Node.js 18+ (可从 nodejs.org 安装)" }))
Write-Host ""
Write-Host "请选择要立即体验或启动的模块："
Write-Host "  [1] Token 账单与算力曲线看板 (零依赖 · 空机自动支持示例演示)"
Write-Host "  [2] 留白记忆检索库 chat-recall (零依赖 · 一键建立本地索引并挂载 Agent 记忆技能)"
Write-Host "  [3] 我们的 AGY 三栏网页工作台 (:8889 · 支持三套主题与手机全屏 PWA)"
Write-Host "  [4] AI 小镇桌面日光总控台 (:8880)"
Write-Host "  [5] 终端打印本机全平台 AI Token 累计账单摘要"
Write-Host "  [0] 退出"
Write-Host ""

if ([string]::IsNullOrWhiteSpace($Choice)) {
    $Choice = Read-Host "请输入数字 [1-5, 默认 1]"
    if ([string]::IsNullOrWhiteSpace($Choice)) { $Choice = "1" }
}

switch ($Choice) {
    "1" {
        if (-not $PythonCmd) { throw "需要安装 Python 3.9+" }
        $Port = if ($env:TOKEN_LEDGER_PORT) { $env:TOKEN_LEDGER_PORT } else { "8795" }
        Write-Host "正在启动 AI Token 账单看板 -> http://127.0.0.1:$Port (按 Ctrl+C 停止)"
        Start-Process "http://127.0.0.1:$Port" | Out-Null
        & $PythonCmd (Join-Path $RootDir "ai-token-ledger\token_ledger.py") web --port $Port
    }
    "2" {
        if (-not $PythonCmd) { throw "需要安装 Python 3.9+" }
        $InstallPs1 = Join-Path $RootDir "palimpsest\chat-recall\install.ps1"
        if (Test-Path $InstallPs1) {
            & powershell -ExecutionPolicy Bypass -File $InstallPs1 -InstallSkill -EnableProactive
        }
        & $PythonCmd (Join-Path $RootDir "palimpsest\chat-recall\recall.py") sync
        & $PythonCmd (Join-Path $RootDir "palimpsest\chat-recall\recall.py") stats
    }
    "3" {
        if (-not $NodeCmd) { throw "需要安装 Node.js 18+" }
        Push-Location (Join-Path $RootDir "agy-suite\agy-web")
        try {
            if (Test-Path ".\ops.mjs") {
                if (-not (Test-Path ".\.env")) { & $NodeCmd ".\ops.mjs" init }
            }
            $Port = if ($env:AGY_PORT) { $env:AGY_PORT } else { "8889" }
            Write-Host "正在启动我们的 AGY 三栏网页工作台 -> http://127.0.0.1:$Port (按 Ctrl+C 停止)"
            Start-Process "http://127.0.0.1:$Port" | Out-Null
            & $NodeCmd ".\server.js"
        } finally {
            Pop-Location
        }
    }
    "4" {
        if (-not $PythonCmd) { throw "需要安装 Python 3.9+" }
        Write-Host "正在启动 AI 小镇桌面日光总控台 -> http://127.0.0.1:8880 (按 Ctrl+C 停止)"
        Start-Process "http://127.0.0.1:8880" | Out-Null
        & $PythonCmd (Join-Path $RootDir "ai-town\web-console\server.py") 8880
    }
    "5" {
        if (-not $PythonCmd) { throw "需要安装 Python 3.9+" }
        & $PythonCmd (Join-Path $RootDir "ai-token-ledger\token_ledger.py") summary --period all
    }
    "0" { exit 0 }
    default { throw "无效选项: $Choice" }
}
