$ErrorActionPreference = "Stop"

$RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$SrcSkill = Join-Path $RepoDir "skill\SKILL.md"

if (-not (Test-Path -LiteralPath $SrcSkill)) {
    Write-Error "未找到技能源文件: $SrcSkill"
    exit 1
}

$Content = Get-Content -LiteralPath $SrcSkill -Raw -Encoding UTF8
$Rendered = $Content.Replace("<REPO_DIR>", $RepoDir).Replace("python3 ", "python ")

$Targets = @(
    (Join-Path $HOME ".agents\skills\ai-token-ledger"),
    (Join-Path $HOME ".claude\skills\ai-token-ledger")
)

foreach ($Dir in $Targets) {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $DestFile = Join-Path $Dir "SKILL.md"
    [System.IO.File]::WriteAllText($DestFile, $Rendered, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "已安装技能至: $DestFile"
}

Write-Host "安装完成。现在可在 Antigravity / Claude Code / Codex 中直接询问今日或全周期 Token 账单。"
