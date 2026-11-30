param(
    [string]$Model = "qwen2.5:7b"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

function Test-DotNet8 {
    Refresh-Path
    if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { return $false }
    $sdks = & dotnet --list-sdks 2>$null
    return [bool]($sdks -match '(?m)^8\.')
}

function Find-Ollama {
    Refresh-Path
    $command = Get-Command ollama -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    foreach ($path in @(
            (Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"),
            (Join-Path $env:ProgramFiles "Ollama\ollama.exe"))) {
        if (Test-Path $path) { return $path }
    }
    return $null
}

function Install-WithWinget {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$Source
    )
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "找不到 winget。請先安裝「應用程式安裝程式」，或改用手動步驟。"
    }
    $wingetArgs = @(
        "install", "--id", $Id, "--exact",
        "--accept-package-agreements", "--accept-source-agreements"
    )
    if ($Source) { $wingetArgs += @("--source", $Source) }
    & winget @wingetArgs
    if ($LASTEXITCODE -ne 0) {
        throw "安裝 $Id 失敗（winget 結束碼 $LASTEXITCODE）。"
    }
    Refresh-Path
}

if ([Environment]::OSVersion.Version.Build -lt 19041) {
    throw "需要 Windows 10 2004 或更新的版本。"
}

Write-Host "檢查 .NET 8 SDK"
if (Test-DotNet8) {
    Write-Host "已有 .NET 8 SDK"
} else {
    Write-Host "安裝 .NET 8 SDK"
    Install-WithWinget -Id "Microsoft.DotNet.SDK.8"
    if (-not (Test-DotNet8)) { throw "安裝後仍找不到 .NET 8 SDK。請開一個新的 PowerShell 再執行一次。" }
}

Write-Host "檢查 Ollama"
$ollama = Find-Ollama
if ($ollama) {
    Write-Host "已有 Ollama"
} else {
    Write-Host "安裝 Ollama"
    Install-WithWinget -Id "Ollama.Ollama"
    $ollama = Find-Ollama
    if (-not $ollama) { throw "安裝後仍找不到 ollama。請開一個新的 PowerShell 再執行一次。" }
}

Write-Host "拉下模型 $Model"
$pulled = $false
foreach ($attempt in 1..3) {
    & $ollama pull $Model
    if ($LASTEXITCODE -eq 0) {
        $pulled = $true
        break
    }
    if ($attempt -lt 3) {
        Write-Host "Ollama 尚未就緒，稍後再試。"
        Start-Sleep -Seconds 5
    }
}
if (-not $pulled) { throw "ollama pull $Model 失敗。" }

$running = Get-Process ScreenTranslator -ErrorAction SilentlyContinue
if ($running) {
    Write-Host "正在關閉執行中的螢幕翻譯，以便重新建置。"
    $running | Stop-Process -Force
    Start-Sleep -Seconds 1
}

Write-Host "建置"
& (Join-Path $PSScriptRoot "build-windows.ps1")
$exe = Join-Path $root "dist\windows\ScreenTranslator.exe"
if (-not (Test-Path $exe)) { throw "建置後找不到 $exe" }
Start-Process $exe
Write-Host "已啟動 $exe"
