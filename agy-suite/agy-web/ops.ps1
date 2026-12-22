# ==========================================================
# Antigravity Web (agy-web) — Windows PowerShell 统一运维脚本
# 用法: .\ops.ps1 <start|stop|restart|status|health|theme|logs|reset-password|guide>
# ==========================================================
$ErrorActionPreference = "Stop"
$AppDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

function Find-Node18 {
    $candidates = @()
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += @(
        "$env:ProgramFiles\nodejs\node.exe",
        "$env:LOCALAPPDATA\Programs\nodejs\node.exe",
        "$env:USERPROFILE\.volta\bin\node.exe",
        "$env:NVM_SYMLINK\node.exe"
    )
    if (Test-Path "$env:APPDATA\nvm") {
        Get-ChildItem -Path "$env:APPDATA\nvm\v*\node.exe" -ErrorAction SilentlyContinue | ForEach-Object { $candidates += $_.FullName }
    }

    foreach ($bin in $candidates) {
        if ($bin -and (Test-Path -LiteralPath $bin)) {
            try {
                $maj = [int](& $bin -p "process.versions.node.split('.')[0]" 2>$null)
                if ($maj -ge 18) { return $bin }
            } catch {}
        }
    }
    return $null
}

$NodeBin = Find-Node18
if (-not $NodeBin) {
    Write-Error "[错误] 未检测到 Node.js 18+。请先在终端执行: winget install OpenJS.NodeJS.LTS"
    exit 1
}

& $NodeBin "$AppDir\ops.mjs" @args
exit $LASTEXITCODE
