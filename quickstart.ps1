Param(
    [string]$Choice = "",
    [string]$Lang = ""
)
$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if ($Choice -eq "--lang" -and $Lang) {
    $Choice = ""
} elseif ($Choice -like "--lang=*") {
    $Lang = $Choice.Substring(7)
    $Choice = ""
}

$UiLang = "en"
$RawLocale = if ($Lang) { $Lang } elseif ($env:SYMHOST_LANG) { $env:SYMHOST_LANG } elseif ($env:LANG) { $env:LANG } else { (Get-UICulture).Name }
if ($RawLocale -and $RawLocale.ToLower().StartsWith("zh")) {
    $UiLang = "zh"
}
$IsZh = ($UiLang -eq "zh")

Write-Host "=========================================================="
if ($IsZh) {
    Write-Host "  SymHost · 全终端个人 AI 算力系统启动向导 (Windows)"
} else {
    Write-Host "  SymHost · Personal AI Compute System Quickstart (Windows)"
}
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
if ($IsZh) {
    Write-Host "环境检测："
    Write-Host ("  - Python : " + $(if ($PythonCmd) { $PythonCmd } else { "未检测到 Python 3.9+ (可从 python.org 安装)" }))
    Write-Host ("  - Node.js: " + $(if ($NodeCmd) { $NodeCmd } else { "未检测到 Node.js 18+ (可从 nodejs.org 安装)" }))
    Write-Host ""
    Write-Host "请选择要启动的模块："
    Write-Host "  [1] SymHost Cockpit 桌面多机总控台 + 同步网关 (:8880 + :8886 本机免密直进)"
    Write-Host "  [2] AGY Web 三栏并发工作台 (:8889 · 桌面/移动全屏 PWA 与三套主题)"
    Write-Host "  [3] chat-recall 本地跨工具毫秒记忆库 (零依赖 SQLite FTS5 会话同步与检索)"
    Write-Host "  [4] 本地算力用量统计看板 (:8795 · 空机自动启用示例数据)"
    Write-Host "  [0] 退出"
} else {
    Write-Host "Environment Check:"
    Write-Host ("  - Python : " + $(if ($PythonCmd) { $PythonCmd } else { "Python 3.9+ not found (install from python.org)" }))
    Write-Host ("  - Node.js: " + $(if ($NodeCmd) { $NodeCmd } else { "Node.js 18+ not found (install from nodejs.org)" }))
    Write-Host ""
    Write-Host "Select a module to launch:"
    Write-Host "  [1] SymHost Cockpit Fleet Console + Sync Gateway (:8880 + :8886 · Passwordless on localhost)"
    Write-Host "  [2] AGY Web 3-Pane Concurrent Workbench (:8889 · Desktop/Mobile PWA & 3 Themes)"
    Write-Host "  [3] chat-recall Local Cross-Agent Memory (Zero-dep SQLite FTS5 sync & search)"
    Write-Host "  [4] Local Compute Throughput Ledger (:8795 · Auto-loads demo data on clean machines)"
    Write-Host "  [0] Exit"
}
Write-Host ""

if ([string]::IsNullOrWhiteSpace($Choice)) {
    $PromptText = if ($IsZh) { "请输入数字 [1-4, 默认 1]" } else { "Enter choice [1-4, default 1]" }
    $Choice = Read-Host $PromptText
    if ([string]::IsNullOrWhiteSpace($Choice)) { $Choice = "1" }
}

function Test-HasLocalTokens {
    param([string]$Py)
    try {
        $LedgerPy = Join-Path $RootDir "ai-token-ledger\token_ledger.py"
        $JsonOut = & $Py $LedgerPy json --period all 2>$null
        if (-not $JsonOut) { return $false }
        $Parsed = ($JsonOut -join "`n") | ConvertFrom-Json
        $Tot = 0
        if ($null -ne $Parsed.total_tokens) { $Tot = [int64]$Parsed.total_tokens }
        elseif ($null -ne $Parsed.totals -and $null -ne $Parsed.totals.total_tokens) { $Tot = [int64]$Parsed.totals.total_tokens }
        return ($Tot -gt 0)
    } catch {
        return $false
    }
}

