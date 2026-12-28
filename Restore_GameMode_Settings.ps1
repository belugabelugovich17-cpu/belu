# Restores the Game Mode registry values from a selected backup JSON.
$ErrorActionPreference = 'Stop'
$backupDir = Join-Path $env:LOCALAPPDATA 'GameAssistant\PCOptimizer\Backups'
$file = Get-ChildItem $backupDir -Filter 'GameMode-before-*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $file) { Write-Host 'No Game Mode backup found.' -ForegroundColor Yellow; Read-Host 'Press Enter'; exit }
$data = Get-Content $file.FullName -Raw | ConvertFrom-Json
$path = 'HKCU:\Software\Microsoft\GameBar'
if (-not $data.GameBarKeyExisted) {
    if (Test-Path $path) { Remove-Item $path -Recurse -Force }
} else {
    New-Item -Path $path -Force | Out-Null
    if ($data.AllowAutoGameModeExisted) { New-ItemProperty -Path $path -Name AllowAutoGameMode -PropertyType DWord -Value ([int]$data.AllowAutoGameMode) -Force | Out-Null } else { Remove-ItemProperty -Path $path -Name AllowAutoGameMode -ErrorAction SilentlyContinue }
    if ($data.AutoGameModeEnabledExisted) { New-ItemProperty -Path $path -Name AutoGameModeEnabled -PropertyType DWord -Value ([int]$data.AutoGameModeEnabled) -Force | Out-Null } else { Remove-ItemProperty -Path $path -Name AutoGameModeEnabled -ErrorAction SilentlyContinue }
}
Write-Host 'Previous Game Mode registry preferences restored.' -ForegroundColor Green
Read-Host 'Press Enter to close'