switch ($Choice) {
    "1" {
        if (-not $PythonCmd) { throw $(if ($IsZh) { "需要安装 Python 3.9+" } else { "Python 3.9+ is required." }) }
        if (-not $NodeCmd) { throw $(if ($IsZh) { "需要安装 Node.js 20+" } else { "Node.js 20+ is required." }) }
        $TownPort = if ($env:TOWN_PORT) { $env:TOWN_PORT } else { "8880" }
        $GatePort = if ($env:PORT) { $env:PORT } else { "8886" }
        if ($IsZh) {
            Write-Host "正在启动 SymHost Cockpit 桌面总控台 (:$TownPort) 与同步网关 (:$GatePort) (按 Ctrl+C 停止)..."
            Write-Host "  - 同步网关: http://127.0.0.1:$GatePort"
            Write-Host "  - 桌面总控: http://127.0.0.1:$TownPort"
        } else {
            Write-Host "Starting SymHost Cockpit Console (:$TownPort) & Sync Gateway (:$GatePort) (Press Ctrl+C to stop)..."
            Write-Host "  - Sync Gateway : http://127.0.0.1:$GatePort"
            Write-Host "  - Fleet Console: http://127.0.0.1:$TownPort"
        }
        $ConsoleScript = Join-Path $RootDir "ai-town\web-console\server.py"
        $ConsoleProc = Start-Process -FilePath $PythonCmd -ArgumentList @($ConsoleScript, $TownPort) -WorkingDirectory (Join-Path $RootDir "ai-town\web-console") -NoNewWindow -PassThru
        Push-Location (Join-Path $RootDir "ai-town\gateway")
        try {
            if ($env:SYMHOST_NO_OPEN -ne "1") { Start-Process "http://127.0.0.1:$GatePort" | Out-Null }
            & $NodeCmd ".\gate.mjs"
        } finally {
            Pop-Location
            if ($ConsoleProc -and -not $ConsoleProc.HasExited) {
                Stop-Process -Id $ConsoleProc.Id -Force -ErrorAction SilentlyContinue
            }
        }
    }
    "2" {
        if (-not $NodeCmd) { throw $(if ($IsZh) { "需要安装 Node.js 18+" } else { "Node.js 18+ is required." }) }
        Push-Location (Join-Path $RootDir "agy-suite\agy-web")
        try {
            if (Test-Path ".\ops.mjs") {
                if (-not (Test-Path ".\.env")) { & $NodeCmd ".\ops.mjs" setup --non-interactive }
            }
            $Port = if ($env:AGY_PORT) { $env:AGY_PORT } else { "8889" }
            if ($IsZh) { Write-Host "正在启动 AGY Web 三栏并发工作台 -> http://127.0.0.1:$Port (按 Ctrl+C 停止)" }
            else { Write-Host "Starting AGY Web 3-Pane Workbench -> http://127.0.0.1:$Port (Press Ctrl+C to stop)" }
            if ($env:SYMHOST_NO_OPEN -ne "1") { Start-Process "http://127.0.0.1:$Port" | Out-Null }
            & $NodeCmd ".\server.js"
        } finally {
            Pop-Location
        }
    }
    "3" {
        if (-not $PythonCmd) { throw $(if ($IsZh) { "需要安装 Python 3.9+" } else { "Python 3.9+ is required." }) }
        if ($IsZh) { Write-Host "正在执行无侵入本地会话索引与统计（不会改写全局 Agent 提示词文件）..." }
        else { Write-Host "Running non-intrusive local session index & stats (no global prompt files modified)..." }
        $RecallPy = Join-Path $RootDir "palimpsest\chat-recall\recall.py"
        & $PythonCmd $RecallPy sync
        & $PythonCmd $RecallPy stats
        $InstallPs1 = Join-Path $RootDir "palimpsest\chat-recall\install.ps1"
        if ((Test-Path $InstallPs1) -and [Environment]::UserInteractive -and ($env:SYMHOST_NONINTERACTIVE -ne "1")) {
            $AnsPrompt = if ($IsZh) { "是否安装全局 recall 命令与 Agent 检索技能（不改写全局提示词文件）？[y/N]" } else { "Install global 'recall' CLI & Agent skill (without touching global prompt files)? [y/N]" }
            $Ans = Read-Host $AnsPrompt
            if ($Ans -and ($Ans.ToLower() -eq "y" -or $Ans.ToLower() -eq "yes")) {
                & powershell -ExecutionPolicy Bypass -File $InstallPs1 -InstallSkill
            }
        }
        Write-Host ""
        if ($IsZh) { Write-Host "已完成！现在可直接运行: `"$PythonCmd`" `"$RecallPy`" search `"关键词`"" }
        else { Write-Host "Done! Search anytime with: `"$PythonCmd`" `"$RecallPy`" search `"keyword`"" }
    }
    "4" {
        if (-not $PythonCmd) { throw $(if ($IsZh) { "需要安装 Python 3.9+" } else { "Python 3.9+ is required." }) }
        $Port = if ($env:TOKEN_LEDGER_PORT) { $env:TOKEN_LEDGER_PORT } else { "8795" }
        $HasTokens = Test-HasLocalTokens -Py $PythonCmd
        if (-not $HasTokens) {
            if ($IsZh) { Write-Host "[提示] 本机尚未检出历史 AI 会话日志，已自动启用 --demo 示例数据。" }
            else { Write-Host "[Info] No local AI session logs detected yet — enabling --demo sample data." }
        }
        if ($IsZh) { Write-Host "正在启动本地算力用量统计看板 -> http://127.0.0.1:$Port (按 Ctrl+C 停止)" }
        else { Write-Host "Starting Local Compute Throughput Ledger -> http://127.0.0.1:$Port (Press Ctrl+C to stop)" }
        if ($env:SYMHOST_NO_OPEN -ne "1") { Start-Process "http://127.0.0.1:$Port" | Out-Null }
        $LedgerScript = Join-Path $RootDir "ai-token-ledger\token_ledger.py"
        if ($HasTokens) {
            & $PythonCmd $LedgerScript web --port $Port
        } else {
            & $PythonCmd $LedgerScript web --port $Port --demo
        }
    }
    "0" { exit 0 }
    default { throw $(if ($IsZh) { "无效选项: $Choice" } else { "Invalid choice: $Choice" }) }
}
